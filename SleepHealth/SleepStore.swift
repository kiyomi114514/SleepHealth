import Foundation
import Observation
import SwiftData

@Model
final class LocalPreferences {
    var goal: Int = 480
    var connected: Bool = false
    var corrections: [String: String] = [:]
    init() {}
}

enum SleepSheet: String, Identifiable {
    case calendar, settings, detail, naps, report
    var id: String { rawValue }
}

@MainActor @Observable
final class SleepStore {
    var tab = 0
    private(set) var revision = 0
    var sheet: SleepSheet?
    let isDemo: Bool
    let advisor: Advisor
    private(set) var goal = 480
    private(set) var days: [SleepDay]
    private(set) var connected = false
    private(set) var isLoading = false
    private(set) var index = 89
    private(set) var message: String?
    private(set) var storageWarning: String?
    var day: SleepDay { days[index] }
    var sessions: [SleepSession] { day.sessions }
    var isFirst: Bool { index == 0 }
    var isLatest: Bool { index == days.count - 1 }

    private var raw: [SleepSession]
    private var end: Date
    private var calendar: Calendar
    private var overrides = [String: SleepKind]()
    private var preferences: LocalPreferences?
    private var database: ModelContainer?
    @ObservationIgnored private var canRetryRead = false
    @ObservationIgnored private var retryOnReturn = false

    init(demo: Bool = false) {
        let cal = Self.localCalendar()
        let input: (end: Date, sessions: [SleepSession]) = demo
            ? DemoData.generate(calendar: cal) : (Date(), [])
        calendar = cal
        isDemo = demo
        end = input.end
        raw = input.sessions
        advisor = Advisor(isDemo: demo)
        days = SleepAnalysis.days(input.sessions, ending: input.end, calendar: cal, goal: 480, demo: demo)
        if !demo { restore() }
    }

    private static func localCalendar() -> Calendar {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = .current
        return result
    }

    private func restore() {
        do {
            let config = ModelConfiguration(cloudKitDatabase: .none)
            let container = try ModelContainer(for: LocalPreferences.self, configurations: config)
            database = container
            let context = container.mainContext
            var fetch = FetchDescriptor<LocalPreferences>()
            fetch.fetchLimit = 1
            let saved: LocalPreferences
            if let existing = try context.fetch(fetch).first {
                saved = existing
            } else {
                saved = LocalPreferences()
                context.insert(saved)
            }
            preferences = saved
            connected = saved.connected
            goal = min(600, max(360, saved.goal))
            overrides = saved.corrections.compactMapValues { SleepKind(rawValue: $0) }
        } catch {
            storageWarning = "本地偏好读取失败，本次修改仅在当前会话有效。"
        }
    }

    private func save() {
        guard let preferences, let database else { return }
        preferences.goal = goal
        preferences.connected = connected
        preferences.corrections = overrides.mapValues(\.rawValue)
        do {
            try database.mainContext.save()
            storageWarning = nil
        } catch {
            storageWarning = "未能保存偏好或分类，重启后可能丢失。"
        }
    }

    private func recalculate() {
        revision += 1
        advisor.clear()
        days = SleepAnalysis.days(raw, ending: end, calendar: calendar, goal: goal,
                                  demo: isDemo, overrides: overrides)
    }

    func select(_ newIndex: Int) {
        guard days.indices.contains(newIndex), index != newIndex else { return }
        index = newIndex
        revision += 1
        advisor.clear()
    }

    func move(_ offset: Int) { select(index + offset) }

    func setGoal(_ value: Int) {
        guard (360...600).contains(value), goal != value else { return }
        goal = value
        recalculate()
        save()
    }

    func classify(_ session: SleepSession, as kind: SleepKind?) {
        guard !isDemo, sessions.contains(where: { $0.id == session.id }) else { return }
        if kind == .main {
            for peer in sessions where peer.override == .main {
                overrides.removeValue(forKey: peer.id)
            }
        }
        overrides[session.id] = kind
        recalculate()
        save()
    }

    func connect() { load(ask: true) }

    // A first read may have failed before we could save the connection.
    // Only retry if the user has attempted to connect and opened permission settings.
    func prepareForPermissionReview() {
        retryOnReturn = !isDemo && !connected && canRetryRead
    }

    func pullToRefresh() async {
        guard connected else { return }
        await load(ask: false)?.value
    }

    func refresh() {
        if connected || retryOnReturn {
            retryOnReturn = false
            load(ask: false)
        } else if !isDemo && !isLoading {
            calendar = Self.localCalendar()
            end = Date()
            recalculate()
        }
    }

    @discardableResult
    private func load(ask: Bool) -> Task<Void, Never>? {
        guard !isDemo, !isLoading else { return nil }
        isLoading = true
        canRetryRead = false
        message = nil
        let local = Self.localCalendar()
        let now = Date()
        return Task {
            defer { isLoading = false }
            var records = [SleepSession]()
            do {
                records = try await HealthReader().read(ask: ask, now: now, calendar: local)
                connected = true
                save()
            } catch let failure as HealthReader.Failure {
                if case .query = failure { canRetryRead = true }
                message = failure.message
            } catch {
                message = "暂时无法读取睡眠。请解锁后重试，或打开「健康」检查权限。"
            }
            if raw != records || local.timeZone != calendar.timeZone || !local.isDate(now, inSameDayAs: end) {
                let selected = isLatest ? nil : day.date
                raw = records
                calendar = local
                end = now
                recalculate()
                if let selected {
                    index = days.firstIndex { local.isDate($0.date, inSameDayAs: selected) }
                        ?? (selected < days[0].date ? 0 : days.count - 1)
                }
            }
            if message == nil && days.allSatisfy({ $0.sessions.isEmpty }) {
                message = "近 90 天没有可读取的睡眠记录。请检查「健康」中的睡眠数据和权限。"
            }
        }
    }

    func summary(recent: Bool) -> String {
        if recent {
            let nights = days.prefix(index + 1).suffix(7).compactMap { $0.night?.minutes }
            guard let mean = SleepAnalysis.mean(nights) else { return "所选时段暂无主睡眠记录。" }
            return "最近 \(min(7, index + 1)) 天共 \(nights.count) 晚有记录，平均主睡眠 \(duration(mean))，个人目标 \(duration(goal))。"
        }
        guard let night = day.night else { return "当晚暂无主睡眠记录。" }
        return "当晚已记录主睡眠 \(duration(night.minutes))，个人目标 \(duration(goal))。\(day.reason)。"
    }
}
