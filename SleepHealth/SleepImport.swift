import Foundation

extension Notification.Name {
    static let sleepHealthDidImport = Notification.Name("com.kiyomi114514.SleepHealth.didImport")
}

struct ImportedSleepRecord: Codable, Sendable, Equatable {
    let start: Date
    let end: Date
    let stage: String

    init(segment: SleepSegment) {
        start = segment.start
        end = segment.end
        stage = segment.stage.rawValue
    }

    var segment: SleepSegment? {
        guard end > start, let parsed = SleepStage(rawValue: stage) else { return nil }
        return SleepSegment(start: start, end: end, stage: parsed)
    }
}

struct ImportedSleepArchive: Codable, Sendable, Equatable {
    let updatedAt: Date
    let sourceName: String
    let records: [ImportedSleepRecord]

    var segments: [SleepSegment] {
        records.compactMap(\.segment)
    }
}

struct SleepImportOutcome: Sendable, Equatable {
    let importedSegments: Int
    let totalSegments: Int
    let ignoredInBed: Int
    let skippedInvalid: Int
    let expiredOutsideWindow: Int
    let sourceName: String

    var summaryText: String {
        var parts = ["已同步 \(importedSegments) 段睡眠（当前共 \(totalSegments) 段）"]
        if ignoredInBed > 0 {
            parts.append("已自动忽略 \(ignoredInBed) 段仅卧床记录")
        }
        return parts.joined(separator: "，") + "。"
    }
}

enum SleepImportError: LocalizedError, Equatable, Sendable {
    case emptyInput
    case unsupportedZip
    case fileTooLarge
    case unreadableFile
    case noSleepSegments(ignoredInBed: Int, expired: Int, invalid: Int)
    case storageFailed

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "没有检测到可导入的睡眠内容。"
        case .unsupportedZip:
            return "请先在「文件」中轻点一次 export.zip 解压，再选择里面的 export.xml。"
        case .fileTooLarge:
            return "所选文本文件过大（超过 20 MB）。若导入苹果健康全量导出，请选择 export.xml。"
        case .unreadableFile:
            return "未能读取所选文件，请确认文件位于本机或已从云盘下载完成。"
        case let .noSleepSegments(ignoredInBed, expired, invalid):
            if expired > 0 {
                return "找到了 \(expired) 段睡眠记录，但均早于最近 121 天，无法显示在近 90 天视图中。"
            }
            if ignoredInBed > 0 && invalid == 0 {
                return "仅检测到 \(ignoredInBed) 段「卧床时间」，不包含实际睡眠阶段或入睡记录。"
            }
            return "未能从内容中识别出有效的睡眠记录。请按「开始时间|结束时间|阶段」格式或导入苹果健康 export.xml。"
        case .storageFailed:
            return "已解析睡眠记录，但写入本机存储失败，请检查设备剩余空间后重试。"
        }
    }
}

struct SleepImportParseResult: Sendable, Equatable {
    let segments: [SleepSegment]
    let ignoredInBed: Int
    let skippedInvalid: Int
    let expiredOutsideWindow: Int
}

enum SleepImportParser {
    static let windowDays = 121
    static let maxTextFileBytes = 20 * 1024 * 1024

