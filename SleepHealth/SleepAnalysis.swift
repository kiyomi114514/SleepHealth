import Foundation

func clock(_ date: Date) -> String {
    clock(date, calendar: .current)
}

private func clock(_ date: Date, calendar: Calendar) -> String {
    let parts = calendar.dateComponents([.hour, .minute], from: date)
    return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
}

func duration(_ minutes: Int) -> String {
    if minutes < 60 { return "\(minutes)分钟" }
    return "\(minutes / 60)小时" + (minutes % 60 == 0 ? "" : "\(minutes % 60)分")
}

enum SleepStage: String, CaseIterable, Sendable {
    case awake, rem, core, deep, unspecified

    var label: String {
        switch self {
        case .awake: "清醒"
        case .rem: "快速眼动"
        case .core: "核心睡眠"
        case .deep: "深度睡眠"
        case .unspecified: "未分期"
        }
    }

    var priority: Int {
        switch self {
        case .awake: 3
        case .unspecified: 1
        default: 2
        }
    }
}

struct SleepSegment: Identifiable, Sendable, Equatable {
    let start: Date
    let end: Date
    let stage: SleepStage
    var id: Date { start }
    var seconds: TimeInterval { end.timeIntervalSince(start) }
    var minutes: Int { Int((seconds / 60).rounded()) }
}

enum SleepKind: String, Sendable { case main, nap, ambiguous }

struct SleepSession: Identifiable, Sendable, Equatable {
    let segments: [SleepSegment]
    var kind: SleepKind
    var override: SleepKind? = nil
    var start: Date { segments[0].start }
    var end: Date { segments[segments.count - 1].end }
    var id: String { "\(start.timeIntervalSince1970)/\(end.timeIntervalSince1970)" }
    var seconds: TimeInterval {
        segments.reduce(0) { $0 + ($1.stage == .awake ? 0 : $1.seconds) }
    }
    var minutes: Int { Int((seconds / 60).rounded()) }
}

struct SleepNap: Identifiable {
    let start: Date
    let end: Date
    let minutes: Int
    var id: Date { start }
}

struct SleepNight {
    let segments: [SleepSegment]
    let minutes: Int
    let efficiency: Int?
    var start: Date { segments[0].start }
    var end: Date { segments[segments.count - 1].end }
    var hasFullStages: Bool {
        unknown == 0 && !segments.contains { $0.stage == .unspecified }
    }
    var wakes: Int { segments.filter { $0.stage == .awake }.count }
    var unknown: Int {
        let gap = end.timeIntervalSince(start) - segments.reduce(0) { $0 + $1.seconds }
        return gap > 0.001 ? Int(ceil(gap / 60)) : 0
    }

    func minutes(in stage: SleepStage) -> Int {
        let sum = segments.reduce(0) { $0 + ($1.stage == stage ? $1.seconds : 0) }
        return Int((sum / 60).rounded())
    }
}

struct SleepScore {
    let parts: [(String, Int, Int)]
    var total: Int { parts.reduce(0) { $0 + $1.1 } }
}

struct SleepDay: Identifiable {
    let date: Date
    let label: String
    let sessions: [SleepSession]
    let night: SleepNight?
    let naps: [SleepNap]
    let average: Int?
    let baselineCount: Int
    let score: SleepScore?
    let reason: String
    let tip: String
    var id: Date { date }
    var napMinutes: Int { naps.reduce(0) { $0 + $1.minutes } }
}

enum SleepAnalysis {
    // Sweep absolute time once. No stage, including awake, is inferred across a gap.
    static func normalize(_ samples: [SleepSegment]) -> [SleepSegment] {
        let valid = samples.filter { $0.end > $0.start }
        let starts = Dictionary(grouping: valid, by: \.start)
        let bounds = Set(valid.flatMap { [$0.start, $0.end] }).sorted()
        var result = [SleepSegment]()
        var active = [SleepSegment]()
        for (left, right) in zip(bounds, bounds.dropFirst()) {
            active.removeAll { $0.end <= left }
            active += starts[left] ?? []
            guard let winner = active.min(by: {
                if $0.stage.priority != $1.stage.priority { return $0.stage.priority > $1.stage.priority }
                if $0.start != $1.start { return $0.start < $1.start }
                return $0.stage.rawValue < $1.stage.rawValue
            }) else { continue }
            var start = left
            if let last = result.last, last.end == left, last.stage == winner.stage {
                start = result.removeLast().start
            }
            result.append(SleepSegment(start: start, end: right, stage: winner.stage))
        }
        return result
    }

    static func classify(_ samples: [SleepSegment], calendar: Calendar) -> [SleepSession] {
        var groups = [[SleepSegment]]()
        var current = [SleepSegment]()
        for segment in normalize(samples) {
            if let last = current.last, segment.start.timeIntervalSince(last.end) > 45 * 60 {
                groups.append(current)
                current = []
            }
            current.append(segment)
        }
        groups.append(current)
        let candidates: [SleepSession] = groups.compactMap { group in
            guard let first = group.firstIndex(where: { $0.stage != .awake }),
                  let last = group.lastIndex(where: { $0.stage != .awake }) else { return nil }
            var session = SleepSession(segments: Array(group[first...last]), kind: .ambiguous)
            guard session.minutes > 0 else { return nil }
            let hour = calendar.component(.hour, from: session.start)
            if (12..<19).contains(hour), session.seconds <= 120 * 60,
               calendar.isDate(session.start, inSameDayAs: session.end) {
                session.kind = .nap
            } else if (hour >= 19 || hour < 7), session.seconds >= 90 * 60 {
                session.kind = .main
            }
            return session
        }
        return candidates
    }

