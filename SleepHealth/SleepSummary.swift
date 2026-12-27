import Foundation

enum AdvisorScope: String, CaseIterable, Identifiable, Sendable {
    case night
    case week
    case month

    var id: String { rawValue }

    var label: String {
        switch self {
        case .night: "单晚"
        case .week: "近 7 天"
        case .month: "近 30 天"
        }
    }

    var windowDays: Int {
        switch self {
        case .night: 1
        case .week: 7
        case .month: 30
        }
    }
}

struct AdvisorRequestTrigger: Identifiable, Equatable, Sendable {
    let id: UUID
    let scope: AdvisorScope
    let question: String
    let autoPreview: Bool
    let fromSheet: Bool

    init(
        id: UUID = UUID(),
        scope: AdvisorScope,
        question: String,
        autoPreview: Bool = true,
        fromSheet: Bool = false
    ) {
        self.id = id
        self.scope = scope
        self.question = question
        self.autoPreview = autoPreview
        self.fromSheet = fromSheet
    }
}

enum SleepSummary {
    static func build(
        days: [SleepDay],
        index: Int,
        goal: Int,
        scope: AdvisorScope,
        sourceLabel: String,
        includeClock: Bool,
        calendar: Calendar = .current
    ) -> String {
        guard days.indices.contains(index) else {
            return "当前没有可分析的睡眠日期记录。"
        }
        let goal = goal > 0 ? goal : 480
        switch scope {
        case .night:
            return buildNight(
                days: days,
                index: index,
                goal: goal,
                sourceLabel: sourceLabel,
                includeClock: includeClock,
                calendar: calendar
            )
        case .week:
            return buildWindow(
                days: days,
                index: index,
                windowCount: 7,
                goal: goal,
                sourceLabel: sourceLabel,
                includeClock: includeClock,
                includeLongTermDelta: true,
                includeWeekdaySplit: false,
                calendar: calendar
            )
        case .month:
            return buildWindow(
                days: days,
                index: index,
                windowCount: 30,
                goal: goal,
                sourceLabel: sourceLabel,
                includeClock: includeClock,
                includeLongTermDelta: false,
                includeWeekdaySplit: true,
                calendar: calendar
            )
        }
    }

    // MARK: - Single Night