    static func parse(text: String, now: Date, calendar: Calendar) throws -> SleepImportParseResult {
        let cleaned = stripBOM(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { throw SleepImportError.emptyInput }

        let result: SleepImportParseResult
        if looksLikeAppleHealthXML(cleaned) {
            result = try parseAppleHealthXML(data: Data(cleaned.utf8), now: now, calendar: calendar)
        } else if cleaned.first == "[" || cleaned.first == "{" {
            result = try parseJSON(text: cleaned, now: now, calendar: calendar)
        } else {
            result = parseDelimitedLines(text: cleaned, now: now, calendar: calendar)
        }

        guard !result.segments.isEmpty else {
            throw SleepImportError.noSleepSegments(
                ignoredInBed: result.ignoredInBed,
                expired: result.expiredOutsideWindow,
                invalid: result.skippedInvalid
            )
        }
        return result
    }

    static func parseFile(at url: URL, now: Date, calendar: Calendar) throws -> SleepImportParseResult {
        if url.pathExtension.lowercased() == "zip" {
            throw SleepImportError.unsupportedZip
        }

        let isXML: Bool
        if url.pathExtension.lowercased() == "xml" {
            isXML = true
        } else {
            let prefix = readPrefix(url: url, limit: 1024)
            isXML = prefix.map(looksLikeAppleHealthXML) ?? false
        }

        if isXML {
            let result = try parseAppleHealthXML(url: url, now: now, calendar: calendar)
            guard !result.segments.isEmpty else {
                throw SleepImportError.noSleepSegments(
                    ignoredInBed: result.ignoredInBed,
                    expired: result.expiredOutsideWindow,
                    invalid: result.skippedInvalid
                )
            }
            return result
        }

        let values = try? url.resourceValues(forKeys: [.fileSizeKey])
        if let size = values?.fileSize, size > maxTextFileBytes {
            throw SleepImportError.fileTooLarge
        }

        guard let data = try? Data(contentsOf: url),
              let text = decodeText(data) else {
            throw SleepImportError.unreadableFile
        }
        return try parse(text: text, now: now, calendar: calendar)
    }

    static func merge(
        existing: [SleepSegment],
        incoming: [SleepSegment],
        now: Date,
        calendar: Calendar
    ) -> [SleepSegment] {
        let cutoff = windowStart(now: now, calendar: calendar)
        let upper = now.addingTimeInterval(24 * 3600)
        var seen = Set<SegmentKey>()
        var merged = [SleepSegment]()
        for seg in existing + incoming {
            guard seg.end > seg.start, seg.end >= cutoff, seg.start <= upper else { continue }
            let key = SegmentKey(
                startSec: Int64(seg.start.timeIntervalSince1970.rounded()),
                endSec: Int64(seg.end.timeIntervalSince1970.rounded()),
                stage: seg.stage
            )
            if seen.insert(key).inserted {
                merged.append(seg)
            }
        }
        merged.sort { lhs, rhs in
            if lhs.start != rhs.start { return lhs.start < rhs.start }
            if lhs.end != rhs.end { return lhs.end < rhs.end }
            return lhs.stage.rawValue < rhs.stage.rawValue
        }
        return merged
    }

    // MARK: - Apple Health XML (Streaming)

    private static func parseAppleHealthXML(data: Data, now: Date, calendar: Calendar) throws -> SleepImportParseResult {
        let parser = XMLParser(data: data)
        return runXMLParser(parser, now: now, calendar: calendar)
    }

    private static func parseAppleHealthXML(url: URL, now: Date, calendar: Calendar) throws -> SleepImportParseResult {
        guard let parser = XMLParser(contentsOf: url) else {
            throw SleepImportError.unreadableFile
        }
        return runXMLParser(parser, now: now, calendar: calendar)
    }

    private static func runXMLParser(_ parser: XMLParser, now: Date, calendar: Calendar) -> SleepImportParseResult {
        let delegate = AppleHealthSleepXMLDelegate(
            cutoff: windowStart(now: now, calendar: calendar),
            upper: now.addingTimeInterval(24 * 3600),
            timeZone: calendar.timeZone
        )
        parser.delegate = delegate
        _ = parser.parse()
        return SleepImportParseResult(
            segments: delegate.segments,
            ignoredInBed: delegate.ignoredInBed,
            skippedInvalid: delegate.skippedInvalid,
            expiredOutsideWindow: delegate.expired
        )
    }

    // MARK: - JSON

    private static func parseJSON(text: String, now: Date, calendar: Calendar) throws -> SleepImportParseResult {
        guard let data = text.data(using: .utf8),
              let raw = try? JSONSerialization.jsonObject(with: data) else {
            return parseDelimitedLines(text: text, now: now, calendar: calendar)
        }

        let items: [[String: Any]]
        if let array = raw as? [[String: Any]] {
            items = array
        } else if let dict = raw as? [String: Any] {
            if let nested = (dict["segments"] ?? dict["records"] ?? dict["samples"] ?? dict["data"]) as? [[String: Any]] {
                items = nested
            } else {
                items = [dict]
            }
        } else {
            return SleepImportParseResult(segments: [], ignoredInBed: 0, skippedInvalid: 1, expiredOutsideWindow: 0)
        }

        let cutoff = windowStart(now: now, calendar: calendar)
        let upper = now.addingTimeInterval(24 * 3600)
        var segments = [SleepSegment]()
        var ignoredInBed = 0
        var skippedInvalid = 0
        var expired = 0

        for item in items {
            let lower = Dictionary(
                item.map { ($0.key.lowercased(), $0.value) },
                uniquingKeysWith: { _, latest in latest }
            )
            let startVal = lower["start"] ?? lower["startdate"] ?? lower["start_date"] ?? lower["from"]
            let endVal = lower["end"] ?? lower["enddate"] ?? lower["end_date"] ?? lower["to"]
            let stageVal = (lower["stage"] ?? lower["value"] ?? lower["type"] ?? lower["kind"]) as? String

            guard let start = parseDateValue(startVal, timeZone: calendar.timeZone),
                  let end = parseDateValue(endVal, timeZone: calendar.timeZone),
                  end > start else {
                skippedInvalid += 1
                continue
            }

            switch parseStage(stageVal ?? "asleep") {
            case .inBed:
                ignoredInBed += 1
            case .unknown:
                skippedInvalid += 1
            case .stage(let stage):
                if end < cutoff || start > upper {
                    expired += 1
                } else {
                    segments.append(SleepSegment(start: start, end: end, stage: stage))
                }
            }
        }

        return SleepImportParseResult(
            segments: segments,
            ignoredInBed: ignoredInBed,
            skippedInvalid: skippedInvalid,
            expiredOutsideWindow: expired
        )
    }

    // MARK: - Delimited Lines (Shortcuts Pipe / Tab / CSV)

    private static func parseDelimitedLines(text: String, now: Date, calendar: Calendar) -> SleepImportParseResult {
        let cutoff = windowStart(now: now, calendar: calendar)
        let upper = now.addingTimeInterval(24 * 3600)
        var segments = [SleepSegment]()
        var ignoredInBed = 0
        var skippedInvalid = 0
        var expired = 0

        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")

        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }

            let fields = splitLine(line)
            if fields.count < 2 {
                skippedInvalid += 1
                continue
            }
            if isHeaderRow(fields) { continue }

            guard let parsed = extractLineTuple(fields, timeZone: calendar.timeZone) else {
                skippedInvalid += 1
                continue
            }

            switch parsed.stage {
            case .inBed:
                ignoredInBed += 1
            case .unknown:
                skippedInvalid += 1
            case .stage(let stage):
                if parsed.end < cutoff || parsed.start > upper {
                    expired += 1
                } else {
                    segments.append(SleepSegment(start: parsed.start, end: parsed.end, stage: stage))
                }
            }
        }

