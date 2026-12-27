import Foundation

private struct Fail: Error, CustomStringConvertible { let description: String }
private func check(_ ok: Bool, _ msg: String) throws {
    if !ok { throw Fail(description: msg) }
}

private func makeCalendar() -> Calendar {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
    return cal
}

private func makeDate(_ y: Int, _ m: Int, _ d: Int, _ h: Int, _ min: Int, cal: Calendar) -> Date {
    cal.date(from: DateComponents(calendar: cal, timeZone: cal.timeZone, year: y, month: m, day: d, hour: h, minute: min))!
}

@main
enum SummaryChecks {
    static func main() throws {
        let cal = makeCalendar()
        let demo = DemoData.generate(calendar: cal)
        let days = SleepAnalysis.days(demo.sessions, ending: demo.end, calendar: cal, goal: 480, demo: true)
        let latest = days.count - 1

        // 1. Single night with full stages, wakes, naps, 7d & 30d baselines
        let nightWithClock = SleepSummary.build(
            days: days,
            index: latest,
            goal: 480,
            scope: .night,
            sourceLabel: "模拟演示数据",
            includeClock: true,
            calendar: cal
        )
        try check(nightWithClock.contains("7小时42分"), "night duration")
        try check(nightWithClock.contains("入睡 23:42") && nightWithClock.contains("醒来 07:46"), "night clock")
        try check(nightWithClock.contains("深度睡眠") && nightWithClock.contains("核心睡眠") && nightWithClock.contains("快速眼动"), "night stages")
        try check(nightWithClock.contains("夜间清醒：记录到"), "night awake")
        try check(nightWithClock.contains("当日零星小睡：共 2 次，合计 38分钟"), "night naps")
        try check(nightWithClock.contains("此前 7 天基线") && nightWithClock.contains("此前 30 天基线"), "night baselines")
        try check(nightWithClock.count <= AdvisorCodec.maxSummaryLength, "night length cap")

        // 2. Single night with includeClock == false omits clock times
        let nightNoClock = SleepSummary.build(
            days: days,
            index: latest,
            goal: 480,
            scope: .night,
            sourceLabel: "本地导入（快捷指令）",
            includeClock: false,
            calendar: cal
        )
        try check(!nightNoClock.contains("入睡 23:42") && !nightNoClock.contains("醒来 07:46"), "clock omitted")
        try check(!nightNoClock.contains("13:24–13:50"), "nap clock omitted")
        try check(nightNoClock.contains("7小时42分") && nightNoClock.contains("深度睡眠"), "duration & stages kept")

        // 3. Missing night + nap day (index 85 in demo)
        let missingSummary = SleepSummary.build(
            days: days,
            index: 85,
            goal: 480,
            scope: .night,
            sourceLabel: "模拟演示数据",
            includeClock: true,
            calendar: cal
        )
        try check(missingSummary.contains("当晚主睡眠：缺失"), "missing night explicit")
        try check(missingSummary.contains("此前 7 天基线"), "missing night still has baseline")

        // 4. Unspecified-only & no-awake real recording must state limitations honestly
        let start = makeDate(2026, 12, 26, 23, 30, cal: cal)
        let end = makeDate(2026, 12, 27, 6, 30, cal: cal)
        let simpleSessions = SleepAnalysis.classify([SleepSegment(start: start, end: end, stage: .unspecified)], calendar: cal)
        let simpleDays = SleepAnalysis.days(simpleSessions, ending: end, calendar: cal, goal: 480, demo: false)
        let simpleSummary = SleepSummary.build(
            days: simpleDays,
            index: simpleDays.count - 1,
            goal: 480,
            scope: .night,
            sourceLabel: "Apple 健康（只读）",
            includeClock: true,
            calendar: cal
        )
        try check(simpleSummary.contains("缺少阶段细分记录"), "missing stages explicit")
        try check(simpleSummary.contains("未记录清醒片段"), "missing awake explicit")
        try check(!simpleSummary.contains("深度睡眠 0"), "never reports 0 deep sleep")

        // 5. 7-day scope summary
        let weekSummary = SleepSummary.build(
            days: days,
            index: latest,
            goal: 480,
            scope: .week,
            sourceLabel: "模拟演示数据",
            includeClock: true,
            calendar: cal
        )
        try check(weekSummary.contains("分析范围：近 7 天"), "week header")
        try check(weekSummary.contains("作息规律：平均入睡"), "week schedule regularity")
        try check(weekSummary.contains("长期参照：近 30 天"), "week 30d reference")
        try check(weekSummary.contains("最近 7 晚概览："), "week tail list")
        try check(weekSummary.contains("缺测"), "week shows missing night")
        try check(weekSummary.count <= AdvisorCodec.maxSummaryLength, "week length cap: \(weekSummary.count)")

        // 6. 30-day scope summary
        let monthSummary = SleepSummary.build(
            days: days,
            index: latest,
            goal: 480,
            scope: .month,
            sourceLabel: "模拟演示数据",
            includeClock: true,
            calendar: cal
        )
        try check(monthSummary.contains("分析范围：近 30 天"), "month header")
        try check(monthSummary.contains("工作日与周末对比"), "month weekday/weekend split")
        try check(monthSummary.contains("阶段变化：近 7 天均值"), "month half-window trend")
        try check(monthSummary.contains("最近 7 晚概览："), "month tail list")
        try check(monthSummary.count <= AdvisorCodec.maxSummaryLength, "month length cap: \(monthSummary.count)")

        print("SummaryChecks: all passed (night=\(nightWithClock.count), week=\(weekSummary.count), month=\(monthSummary.count) chars)")
    }
}
