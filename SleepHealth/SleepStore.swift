import Foundation
import Observation
import SwiftData
import UIKit

@Model
final class LocalPreferences {
    var goal: Int = 480
    var connected: Bool = false
    var corrections: [String: String] = [:]
    init() {}
}

enum SleepSheet: String, Identifiable {
    case calendar, settings, detail, naps, report, importSleep
    var id: String { rawValue }
}

@MainActor @Observable
final class SleepStore {
    var tab = 0
    private(set) var revision = 0
    var sheet: SleepSheet?
    var pendingAdvisorTrigger: AdvisorRequestTrigger?
    let isDemo: Bool
    let advisor: Advisor
    private(set) var goal = 480
    private(set) var days: [SleepDay]
    private(set) var connected = false
    private(set) var importedArchive: ImportedSleepArchive?
    private(set) var isLoading = false
    private(set) var index = 89
    private(set) var message: String?
    private(set) var importBanner: String?
    private(set) var importError: String?
    private(set) var storageWarning: String?
    var hasImportedData: Bool { !(importedArchive?.records.isEmpty ?? true) }
    var hasDataSource: Bool { connected || hasImportedData }
    var canUseRemoteAdvisor: Bool { !isDemo && advisor.enabled && advisor.hasKey }
    var sourceSummaryLabel: String {
        if isDemo { return "模拟演示数据" }
        if connected { return "Apple 健康（只读）" }
        if let archive = importedArchive, !archive.records.isEmpty {
            return "本地导入（\(archive.sourceName)）"
        }
        return "尚未连接数据源"
    }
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
        if !demo {
            restore()
            if !connected {
                reloadImportedFromDisk(announce: false)
            }
        }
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
        if connected {
            await load(ask: false)?.value
        } else if hasImportedData {
            reloadImportedFromDisk(announce: false)
        }
    }

    func refresh() {
        if connected || retryOnReturn {
            retryOnReturn = false
            load(ask: false)
        } else if !isDemo && !isLoading {
            reloadImportedFromDisk(announce: false)
        }
    }

    func dismissImportBanner() {
        importBanner = nil
    }

    func reloadImportedFromDisk(announce: Bool = true) {
        guard !isDemo else { return }
        let local = Self.localCalendar()
        let now = Date()
        let loaded = ImportedSleepStore.load()
        let previousUpdated = importedArchive?.updatedAt
        importedArchive = loaded

        guard !connected else { return }
        let records = loaded.map { SleepAnalysis.classify($0.segments, calendar: local) } ?? []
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
        if let loaded, !loaded.records.isEmpty {
            message = nil
            importError = nil
            if announce && previousUpdated != loaded.updatedAt {
                importBanner = "已从\(loaded.sourceName)同步睡眠记录（当前共 \(loaded.records.count) 段）。"
            }
        }
    }

    @discardableResult
    func importText(_ text: String, sourceName: String) -> Result<SleepImportOutcome, SleepImportError> {
        guard !isDemo else { return .failure(.emptyInput) }
        let local = Self.localCalendar()
        let now = Date()
        do {
            let (archive, outcome) = try ImportedSleepStore.importText(
                text,
                sourceName: sourceName,
                now: now,
                calendar: local
            )
            applyImported(archive: archive, outcome: outcome, now: now, calendar: local)
            return .success(outcome)
        } catch let error as SleepImportError {
            importError = error.localizedDescription
            return .failure(error)
        } catch {
            importError = SleepImportError.storageFailed.localizedDescription
            return .failure(.storageFailed)
        }
    }

    @discardableResult
    func importFile(at url: URL, sourceName: String = "文件导入") -> Result<SleepImportOutcome, SleepImportError> {
        guard !isDemo else { return .failure(.emptyInput) }
        let local = Self.localCalendar()
        let now = Date()
        do {
            let (archive, outcome) = try ImportedSleepStore.importFile(
                at: url,
                sourceName: sourceName,
                now: now,
                calendar: local
            )
            applyImported(archive: archive, outcome: outcome, now: now, calendar: local)
            return .success(outcome)
        } catch let error as SleepImportError {
            importError = error.localizedDescription
            return .failure(error)
        } catch {
            importError = SleepImportError.unreadableFile.localizedDescription
            return .failure(.unreadableFile)
        }
    }

    func handleIncomingURL(_ url: URL) {
        guard !isDemo else { return }
        if url.isFileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            let result = importFile(at: url, sourceName: "文件导入")
            handleIncomingResult(result)
            return
        }

        guard url.scheme?.lowercased() == "sleephealth" else { return }
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let query = Dictionary(
            (components?.queryItems ?? []).compactMap { item in
                item.value.map { (item.name.lowercased(), $0) }
            },
            uniquingKeysWith: { _, latest in latest }
        )

        if let b64 = query["b64"], let decoded = decodeURLSafeBase64(b64) {
            handleIncomingResult(importText(decoded, sourceName: "快捷指令"))
            return
        }
        if let rawData = query["data"], !rawData.isEmpty {
            let text = query["encoding"]?.lowercased() == "base64"
                ? (decodeURLSafeBase64(rawData) ?? rawData)
                : rawData
            handleIncomingResult(importText(text, sourceName: "快捷指令"))
            return
        }
        if query["source"]?.lowercased() == "clipboard" || components?.host?.lowercased() == "import" {
            guard let clip = UIPasteboard.general.string, !clip.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                importError = "剪贴板里没有睡眠记录。请先运行快捷指令，再打开眠记。"
                sheet = .importSleep
                return
            }
            handleIncomingResult(importText(clip, sourceName: "快捷指令"))
        }
    }

    func clearImportedData() {
        guard !isDemo else { return }
        ImportedSleepStore.clear()
        importedArchive = nil
        importBanner = nil
        importError = nil
        if !connected {
            raw = []
            calendar = Self.localCalendar()
            end = Date()
            recalculate()
        }
    }

    private func applyImported(
        archive: ImportedSleepArchive,
        outcome: SleepImportOutcome,
        now: Date,
        calendar local: Calendar
    ) {
        importedArchive = archive
        if connected {
            connected = false
            save()
        }
        message = nil
        importError = nil
        importBanner = outcome.summaryText
        let selected = isLatest ? nil : day.date
        raw = SleepAnalysis.classify(archive.segments, calendar: local)
        calendar = local
        end = now
        recalculate()
        if let selected {
            index = days.firstIndex { local.isDate($0.date, inSameDayAs: selected) }
                ?? (selected < days[0].date ? 0 : days.count - 1)
        }
    }

    private func handleIncomingResult(_ result: Result<SleepImportOutcome, SleepImportError>) {
        switch result {
        case .success:
            tab = 0
            if sheet == .importSleep {
                sheet = nil
            }
        case .failure:
            sheet = .importSleep
        }
    }

    private func decodeURLSafeBase64(_ text: String) -> String? {
        var padded = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let remainder = padded.count % 4
        if remainder != 0 {
            padded += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: padded) else { return nil }
        return String(data: data, encoding: .utf8)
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
            var healthFailed = false
            do {
                records = try await HealthReader().read(ask: ask, now: now, calendar: local)
                connected = true
                save()
            } catch let failure as HealthReader.Failure {
                healthFailed = true
                if case .query = failure { canRetryRead = true }
                message = failure.message
            } catch {
                healthFailed = true
                message = "暂时无法读取睡眠。请解锁后重试，或打开「健康」检查权限。"
            }
            if healthFailed && !connected && hasImportedData {
                return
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

    func askAdvisor(
        scope: AdvisorScope,
        question: String,
        autoPreview: Bool = true,
        fromSheet: Bool = false
    ) {
        let trimmed = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let hadSheet = fromSheet || sheet != nil
        sheet = nil
        pendingAdvisorTrigger = AdvisorRequestTrigger(
            scope: scope,
            question: String(trimmed.prefix(AdvisorCodec.maxQuestionLength)),
            autoPreview: autoPreview,
            fromSheet: hadSheet
        )
        tab = 2
    }

    func consumeAdvisorTrigger() -> AdvisorRequestTrigger? {
        guard let trigger = pendingAdvisorTrigger else { return nil }
        pendingAdvisorTrigger = nil
        return trigger
    }

    func summary(scope: AdvisorScope, includeClock: Bool? = nil) -> String {
        SleepSummary.build(
            days: days,
            index: index,
            goal: goal,
            scope: scope,
            sourceLabel: sourceSummaryLabel,
            includeClock: includeClock ?? advisor.includeClock,
            calendar: calendar
        )
    }

    func summary(recent: Bool) -> String {
        summary(scope: recent ? .week : .night)
    }
}