        return SleepImportParseResult(
            segments: segments,
            ignoredInBed: ignoredInBed,
            skippedInvalid: skippedInvalid,
            expiredOutsideWindow: expired
        )
    }

    private static func extractLineTuple(
        _ fields: [String],
        timeZone: TimeZone
    ) -> (start: Date, end: Date, stage: ParsedStage)? {
        // Primary order: start | end | stage
        if let s = parseDate(fields[0], timeZone: timeZone),
           let e = parseDate(fields[1], timeZone: timeZone),
           e > s {
            let stageText = fields.count >= 3 ? fields[2] : "asleep"
            return (s, e, parseStage(stageText))
        }
        // Fallback order: stage | start | end
        if fields.count >= 3,
           let s = parseDate(fields[1], timeZone: timeZone),
           let e = parseDate(fields[2], timeZone: timeZone),
           e > s {
            return (s, e, parseStage(fields[0]))
        }
        return nil
    }

    private static func splitLine(_ line: String) -> [String] {
        let normalized = line
            .replacingOccurrences(of: "｜", with: "|")
            .replacingOccurrences(of: "，", with: ",")
        if normalized.contains("|") {
            return normalized.split(separator: "|", omittingEmptySubsequences: false)
                .map { cleanField(String($0)) }
        }
        if normalized.contains("\t") {
            return normalized.split(separator: "\t", omittingEmptySubsequences: false)
                .map { cleanField(String($0)) }
        }
        if normalized.contains(";") {
            return normalized.split(separator: ";", omittingEmptySubsequences: false)
                .map { cleanField(String($0)) }
        }
        return splitCSV(normalized)
    }

    private static func splitCSV(_ line: String) -> [String] {
        var result = [String]()
        var current = ""
        var inQuotes = false
        for ch in line {
            if ch == "\"" {
                inQuotes.toggle()
            } else if ch == "," && !inQuotes {
                result.append(cleanField(current))
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(cleanField(current))
        return result
    }

    private static func cleanField(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.count >= 2, text.first == "\"", text.last == "\"" {
            text = String(text.dropFirst().dropLast())
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isHeaderRow(_ fields: [String]) -> Bool {
        let first = fields[0].lowercased()
        return ["start", "startdate", "start_date", "开始", "开始时间", "开始日期", "stage", "阶段", "value", "值"]
            .contains { first == $0 }
    }

    // MARK: - Stage Mapping

    enum ParsedStage: Equatable {
        case stage(SleepStage)
        case inBed
        case unknown
    }

    static func parseStage(_ raw: String) -> ParsedStage {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return .stage(.unspecified) }
        let key = trimmed.lowercased().replacingOccurrences(of: "_", with: " ")

        if key == "inbed" || key == "in bed" || key.contains("sleepanalysisinbed")
            || trimmed.contains("卧床") || trimmed.contains("在床上") || trimmed == "就寝" {
            return .inBed
        }
        if key == "core" || key == "c" || key == "asleepcore" || key == "asleep core"
            || key.contains("asleepcore") || trimmed.contains("核心") || trimmed.contains("浅睡") || trimmed.contains("浅度") {
            return .stage(.core)
        }
        if key == "deep" || key == "d" || key == "asleepdeep" || key == "asleep deep"
            || key.contains("asleepdeep") || trimmed.contains("深睡") || trimmed.contains("深度") {
            return .stage(.deep)
        }
        if key == "rem" || key == "r" || key == "asleeprem" || key == "asleep rem"
            || key.contains("asleeprem") || trimmed.contains("快速眼动") || trimmed.contains("快速动眼") || trimmed.contains("眼动") {
            return .stage(.rem)
        }
        if key == "awake" || key == "a" || key == "w" || key.contains("sleepanalysisawake")
            || trimmed.contains("清醒") || trimmed.contains("醒着") || trimmed.contains("苏醒") {
            return .stage(.awake)
        }
        if key == "asleep" || key == "sleep" || key == "s" || key == "u" || key == "unspecified"
            || key == "asleepunspecified" || key == "asleep unspecified"
            || key.contains("asleepunspecified") || key.hasSuffix("sleepanalysisasleep")
            || trimmed == "睡眠" || trimmed == "已入睡" || trimmed == "未分期"
            || trimmed.contains("入睡") || trimmed.contains("未指定") || trimmed.contains("一般睡眠") {
            return .stage(.unspecified)
        }
        return .unknown
    }

    // MARK: - Date Parsing (ISO-8601, Apple Health XML, Chinese/English Shortcuts, Unix)

    private static func parseDateValue(_ value: Any?, timeZone: TimeZone) -> Date? {
        if let number = value as? Double {
            return dateFromUnix(number)
        }
        if let number = value as? Int {
            return dateFromUnix(Double(number))
        }
        if let text = value as? String {
            return parseDate(text, timeZone: timeZone)
        }
        return nil
    }

    static func parseDate(_ raw: String, timeZone: TimeZone) -> Date? {
        let text = raw
            .replacingOccurrences(of: "：", with: ":")
            .replacingOccurrences(of: "\u{202F}", with: " ")
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        // 1. Numeric Unix timestamp (seconds or milliseconds)
        if let numeric = Double(text), numeric > 1_000_000_000 {
            return dateFromUnix(numeric)
        }

        // 2. ISO-8601 (with or without fractional seconds)
        if text.contains("T") {
            let isoFrac = ISO8601DateFormatter()
            isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let d = isoFrac.date(from: text) { return d }

            let iso = ISO8601DateFormatter()
            iso.formatOptions = [.withInternetDateTime]
            if let d = iso.date(from: text) { return d }
        }

        // 3. Explicit numeric / Chinese calendar date parsing (timezone-safe, locale-independent)
        if let d = parseStructuredDate(text, defaultTimeZone: timeZone) {
            return d
        }

        // 4. English Shortcuts default formats (e.g. "Dec 26, 2026 at 11:42 PM")
        let posixFormats = [
            "MMM d, yyyy 'at' h:mm:ss a",
            "MMM d, yyyy 'at' h:mm a",
            "MMM d, yyyy 'at' HH:mm:ss",
            "MMM d, yyyy 'at' HH:mm",
            "d MMM yyyy 'at' HH:mm:ss",
            "d MMM yyyy 'at' HH:mm",
            "d MMM yyyy 'at' h:mm a",
            "yyyy-MM-dd'T'HH:mm:ssZ",
            "yyyy-MM-dd HH:mm:ss Z",
            "yyyy-MM-dd HH:mm:ssZZZZZ"
        ]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        for format in posixFormats {
            formatter.dateFormat = format
            if let d = formatter.date(from: text) { return d }
        }

        return nil
    }

    private static func dateFromUnix(_ value: Double) -> Date? {
        if value > 1_000_000_000_000 {
            return Date(timeIntervalSince1970: value / 1000.0)
        }
        return Date(timeIntervalSince1970: value)
    }

    // Matches:
    // - "2026-12-26 23:42:00 +0800" / "2026-12-26 23:42:00 +08:00" / "2026-12-26T23:42:00+0800"
    // - "2026-12-26 23:42" / "2026/12/26 23:42:00"
    // - "2026年12月26日 23:42" / "2026年12月26日 下午11:42" / "2026/12/26 上午7:46"
    private static func parseStructuredDate(_ text: String, defaultTimeZone: TimeZone) -> Date? {
        let pattern = #"^(\d{4})[-/年](\d{1,2})[-/月](\d{1,2})日?(?:[T\s,]+)?(?:(?:星期|周)[一二三四五六日天]\s*)?(上午|下午|晚上|凌晨|中午|AM|PM|am|pm)?\s*(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?\s*(AM|PM|am|pm)?\s*(?:(?:GMT|UTC)?(Z|[+-]\d{1,2}(?::?\d{2})?))?$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
            return nil
        }

        func group(_ idx: Int) -> String? {
            let range = match.range(at: idx)
            guard range.location != NSNotFound, let swiftRange = Range(range, in: text) else { return nil }
            return String(text[swiftRange])
        }

        guard let year = group(1).flatMap(Int.init),
              let month = group(2).flatMap(Int.init),
              let day = group(3).flatMap(Int.init),
              var hour = group(5).flatMap(Int.init),
              let minute = group(6).flatMap(Int.init) else {
            return nil
        }
        let second = group(7).flatMap(Int.init) ?? 0
        let meridiem = (group(4) ?? group(8))?.lowercased()

        if let meridiem {
            switch meridiem {
            case "am", "上午", "凌晨":
                if hour == 12 { hour = 0 }
            case "中午":
                if (1...5).contains(hour) { hour += 12 }
            case "pm", "下午", "晚上":
                if (1...11).contains(hour) { hour += 12 }
            default:
                break
            }
        }

        guard (1...12).contains(month), (1...31).contains(day),
              (0...23).contains(hour), (0...59).contains(minute), (0...59).contains(second) else {
            return nil
        }

        let tz: TimeZone
        if let tzToken = group(9) {
            guard let parsedTZ = parseTimeZone(tzToken) else { return nil }
            tz = parsedTZ
        } else {
            tz = defaultTimeZone
        }

        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let comps = DateComponents(
            calendar: cal,
            timeZone: tz,
            year: year,
            month: month,
            day: day,
            hour: hour,
            minute: minute,
            second: second
        )
        return cal.date(from: comps)
    }

    private static func parseTimeZone(_ token: String) -> TimeZone? {
        if token == "Z" { return TimeZone(secondsFromGMT: 0) }
        let compact = token.replacingOccurrences(of: ":", with: "")
        guard let sign = compact.first, (sign == "+" || sign == "-") else { return nil }
        let digits = compact.dropFirst()
        let hh: Int
        let mm: Int
        if digits.count == 1 || digits.count == 2 {
            guard let parsedH = Int(digits) else { return nil }
            hh = parsedH
            mm = 0
        } else if digits.count == 4 {
            guard let parsedH = Int(digits.prefix(2)),
                  let parsedM = Int(digits.suffix(2)) else { return nil }
            hh = parsedH
            mm = parsedM
        } else {
            return nil
        }
        guard (0...18).contains(hh), (0...59).contains(mm) else { return nil }
        let offset = (hh * 3600 + mm * 60) * (sign == "-" ? -1 : 1)
        return TimeZone(secondsFromGMT: offset)
    }

    // MARK: - Helpers

    private struct SegmentKey: Hashable {
        let startSec: Int64
        let endSec: Int64
        let stage: SleepStage
    }

    private static func windowStart(now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: -windowDays, to: calendar.startOfDay(for: now))!
    }

    private static func stripBOM(_ text: String) -> String {
        text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    private static func looksLikeAppleHealthXML(_ text: String) -> Bool {
        text.contains("<HealthData") || text.contains("HKCategoryTypeIdentifierSleepAnalysis")
    }

    private static func readPrefix(url: URL, limit: Int) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: limit) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func decodeText(_ data: Data) -> String? {
        if let utf8 = String(data: data, encoding: .utf8) { return utf8 }
        if let utf16 = String(data: data, encoding: .utf16) { return utf16 }
        return nil
    }
}