    private static func buildNight(
        days: [SleepDay],
        index: Int,
        goal: Int,
        sourceLabel: String,
        includeClock: Bool,
        calendar: Calendar
    ) -> String {
        let day = days[index]
        var lines = [
            "分析范围：单晚（\(day.label)）",
            "数据口径：\(sourceLabel)；零星小睡单列不计入夜间时长；缺测日不按 0 计入；不附带设备标识与逐分钟时间线。"
        ]

        if let night = day.night {
            let goalDelta = night.minutes - goal
            let goalNote = goalDelta == 0
                ? "与目标持平"
                : "较目标\(goalDelta > 0 ? "多" : "少") \(duration(abs(goalDelta)))"
            lines.append("主睡眠时长：\(duration(night.minutes))（个人目标 \(duration(goal))，\(goalNote)）")

            if includeClock {
                let spanMinutes = max(0, Int((night.end.timeIntervalSince(night.start) / 60).rounded()))
                lines.append("起止钟点：入睡 \(formatClock(night.start, calendar: calendar))，醒来 \(formatClock(night.end, calendar: calendar))（区间跨度 \(duration(spanMinutes))）")
            }

            lines.append(stageLine(for: night))
            lines.append(awakeLine(for: night))

            if night.unknown > 0 {
                lines.append("数据空洞：区间内存在 \(duration(night.unknown)) 未覆盖间隔，仅统计已记录时段。")
            }
            if let score = day.score {
                let detail = score.parts.map { "\($0.0) \($0.1)/\($0.2)" }.joined(separator: "、")
                lines.append("参考评分：\(score.total) 分（\(detail)）")
            }
        } else {
            lines.append("当晚主睡眠：缺失（不计入均值、趋势与评分）")
        }

        lines.append(napLine(for: day, includeClock: includeClock, calendar: calendar))

        if day.sessions.contains(where: { $0.kind == .ambiguous }) {
            lines.append("待确认时段：当日存在待分类时段，分类调整后统计可能变化。")
        }

        // Prior baselines (strictly excluding current night and missing nights)
        let prior7 = slicePrior(days: days, before: index, count: 7)
        let prior30 = slicePrior(days: days, before: index, count: 30)

        lines.append(priorBaselineLine(
            title: "此前 7 天基线",
            slice: prior7,
            currentNight: day.night,
            goal: goal,
            includeClock: includeClock,
            includeSchedule: true,
            calendar: calendar
        ))

        if prior30.count > prior7.count {
            lines.append(priorBaselineLine(
                title: "此前 30 天基线",
                slice: prior30,
                currentNight: day.night,
                goal: goal,
                includeClock: includeClock,
                includeSchedule: false,
                calendar: calendar
            ))
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Multi-Day Window (7d / 30d)

    private static func buildWindow(
        days: [SleepDay],
        index: Int,
        windowCount: Int,
        goal: Int,
        sourceLabel: String,
        includeClock: Bool,
        includeLongTermDelta: Bool,
        includeWeekdaySplit: Bool,
        calendar: Calendar
    ) -> String {
        let lower = max(0, index - windowCount + 1)
        let slice = Array(days[lower...index])
        let day = days[index]
        let validDays = slice.filter { $0.night != nil }
        let nights = validDays.compactMap(\.night)
        let missingCount = slice.count - validDays.count

        var lines = [
            "分析范围：近 \(slice.count) 天（截至 \(day.label)）",
            "数据口径：\(sourceLabel)；零星小睡单列不计入夜间均值；缺测日不按 0 计入；不附带设备标识与逐分钟时间线。"
        ]

        guard !nights.isEmpty, let avg = SleepAnalysis.mean(nights.map(\.minutes)) else {
            lines.append("覆盖与时长：近 \(slice.count) 天无有效主睡眠记录（缺测 \(missingCount) 晚）。")
            lines.append(windowNapLine(slice: slice))
            return lines.joined(separator: "\n")
        }

        let minSleep = nights.map(\.minutes).min() ?? avg
        let maxSleep = nights.map(\.minutes).max() ?? avg
        let hitCount = nights.filter { $0.minutes >= goal }.count
        let deltaGoal = avg - goal
        let goalText = deltaGoal == 0
            ? "与目标持平"
            : "较目标\(deltaGoal > 0 ? "多" : "少") \(duration(abs(deltaGoal)))"

        lines.append(
            "覆盖与时长：有效 \(nights.count)/\(slice.count) 晚（缺测 \(missingCount) 晚）；平均主睡眠 \(duration(avg))（范围 \(duration(minSleep))–\(duration(maxSleep))）；目标 \(duration(goal))（达标 \(hitCount)/\(nights.count) 晚，均值\(goalText)）"
        )

        if includeClock {
            if let schedule = scheduleLine(for: validDays, calendar: calendar) {
                lines.append("作息规律：\(schedule)")
            }
        }

        if includeWeekdaySplit {
            if let split = weekdaySplitLine(for: validDays, includeClock: includeClock, calendar: calendar) {
                lines.append(split)
            }
            if let trend = halfWindowTrendLine(slice: slice) {
                lines.append(trend)
            }
        }

        lines.append(windowStageLine(nights: nights))
        lines.append(windowAwakeLine(nights: nights))
        lines.append(windowNapLine(slice: slice))

        if includeLongTermDelta {
            let lower30 = max(0, index - 29)
            let slice30 = Array(days[lower30...index])
            let nights30 = slice30.compactMap(\.night)
            if slice30.count > slice.count, let avg30 = SleepAnalysis.mean(nights30.map(\.minutes)) {
                let diff = avg - avg30
                let diffText = diff == 0
                    ? "与近 \(slice30.count) 天均值持平"
                    : "较近 \(slice30.count) 天均值\(diff > 0 ? "多" : "少") \(duration(abs(diff)))"
                lines.append(
                    "长期参照：近 \(slice30.count) 天有效 \(nights30.count)/\(slice30.count) 晚（缺测 \(slice30.count - nights30.count) 晚），平均 \(duration(avg30))；近 \(slice.count) 天\(diffText)。"
                )
            }
        }

        let recentTail = Array(slice.suffix(7))
        lines.append("最近 \(recentTail.count) 晚概览：")
        for item in recentTail {
            lines.append(compactDayLine(item, includeClock: includeClock, calendar: calendar))
        }

        return lines.joined(separator: "\n")
    }

    // MARK: - Component Formatters

    private static func stageLine(for night: SleepNight) -> String {
        let deep = night.minutes(in: .deep)
        let core = night.minutes(in: .core)
        let rem = night.minutes(in: .rem)
        let unspec = night.minutes(in: .unspecified)

        let hasDetailed = night.segments.contains { $0.stage == .deep || $0.stage == .core || $0.stage == .rem }
        guard hasDetailed else {
            return "睡眠阶段：缺少阶段细分记录（仅确认总睡眠时长，不按 0 估算深睡/核心/REM）。"
        }

        var parts = [String]()
        for (stage, mins) in [(SleepStage.deep, deep), (.core, core), (.rem, rem)] {
            if night.segments.contains(where: { $0.stage == stage }) {
                parts.append("\(stage.label) \(duration(mins))（\(percent(mins, of: night.minutes))%）")
            }
        }
        if unspec > 0 {
            parts.append("未分期 \(duration(unspec))（\(percent(unspec, of: night.minutes))%）")
        }
        return "睡眠阶段：\(parts.joined(separator: "、"))。"
    }

    private static func awakeLine(for night: SleepNight) -> String {
        var text: String
        if night.wakes > 0 {
            text = "夜间清醒：记录到 \(night.wakes) 次，合计 \(duration(night.minutes(in: .awake)))"
        } else {
            text = "夜间清醒：未记录清醒片段（不据此推定全程无醒来）"
        }
        if let eff = night.efficiency {
            text += "；参考效率 \(eff)%"
        }
        return text + "。"
    }

    private static func napLine(for day: SleepDay, includeClock: Bool, calendar: Calendar) -> String {
        guard !day.naps.isEmpty else {
            return "当日零星小睡：无记录。"
        }
        var text = "当日零星小睡：共 \(day.naps.count) 次，合计 \(duration(day.napMinutes))（单独统计，不计入夜间时长）"
        if includeClock {
            let spans = day.naps.map {
                "\(formatClock($0.start, calendar: calendar))–\(formatClock($0.end, calendar: calendar))（\(duration($0.minutes))）"
            }.joined(separator: "、")
            text += "，时段 \(spans)"
        }
        return text + "。"
    }

    private static func priorBaselineLine(
        title: String,
        slice: [SleepDay],
        currentNight: SleepNight?,
        goal: Int,
        includeClock: Bool,
        includeSchedule: Bool,
        calendar: Calendar
    ) -> String {
        guard !slice.isEmpty else {
            return "\(title)（不含当晚）：无历史窗口数据。"
        }
        let validDays = slice.filter { $0.night != nil }
        let nights = validDays.compactMap(\.night)
        let missing = slice.count - nights.count

        guard !nights.isEmpty, let avg = SleepAnalysis.mean(nights.map(\.minutes)) else {
            return "\(title)（不含当晚）：无有效记录（缺测 \(missing)/\(slice.count) 晚）。"
        }

        let minVal = nights.map(\.minutes).min() ?? avg
        let maxVal = nights.map(\.minutes).max() ?? avg
        let hitCount = nights.filter { $0.minutes >= goal }.count
        var parts = [
            "有效 \(nights.count)/\(slice.count) 晚（缺测 \(missing) 晚）",
            "均值 \(duration(avg))（范围 \(duration(minVal))–\(duration(maxVal))，达标 \(hitCount)/\(nights.count) 晚）"
        ]

        if let currentNight {
            let diff = currentNight.minutes - avg
            parts.append(diff == 0 ? "当晚与均值持平" : "当晚较均值\(diff > 0 ? "多" : "少") \(duration(abs(diff)))")
        }

        if includeClock && includeSchedule, let schedule = scheduleLine(for: validDays, calendar: calendar) {
            parts.append(schedule)
        }

        return "\(title)（不含当晚与缺测）：\(parts.joined(separator: "；"))。"
    }

    private static func scheduleLine(for validDays: [SleepDay], calendar: Calendar) -> String? {
        let onsets = validDays.compactMap { onsetOffset(for: $0, calendar: calendar) }
        let wakes = validDays.compactMap { wakeOffset(for: $0, calendar: calendar) }
        guard let avgBed = SleepAnalysis.mean(onsets), let avgWake = SleepAnalysis.mean(wakes) else {
            return nil
        }

        var bedText = "平均入睡 \(clockFromOffset(avgBed))"
        if onsets.count >= 2, let lo = onsets.min(), let hi = onsets.max() {
            let dev = meanDeviation(onsets, around: avgBed)
            bedText += "（范围 \(clockFromOffset(lo))–\(clockFromOffset(hi))，平均波动 ±\(dev) 分钟）"
        }

        var wakeText = "平均醒来 \(clockFromOffset(avgWake))"
        if wakes.count >= 2, let lo = wakes.min(), let hi = wakes.max() {
            let dev = meanDeviation(wakes, around: avgWake)
            wakeText += "（范围 \(clockFromOffset(lo))–\(clockFromOffset(hi))，平均波动 ±\(dev) 分钟）"
        }

        return "\(bedText)；\(wakeText)"
    }

    private static func weekdaySplitLine(
        for validDays: [SleepDay],
        includeClock: Bool,
        calendar: Calendar
    ) -> String? {
        let workdays = validDays.filter {
            let wd = calendar.component(.weekday, from: $0.date)
            return wd >= 2 && wd <= 6
        }
        let weekends = validDays.filter {
            let wd = calendar.component(.weekday, from: $0.date)
            return wd == 1 || wd == 7
        }
        guard !workdays.isEmpty || !weekends.isEmpty else { return nil }

        func formatGroup(_ name: String, _ group: [SleepDay]) -> String {
            guard !group.isEmpty, let avg = SleepAnalysis.mean(group.compactMap { $0.night?.minutes }) else {
                return "\(name)无有效记录"
            }
            var text = "\(name) \(group.count) 晚均值 \(duration(avg))"
            if includeClock, let avgBed = SleepAnalysis.mean(group.compactMap { onsetOffset(for: $0, calendar: calendar) }) {
                text += "（均入睡 \(clockFromOffset(avgBed))）"
            }
            return text
        }

        var summary = "工作日与周末对比（按醒来日）：\(formatGroup("工作日", workdays))；\(formatGroup("周末", weekends))"
        if let wAvg = SleepAnalysis.mean(workdays.compactMap { $0.night?.minutes }),
           let eAvg = SleepAnalysis.mean(weekends.compactMap { $0.night?.minutes }) {
            let diff = eAvg - wAvg
            if abs(diff) >= 10 {
                summary += "，周末较工作日平均\(diff > 0 ? "多" : "少")睡 \(duration(abs(diff)))"
            }
        }
        return summary + "。"
    }

    private static func halfWindowTrendLine(slice: [SleepDay]) -> String? {
        guard slice.count >= 14 else { return nil }
        let recent7 = slice.suffix(7).compactMap { $0.night?.minutes }
        let earlier = slice.dropLast(7).compactMap { $0.night?.minutes }
        guard recent7.count >= 2, earlier.count >= 2,
              let recentAvg = SleepAnalysis.mean(recent7),
              let earlierAvg = SleepAnalysis.mean(earlier) else {
            return nil
        }
        let diff = recentAvg - earlierAvg
        let desc = abs(diff) < 5
            ? "基本持平"
            : "\(diff > 0 ? "增加" : "减少") \(duration(abs(diff)))"
        return "阶段变化：近 7 天均值 \(duration(recentAvg))（\(recent7.count) 晚），较此前 \(slice.count - 7) 天均值 \(duration(earlierAvg))（\(earlier.count) 晚）\(desc)。"
    }

    private static func windowStageLine(nights: [SleepNight]) -> String {
        func stageSummary(_ stage: SleepStage) -> String? {
            let entries = nights.compactMap { night -> (Int, Int)? in
                guard night.segments.contains(where: { $0.stage == stage }), night.minutes > 0 else { return nil }
                return (night.minutes(in: stage), percent(night.minutes(in: stage), of: night.minutes))
            }
            guard let avgMin = SleepAnalysis.mean(entries.map(\.0)),
                  let avgPct = SleepAnalysis.mean(entries.map(\.1)) else {
                return nil
            }
            return "\(stage.label)均值 \(duration(avgMin))（约 \(avgPct)%，\(entries.count) 晚有效）"
        }

        let parts = [SleepStage.deep, .core, .rem].compactMap(stageSummary)
        guard !parts.isEmpty else {
            return "睡眠阶段均值：所选时段缺少细分阶段记录（不按 0 估算各阶段）。"
        }
        return "睡眠阶段均值：\(parts.joined(separator: "；"))；缺少阶段的晚数未计入。"
    }

    private static func windowAwakeLine(nights: [SleepNight]) -> String {
        let awakeNights = nights.filter { $0.wakes > 0 }
        guard !awakeNights.isEmpty,
              let avgAwake = SleepAnalysis.mean(awakeNights.map { $0.minutes(in: .awake) }) else {
            return "夜间清醒：所选时段未记录清醒片段（不据此推定全程无醒来）。"
        }
        let avgWakes = Double(awakeNights.reduce(0) { $0 + $1.wakes }) / Double(awakeNights.count)
        let wakesText = String(format: "%.1f", avgWakes)
        return "夜间清醒：\(awakeNights.count) 晚含清醒记录，平均每晚清醒 \(duration(avgAwake))（约 \(wakesText) 次）；未记录清醒的日期未计入。"
    }

    private static func windowNapLine(slice: [SleepDay]) -> String {
        let napDays = slice.filter { !$0.naps.isEmpty }
        guard !napDays.isEmpty else {
            return "零星小睡：所选时段无记录。"
        }
        let count = napDays.reduce(0) { $0 + $1.naps.count }
        let total = napDays.reduce(0) { $0 + $1.napMinutes }
        return "零星小睡：\(napDays.count) 天含小睡，共 \(count) 次、合计 \(duration(total))（均未计入夜间时长与均值）。"
    }

    private static func compactDayLine(_ day: SleepDay, includeClock: Bool, calendar: Calendar) -> String {
        guard let night = day.night else {
            if day.napMinutes > 0 {
                return "- \(day.label)：缺测（小睡 \(duration(day.napMinutes))）"
            }
            return "- \(day.label)：缺测"
        }

        var parts = [duration(night.minutes)]
        if includeClock {
            parts.append("\(formatClock(night.start, calendar: calendar))–\(formatClock(night.end, calendar: calendar))")
        }

        let hasDetailed = night.segments.contains { $0.stage == .deep || $0.stage == .core || $0.stage == .rem }
        if hasDetailed {
            var stageBits = [String]()
            if night.segments.contains(where: { $0.stage == .deep }) {
                stageBits.append("深\(duration(night.minutes(in: .deep)))")
            }
            if night.segments.contains(where: { $0.stage == .core }) {
                stageBits.append("核\(duration(night.minutes(in: .core)))")
            }
            if night.segments.contains(where: { $0.stage == .rem }) {
                stageBits.append("REM\(duration(night.minutes(in: .rem)))")
            }
            if !stageBits.isEmpty {
                parts.append(stageBits.joined(separator: "/"))
            }
        } else {
            parts.append("无分期")
        }

        if night.wakes > 0 {
            parts.append("醒\(night.wakes)次\(duration(night.minutes(in: .awake)))")
        }
        if day.napMinutes > 0 {
            parts.append("小睡\(duration(day.napMinutes))")
        }
        if night.unknown > 0 {
            parts.append("空洞\(duration(night.unknown))")
        }

        return "- \(day.label)：\(parts.joined(separator: "，"))"
    }

    // MARK: - Math & Time Helpers

    private static func slicePrior(days: [SleepDay], before index: Int, count: Int) -> [SleepDay] {
        guard index > 0 else { return [] }
        let lower = max(0, index - count)
        return Array(days[lower..<index])
    }

    private static func onsetOffset(for day: SleepDay, calendar: Calendar) -> Int? {
        guard let start = day.night?.start else { return nil }
        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: day.date),
            to: calendar.startOfDay(for: start)
        ).day ?? 0
        return dayDiff * 1440
            + calendar.component(.hour, from: start) * 60
            + calendar.component(.minute, from: start)
    }

    private static func wakeOffset(for day: SleepDay, calendar: Calendar) -> Int? {
        guard let end = day.night?.end else { return nil }
        let dayDiff = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: day.date),
            to: calendar.startOfDay(for: end)
        ).day ?? 0
        return dayDiff * 1440
            + calendar.component(.hour, from: end) * 60
            + calendar.component(.minute, from: end)
    }

    private static func formatClock(_ date: Date, calendar: Calendar) -> String {
        let comps = calendar.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    private static func clockFromOffset(_ minutes: Int) -> String {
        let normalized = ((minutes % 1440) + 1440) % 1440
        return String(format: "%02d:%02d", normalized / 60, normalized % 60)
    }

    private static func meanDeviation(_ values: [Int], around center: Int) -> Int {
        guard !values.isEmpty else { return 0 }
        let sum = values.reduce(0) { $0 + abs($1 - center) }
        return Int((Double(sum) / Double(values.count)).rounded())
    }

    private static func percent(_ part: Int, of total: Int) -> Int {
        guard total > 0 else { return 0 }
        return Int((Double(part) / Double(total) * 100.0).rounded())
    }
}
