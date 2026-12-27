import Foundation

@main
struct ImportChecks {
    static func main() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        let now = ISO8601DateFormatter().date(from: "2026-12-27T18:00:00+08:00")!

        // 1. Shortcuts pipe format with ISO 8601, Chinese dates, inBed ignored, and nap
        let pipeText = """
        \u{FEFF}开始时间|结束时间|阶段
        2026-12-26T23:30:00+08:00|2026-12-27T07:50:00+08:00|卧床时间
        2026-12-26T23:42:00+08:00|2026-12-27T01:42:00+08:00|深度睡眠
        2026年12月27日 星期日 凌晨1:42|2026年12月27日 周日 上午5:42|核心睡眠
        2026/12/27 05:42|2026/12/27 06:04|清醒
        2026-12-27 06:04:00 GMT+8|2026-12-27 07:46:00 +0800|快速眼动睡眠
        2026年12月27日 下午1:24|2026年12月27日 下午1:50|睡眠
        """
        let pipeParsed = try SleepImportParser.parse(text: pipeText, now: now, calendar: cal)
        precondition(pipeParsed.segments.count == 5, "Expected 5 segments, got \(pipeParsed.segments.count)")
        precondition(pipeParsed.ignoredInBed == 1, "Expected 1 ignored inBed")
        precondition(pipeParsed.skippedInvalid == 0, "Expected 0 invalid lines")

        let sessions = SleepAnalysis.classify(pipeParsed.segments, calendar: cal)
        let days = SleepAnalysis.days(sessions, ending: now, calendar: cal, goal: 480, demo: false)
        let latest = days.last!
        precondition(latest.night?.minutes == 462, "Expected 462m (7h42m) night, got \(latest.night?.minutes ?? -1)")
        precondition(latest.night?.minutes(in: .deep) == 120, "Expected 120m deep")
        precondition(latest.night?.minutes(in: .core) == 240, "Expected 240m core")
        precondition(latest.night?.minutes(in: .awake) == 22, "Expected 22m awake")
        precondition(latest.night?.minutes(in: .rem) == 102, "Expected 102m rem")
        precondition(latest.naps.count == 1 && latest.napMinutes == 26, "Expected 1 nap of 26m")

        // 2. JSON format + English Shortcuts date format
        let jsonText = """
        [
          {"start":"Dec 26, 2026 at 11:42 PM","end":"Dec 27, 2026 at 7:46 AM","value":"Asleep Core"},
          {"start":"2026-12-27T13:24:00+08:00","end":"2026-12-27T13:50:00+08:00","stage":"In Bed"}
        ]
        """
        let jsonParsed = try SleepImportParser.parse(text: jsonText, now: now, calendar: cal)
        precondition(jsonParsed.segments.count == 1 && jsonParsed.ignoredInBed == 1, "JSON parse mismatch")
        precondition(jsonParsed.segments[0].stage == .core && jsonParsed.segments[0].minutes == 484)

        // 3. Streaming Apple Health export.xml (including old expired record >121d & non-sleep record)
        let xmlText = """
        <?xml version="1.0" encoding="UTF-8"?>
        <HealthData locale="zh_CN">
          <Record type="HKQuantityTypeIdentifierHeartRate" startDate="2026-12-27 01:00:00 +0800" endDate="2026-12-27 01:01:00 +0800" value="60"/>
          <Record type="HKCategoryTypeIdentifierSleepAnalysis" startDate="2026-12-26 23:42:00 +0800" endDate="2026-12-27 07:46:00 +0800" value="HKCategoryValueSleepAnalysisInBed"/>
          <Record type="HKCategoryTypeIdentifierSleepAnalysis" startDate="2026-12-26 23:42:00 +0800" endDate="2026-12-27 07:46:00 +0800" value="HKCategoryValueSleepAnalysisAsleepDeep"/>
          <Record type="HKCategoryTypeIdentifierSleepAnalysis" startDate="2025-01-01 23:00:00 +0800" endDate="2025-01-02 07:00:00 +0800" value="HKCategoryValueSleepAnalysisAsleepCore"/>
        </HealthData>
        """
        let xmlURL = FileManager.default.temporaryDirectory.appendingPathComponent("sleep-import-test.xml")
        defer { try? FileManager.default.removeItem(at: xmlURL) }
        try xmlText.write(to: xmlURL, atomically: true, encoding: .utf8)
        let xmlParsed = try SleepImportParser.parseFile(at: xmlURL, now: now, calendar: cal)
        precondition(xmlParsed.segments.count == 1 && xmlParsed.segments[0].stage == .deep)
        precondition(xmlParsed.ignoredInBed == 1 && xmlParsed.expiredOutsideWindow == 1)

        // 4. Merge, deduplication & local archive persistence
        let storeURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("sleep-import-store-\(UUID().uuidString).json")
        defer { ImportedSleepStore.clear(at: storeURL) }
        let first = try ImportedSleepStore.importText(pipeText, sourceName: "快捷指令", now: now, calendar: cal, url: storeURL)
        precondition(first.outcome.importedSegments == 5 && first.outcome.totalSegments == 5)
        let second = try ImportedSleepStore.importText(pipeText, sourceName: "快捷指令", now: now, calendar: cal, url: storeURL)
        precondition(second.outcome.totalSegments == 5, "Duplicate import must deduplicate")
        let loaded = ImportedSleepStore.load(from: storeURL)
        precondition(loaded?.segments.count == 5 && loaded?.sourceName == "快捷指令")

        // 5. Reject zip cleanly and report only-inBed error
        let zipURL = FileManager.default.temporaryDirectory.appendingPathComponent("export.zip")
        do {
            _ = try SleepImportParser.parseFile(at: zipURL, now: now, calendar: cal)
            fatalError("Zip file must return unsupportedZip")
        } catch let error as SleepImportError {
            precondition(error == .unsupportedZip)
        }

        do {
            _ = try SleepImportParser.parse(
                text: "2026-12-26T23:42:00+08:00|2026-12-27T07:46:00+08:00|卧床时间",
                now: now,
                calendar: cal
            )
            fatalError("inBed-only input must fail")
        } catch let error as SleepImportError {
            guard case .noSleepSegments(ignoredInBed: 1, expired: 0, invalid: 0) = error else {
                fatalError("Unexpected error: \(error)")
            }
        }

        print("Import checks passed")
    }
}