private final class AppleHealthSleepXMLDelegate: NSObject, XMLParserDelegate {
    let cutoff: Date
    let upper: Date
    let timeZone: TimeZone
    var segments = [SleepSegment]()
    var ignoredInBed = 0
    var skippedInvalid = 0
    var expired = 0

    init(cutoff: Date, upper: Date, timeZone: TimeZone) {
        self.cutoff = cutoff
        self.upper = upper
        self.timeZone = timeZone
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard elementName == "Record",
              attributeDict["type"] == "HKCategoryTypeIdentifierSleepAnalysis" else {
            return
        }
        guard let startStr = attributeDict["startDate"],
              let endStr = attributeDict["endDate"],
              let start = SleepImportParser.parseDate(startStr, timeZone: timeZone),
              let end = SleepImportParser.parseDate(endStr, timeZone: timeZone),
              end > start else {
            skippedInvalid += 1
            return
        }

        let value = attributeDict["value"] ?? ""
        switch SleepImportParser.parseStage(value) {
        case .inBed:
            ignoredInBed += 1
        case .unknown:
            skippedInvalid += 1
        case .stage(let stage):
            if end < cutoff || start > upper {
                expired += 1
            } else {
                segments.append(SleepSegment(start: start, end: end, stage: stage))
            }
        }
    }
}