    // A manual choice supersedes the automatic candidate on that wake day.
    static func resolve(_ sessions: [SleepSession], overrides: [String: SleepKind]) -> [SleepSession] {
        var rows = sessions
        for i in rows.indices {
            if let choice = overrides[rows[i].id] {
                rows[i].override = choice
                rows[i].kind = choice
            }
        }
        let main = rows.filter { $0.kind == .main }.max {
            if ($0.override == .main) != ($1.override == .main) { return $1.override == .main }
            return $0.seconds < $1.seconds
        }
        for i in rows.indices where rows[i].kind == .main && rows[i].id != main?.id {
            rows[i].kind = .ambiguous
        }
        return rows
    }

    static func mean(_ values: [Int]) -> Int? {
        guard !values.isEmpty else { return nil }
        return Int(floor(Double(values.reduce(0, +)) / Double(values.count) + 0.5))
    }

    static func days(_ raw: [SleepSession], ending end: Date, calendar: Calendar,
                     goal: Int, demo: Bool, overrides: [String: SleepKind] = [:]) -> [SleepDay] {
        let goal = goal > 0 ? goal : 480
        let byDay = Dictionary(grouping: raw) { calendar.startOfDay(for: $0.end) }
        let last = calendar.startOfDay(for: end)
        var history = [SleepDay]()
        for offset in -119...0 {
            let date = calendar.date(byAdding: .day, value: offset, to: last)!
            let rows = resolve(byDay[date] ?? [], overrides: overrides)
            let naps = rows.filter { $0.kind == .nap }.map {
                SleepNap(start: $0.start, end: $0.end, minutes: $0.minutes)
            }
            let night = rows.first { $0.kind == .main }.map { row in
                let span = row.end.timeIntervalSince(row.start)
                let covered = row.segments.reduce(0) { $0 + $1.seconds }
                let eff = demo && covered == span ? Int((100 * row.seconds / (span + 720)).rounded()) : nil
                return SleepNight(segments: row.segments, minutes: row.minutes, efficiency: eff)
            }
            let prior = history.suffix(7).compactMap(\.night)
            let average = mean(prior.map(\.minutes))
            var score: SleepScore?
            var reason = night == nil ? "没有主睡眠记录" : "此前 7 天暂无可比较记录"
            var tip = rows.contains { $0.kind == .ambiguous } ? "有时段待确认，请查看睡眠分类。" : "这晚没有主睡眠记录，不计入平均值。"
            if let night {
                if let average {
                    let delta = night.minutes - average
                    reason = delta == 0 ? "与此前 \(prior.count) 晚平均时长相同" :
                        "比此前 \(prior.count) 晚平均\(delta > 0 ? "多" : "少")睡了 \(duration(abs(delta)))"
                }
                if demo {
                    let awake = night.minutes(in: .awake)
                    func onset(_ n: SleepNight) -> Int {
                        Int(n.start.timeIntervalSince(calendar.startOfDay(for: n.end)) / 60)
                    }
                    if let usual = mean(prior.map(onset)) {
                        score = SleepScore(parts: [
                            ("目标时长", min(60, Int((60 * Double(night.minutes) / Double(goal)).rounded())), 60),
                            ("睡眠连续性", max(0, 25 - Int((Double(awake) / 3).rounded())), 25),
                            ("入睡规律", max(0, 15 - Int((Double(abs(onset(night) - usual)) / 6).rounded())), 15)
                        ])
                    }
                    let bed = night.end.addingTimeInterval(-Double(goal + awake + 12) * 60)
                    tip = night.minutes < goal ? "若 \(clock(night.end, calendar: calendar)) 起床，试试 \(clock(bed, calendar: calendar)) 上床。" : "已达到时长目标，今晚可以保持相近的作息。"
                } else if night.unknown > 0 {
                    tip = "有 \(duration(night.unknown)) 未覆盖，只统计已记录的睡眠。"
                } else if prior.count >= 3 {
                    tip = night.minutes < goal ? "比个人目标少 \(duration(goal - night.minutes))，可适当提前休息。" : "已达到个人目标，可保持相近的作息。"
                } else {
                    tip = "近期记录较少，暂不提供作息建议。"
                }
            }
            let parts = calendar.dateComponents([.month, .day, .weekday], from: date)
            let weekday = Array("日一二三四五六")[(parts.weekday ?? 1) - 1]
            let label = "\(parts.month!)月\(parts.day!)日 周\(weekday)"
            history.append(SleepDay(date: date, label: label, sessions: rows, night: night, naps: naps,
                                    average: average, baselineCount: prior.count, score: score, reason: reason, tip: tip))
        }
        return Array(history.suffix(90))
    }
}

// Use wall-clock minutes for schedules, elapsed seconds for durations.
func sleepOnsetOffset(_ day: SleepDay) -> Int? {
    guard let start = day.night?.start else { return nil }
    let calendar = Calendar.current
    let offset = calendar.dateComponents([.day], from: calendar.startOfDay(for: day.date),
                                         to: calendar.startOfDay(for: start)).day ?? 0
    return offset * 1440 + calendar.component(.hour, from: start) * 60 + calendar.component(.minute, from: start)
}