enum ImportedSleepStore {
    static func defaultFileURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base
            .appendingPathComponent("SleepHealth", isDirectory: true)
            .appendingPathComponent("imported-sleep.json", isDirectory: false)
    }

    static func load(from url: URL = defaultFileURL()) -> ImportedSleepArchive? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(ImportedSleepArchive.self, from: data)
    }

    static func save(_ archive: ImportedSleepArchive, to url: URL = defaultFileURL()) throws {
        let dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(archive)
        #if os(iOS)
        let writeOptions: Data.WritingOptions = [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        let writeOptions: Data.WritingOptions = [.atomic]
        #endif
        try data.write(to: url, options: writeOptions)
        var resourceURL = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? resourceURL.setResourceValues(values)
    }

    static func clear(at url: URL = defaultFileURL()) {
        try? FileManager.default.removeItem(at: url)
    }

    static func importText(
        _ text: String,
        sourceName: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        url: URL = defaultFileURL()
    ) throws -> (archive: ImportedSleepArchive, outcome: SleepImportOutcome) {
        let parsed = try SleepImportParser.parse(text: text, now: now, calendar: calendar)
        return try persist(parsed: parsed, sourceName: sourceName, now: now, calendar: calendar, url: url)
    }

    static func importFile(
        at fileURL: URL,
        sourceName: String,
        now: Date = Date(),
        calendar: Calendar = .current,
        storageURL: URL = defaultFileURL()
    ) throws -> (archive: ImportedSleepArchive, outcome: SleepImportOutcome) {
        let parsed = try SleepImportParser.parseFile(at: fileURL, now: now, calendar: calendar)
        return try persist(parsed: parsed, sourceName: sourceName, now: now, calendar: calendar, url: storageURL)
    }

    private static func persist(
        parsed: SleepImportParseResult,
        sourceName: String,
        now: Date,
        calendar: Calendar,
        url: URL
    ) throws -> (archive: ImportedSleepArchive, outcome: SleepImportOutcome) {
        let existing = load(from: url)?.segments ?? []
        let merged = SleepImportParser.merge(
            existing: existing,
            incoming: parsed.segments,
            now: now,
            calendar: calendar
        )
        let archive = ImportedSleepArchive(
            updatedAt: now,
            sourceName: sourceName,
            records: merged.map(ImportedSleepRecord.init(segment:))
        )
        do {
            try save(archive, to: url)
        } catch {
            throw SleepImportError.storageFailed
        }
        let outcome = SleepImportOutcome(
            importedSegments: parsed.segments.count,
            totalSegments: merged.count,
            ignoredInBed: parsed.ignoredInBed,
            skippedInvalid: parsed.skippedInvalid,
            expiredOutsideWindow: parsed.expiredOutsideWindow,
            sourceName: sourceName
        )
        return (archive, outcome)
    }
}
