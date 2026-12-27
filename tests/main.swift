import Foundation

// MARK: - 测试辅助工具

private func expect(
    _ condition: @autoclosure () -> Bool,
    _ message: @autoclosure () -> String,
    file: StaticString = #fileID,
    line: UInt = #line
) {
    precondition(condition(), "[\(file):\(line)] 断言失败: \(message())")
}

private func makeCalendar(timeZoneID: String) -> Calendar {
    guard let tz = TimeZone(identifier: timeZoneID) else {
        preconditionFailure("无法创建时区: \(timeZoneID)")
    }
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = tz
    calendar.locale = Locale(identifier: "zh_CN")
    return calendar
}

private func makeDate(
    _ calendar: Calendar,
    _ year: Int,
    _ month: Int,
    _ day: Int,
    _ hour: Int,
    _ minute: Int,
    second: Int = 0
) -> Date {
    let components = DateComponents(
        calendar: calendar,
        timeZone: calendar.timeZone,
        year: year,
        month: month,
        day: day,
        hour: hour,
        minute: minute,
        second: second
    )
    guard let date = calendar.date(from: components) else {
        preconditionFailure("无法构造日期: \(year)-\(month)-\(day) \(hour):\(minute):\(second)")
    }
    return date
}

private func segment(
    _ calendar: Calendar,
    _ y1: Int, _ m1: Int, _ d1: Int, _ h1: Int, _ min1: Int,
    _ y2: Int, _ m2: Int, _ d2: Int, _ h2: Int, _ min2: Int,
    _ stage: SleepStage
) -> SleepSegment {
    SleepSegment(
        start: makeDate(calendar, y1, m1, d1, h1, min1),
        end: makeDate(calendar, y2, m2, d2, h2, min2),
        stage: stage
    )
}

private func findDay(_ days: [SleepDay], in calendar: Calendar, year: Int, month: Int, day: Int) -> SleepDay {
    let target = calendar.startOfDay(for: makeDate(calendar, year, month, day, 12, 0))
    guard let found = days.first(where: { $0.date == target }) else {
        preconditionFailure("未在返回结果中找到日期 \(year)-\(month)-\(day)")
    }
    return found
}

// MARK: - 1. P6 合成样例（12 月 27 日）

private func testP6DemoSample() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")
    let demo = DemoData.generate(calendar: cal)
    let days = SleepAnalysis.days(demo.sessions, ending: demo.end, calendar: cal, goal: 480, demo: true)
    expect(days.count == 90, "days 应固定返回 90 天，实际 \(days.count)")

    guard let dec27 = days.first(where: {
        let p = cal.dateComponents([.month, .day], from: $0.date)
        return p.month == 12 && p.day == 27
    }) else {
        preconditionFailure("P6 样例缺少 12 月 27 日")
    }
    guard let night = dec27.night else {
        preconditionFailure("12 月 27 日缺少主睡眠")
    }

    let startParts = cal.dateComponents([.month, .day, .hour, .minute], from: night.start)
    let endParts = cal.dateComponents([.month, .day, .hour, .minute], from: night.end)
    expect(startParts.month == 12 && startParts.day == 26 && startParts.hour == 23 && startParts.minute == 42,
           "12 月 27 日主睡眠入睡应为 12-26 23:42，实际 \(startParts)")
    expect(endParts.month == 12 && endParts.day == 27 && endParts.hour == 7 && endParts.minute == 46,
           "12 月 27 日主睡眠醒来应为 12-27 07:46，实际 \(endParts)")

    let spanMinutes = Int((night.end.timeIntervalSince(night.start) / 60).rounded())
    expect(spanMinutes == 484, "总跨度应为 484 分钟，实际 \(spanMinutes)")
    expect(night.minutes(in: .awake) == 22, "清醒时长应为 22 分钟，实际 \(night.minutes(in: .awake))")
    expect(night.minutes == 462, "主睡眠应为 462 分钟，实际 \(night.minutes)")
    expect(duration(night.minutes) == "7小时42分", "格式化时长应为 7小时42分，实际 \(duration(night.minutes))")
    expect(night.unknown == 0, "样例主睡眠不应存在未覆盖空洞，实际 \(night.unknown)")
    expect(night.efficiency == 93, "demo 效率应为 93%，实际 \(String(describing: night.efficiency))")
    expect(dec27.baselineCount > 0 && dec27.score != nil, "demo 模式下 12 月 27 日应有评分与基线")

    expect(dec27.naps.count == 2, "12 月 27 日应有 2 次小睡，实际 \(dec27.naps.count)")
    let nap0Start = cal.dateComponents([.hour, .minute], from: dec27.naps[0].start)
    let nap0End = cal.dateComponents([.hour, .minute], from: dec27.naps[0].end)
    let nap1Start = cal.dateComponents([.hour, .minute], from: dec27.naps[1].start)
    let nap1End = cal.dateComponents([.hour, .minute], from: dec27.naps[1].end)
    expect(nap0Start.hour == 13 && nap0Start.minute == 24 && nap0End.hour == 13 && nap0End.minute == 50,
           "首次小睡应为 13:24–13:50")
    expect(dec27.naps[0].minutes == 26, "首次小睡应为 26 分钟，实际 \(dec27.naps[0].minutes)")
    expect(nap1Start.hour == 16 && nap1Start.minute == 22 && nap1End.hour == 16 && nap1End.minute == 34,
           "第二次小睡应为 16:22–16:34")
    expect(dec27.naps[1].minutes == 12, "第二次小睡应为 12 分钟，实际 \(dec27.naps[1].minutes)")
    expect(dec27.napMinutes == 38, "小睡合计应为 38 分钟，实际 \(dec27.napMinutes)")
    expect(duration(dec27.napMinutes) == "38分钟", "小睡合计文案应为 38分钟")

    // 修改目标不改动实际主睡眠时长与小睡时长
    let daysLowerGoal = SleepAnalysis.days(demo.sessions, ending: demo.end, calendar: cal, goal: 420, demo: true)
    guard let dec27LowerGoal = daysLowerGoal.first(where: { $0.date == dec27.date }) else {
        preconditionFailure("修改目标后未找到 12 月 27 日")
    }
    expect(dec27LowerGoal.night?.minutes == 462, "修改目标不得改动主睡眠时长")
    expect(dec27LowerGoal.napMinutes == 38, "修改目标不得改动小睡时长")
    expect(dec27LowerGoal.average == dec27.average, "修改目标不得改动历史均值")
    expect(dec27.score?.parts[0].1 == 58 && dec27LowerGoal.score?.parts[0].1 == 60,
           "修改目标应仅更新目标得分项")

    // 真实模式（demo: false）不补造效率与评分
    let realDays = SleepAnalysis.days(demo.sessions, ending: demo.end, calendar: cal, goal: 480, demo: false)
    guard let realDec27 = realDays.first(where: { $0.date == dec27.date }) else {
        preconditionFailure("真实模式下未找到 12 月 27 日")
    }
    expect(realDec27.night?.minutes == 462 && realDec27.napMinutes == 38, "真实模式核心时长口径应与样例一致")
    expect(realDec27.night?.efficiency == nil && realDec27.score == nil, "真实模式不应输出演示效率和评分")
}

// MARK: - 2. 时区切换、跨午夜与夏令时（DST）

private func testTimeZoneAndDST() {
    let utc = makeCalendar(timeZoneID: "UTC")
    let shanghai = makeCalendar(timeZoneID: "Asia/Shanghai")
    let losAngeles = makeCalendar(timeZoneID: "America/Los_Angeles")
    let newYork = makeCalendar(timeZoneID: "America/New_York")

    // 同一绝对时间段（UTC 15:30–23:30，480 分钟）在不同时区下的归属与分类
    let absStart = makeDate(utc, 2026, 5, 10, 15, 30)
    let absEnd = makeDate(utc, 2026, 5, 10, 23, 30)
    let sample = [SleepSegment(start: absStart, end: absEnd, stage: .core)]

    // 上海（UTC+8）：5-10 23:30 至 5-11 07:30 -> 跨午夜主睡眠，归属醒来日 5-11
    let shSessions = SleepAnalysis.classify(sample, calendar: shanghai)
    expect(shSessions.count == 1 && shSessions[0].kind == .main && shSessions[0].minutes == 480,
           "上海时区应识别为 480 分钟主睡眠")
    let shDays = SleepAnalysis.days(
        shSessions,
        ending: makeDate(shanghai, 2026, 5, 11, 12, 0),
        calendar: shanghai,
        goal: 480,
        demo: false
    )
    expect(findDay(shDays, in: shanghai, year: 2026, month: 5, day: 10).night == nil,
           "跨午夜睡眠不应归属入睡日 5-10")
    expect(findDay(shDays, in: shanghai, year: 2026, month: 5, day: 11).night?.minutes == 480,
           "跨午夜睡眠应归属醒来日 5-11")

    // 洛杉矶（PDT UTC-7）：5-10 08:30 至 16:30 -> 白天长睡，归类为 .ambiguous 且归属 5-10
    let laSessions = SleepAnalysis.classify(sample, calendar: losAngeles)
    expect(laSessions.count == 1 && laSessions[0].kind == .ambiguous && laSessions[0].minutes == 480,
           "洛杉矶时区同一绝对时段应判为歧义白天长睡")
    let laDays = SleepAnalysis.days(
        laSessions,
        ending: makeDate(losAngeles, 2026, 5, 11, 12, 0),
        calendar: losAngeles,
        goal: 480,
        demo: false
    )
    expect(findDay(laDays, in: losAngeles, year: 2026, month: 5, day: 10).sessions.count == 1,
           "洛杉矶时区该段应归属 5-10")

    // 夏令时春季拨快（2026-03-08 02:00 EST -> 03:00 EDT）：23:00–07:00 实际仅 7 小时（420 分钟）
    let springSample = [segment(newYork, 2026, 3, 7, 23, 0, 2026, 3, 8, 7, 0, .core)]
    let springSessions = SleepAnalysis.classify(springSample, calendar: newYork)
    expect(springSessions.count == 1 && springSessions[0].kind == .main && springSessions[0].minutes == 420,
           "夏令时春季拨快夜实际睡眠应为 420 分钟，实际 \(springSessions.first?.minutes ?? -1)")
    let springDays = SleepAnalysis.days(
        springSessions,
        ending: makeDate(newYork, 2026, 3, 9, 12, 0),
        calendar: newYork,
        goal: 480,
        demo: false
    )
    let mar8 = findDay(springDays, in: newYork, year: 2026, month: 3, day: 8)
    let mar9 = findDay(springDays, in: newYork, year: 2026, month: 3, day: 9)
    expect(mar8.night?.minutes == 420 && mar8.night?.unknown == 0, "3-8 应准确落日且无空洞")
    expect(mar9.baselineCount == 1 && mar9.average == 420, "跨春季夏令时后次日基线应为 420 分钟")

    // 夏令时秋季拨慢（2026-11-01 02:00 EDT -> 01:00 EST）：23:00–07:00 实际为 9 小时（540 分钟）
    let fallSample = [segment(newYork, 2026, 10, 31, 23, 0, 2026, 11, 1, 7, 0, .core)]
    let fallSessions = SleepAnalysis.classify(fallSample, calendar: newYork)
    expect(fallSessions.count == 1 && fallSessions[0].kind == .main && fallSessions[0].minutes == 540,
           "夏令时秋季拨慢夜实际睡眠应为 540 分钟，实际 \(fallSessions.first?.minutes ?? -1)")
    let fallDays = SleepAnalysis.days(
        fallSessions,
        ending: makeDate(newYork, 2026, 11, 2, 12, 0),
        calendar: newYork,
        goal: 480,
        demo: false
    )
    let nov1 = findDay(fallDays, in: newYork, year: 2026, month: 11, day: 1)
    let nov2 = findDay(fallDays, in: newYork, year: 2026, month: 11, day: 2)
    expect(nov1.night?.minutes == 540 && nov1.night?.unknown == 0, "11-1 应准确落日且无空洞")
    expect(nov2.baselineCount == 1 && nov2.average == 540, "跨秋季夏令时后次日基线应为 540 分钟")
}

// MARK: - 3. 重叠区间规范化

private func testOverlapNormalization() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")
    let samples = [
        // 零长度与倒置无效区间应被过滤
        segment(cal, 2026, 4, 1, 23, 0, 2026, 4, 1, 23, 0, .core),
        segment(cal, 2026, 4, 2, 1, 0, 2026, 4, 2, 0, 30, .deep),
        // 低优先级未分期覆盖整段
        segment(cal, 2026, 4, 1, 23, 0, 2026, 4, 2, 3, 0, .unspecified),
        // 同阶段重叠 + 相邻应合并
        segment(cal, 2026, 4, 2, 0, 0, 2026, 4, 2, 1, 15, .core),
        segment(cal, 2026, 4, 2, 1, 0, 2026, 4, 2, 2, 0, .core),
        // 高优先级清醒应切开核心睡眠
        segment(cal, 2026, 4, 2, 0, 30, 2026, 4, 2, 0, 50, .awake)
    ]

    let normalized = SleepAnalysis.normalize(samples)
    expect(normalized.count == 5, "规范化后应为 5 段，实际 \(normalized.count)")
    expect(normalized.map(\.stage) == [.unspecified, .core, .awake, .core, .unspecified],
           "阶段优先级切分结果不符合预期: \(normalized.map(\.stage))")
    expect(normalized.map(\.minutes) == [60, 30, 20, 70, 60],
           "各段时长应为 [60, 30, 20, 70, 60]，实际 \(normalized.map(\.minutes))")

    let sessions = SleepAnalysis.classify(samples, calendar: cal)
    expect(sessions.count == 1 && sessions[0].minutes == 220,
           "去重后净睡眠应为 220 分钟（不重复累计且扣除 20 分钟清醒），实际 \(sessions.first?.minutes ?? -1)")
}

// MARK: - 4. 多源合并与确定性裁决

private func testMultiSourceMerging() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 场景 A：手表分期 + 手机整晚未分期重叠，不得重复计入时长且应保留分期与清醒
    let watchSamples = [
        segment(cal, 2026, 4, 10, 23, 0, 2026, 4, 11, 1, 0, .core),
        segment(cal, 2026, 4, 11, 1, 0, 2026, 4, 11, 2, 30, .deep),
        segment(cal, 2026, 4, 11, 2, 30, 2026, 4, 11, 2, 45, .awake),
        segment(cal, 2026, 4, 11, 2, 45, 2026, 4, 11, 4, 45, .core),
        segment(cal, 2026, 4, 11, 4, 45, 2026, 4, 11, 6, 30, .rem),
        segment(cal, 2026, 4, 11, 6, 30, 2026, 4, 11, 7, 0, .core)
    ]
    let phoneSample = [segment(cal, 2026, 4, 10, 23, 0, 2026, 4, 11, 7, 0, .unspecified)]

    let sessions = SleepAnalysis.classify(phoneSample + watchSamples, calendar: cal)
    expect(sessions.count == 1 && sessions[0].kind == .main, "多源重叠应合并为单次主睡眠")
    let days = SleepAnalysis.days(
        sessions,
        ending: makeDate(cal, 2026, 4, 11, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false
    )
    guard let night = findDay(days, in: cal, year: 2026, month: 4, day: 11).night else {
        preconditionFailure("多源合并后缺少主睡眠")
    }
    expect(night.minutes == 465, "多源合并后主睡眠应为 465 分钟，实际 \(night.minutes)")
    expect(night.minutes(in: .unspecified) == 0, "分期记录应完全覆盖同区间未分期记录")
    expect(night.minutes(in: .core) == 270 && night.minutes(in: .deep) == 90 && night.minutes(in: .rem) == 105,
           "各睡眠阶段时长统计不匹配")
    expect(night.minutes(in: .awake) == 15 && night.wakes == 1, "清醒应保留且计 1 次夜醒")

    // 场景 B：双源同优先级阶段冲突（先按更早起点，同起点按 rawValue 字典序 core < deep < rem）
    let conflictSamples = [
        segment(cal, 2026, 4, 12, 1, 0, 2026, 4, 12, 2, 0, .rem),
        segment(cal, 2026, 4, 12, 1, 30, 2026, 4, 12, 2, 30, .deep),
        segment(cal, 2026, 4, 12, 3, 0, 2026, 4, 12, 4, 0, .rem),
        segment(cal, 2026, 4, 12, 3, 0, 2026, 4, 12, 4, 0, .deep),
        segment(cal, 2026, 4, 12, 3, 0, 2026, 4, 12, 4, 0, .core)
    ]
    let resolved = SleepAnalysis.normalize(conflictSamples)
    expect(resolved.count == 3, "冲突裁决后应为 3 段，实际 \(resolved.count)")
    expect(resolved.map(\.stage) == [.rem, .deep, .core], "同优先级冲突裁决顺序不符合当前约定")
    expect(resolved.map(\.minutes) == [60, 30, 60], "同优先级冲突不得重复累计时长")
}

// MARK: - 5. 缺段 / 记录空洞

private func testGapsAndMissingSegments() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 空洞 30 分钟（<= 45 分钟）：保留在同一会话，不补造清醒，unknown 计 30 分钟
    let shortGapSamples = [
        segment(cal, 2026, 5, 1, 23, 0, 2026, 5, 2, 2, 0, .core),
        segment(cal, 2026, 5, 2, 2, 30, 2026, 5, 2, 6, 30, .core)
    ]
    let shortGapSessions = SleepAnalysis.classify(shortGapSamples, calendar: cal)
    expect(shortGapSessions.count == 1 && shortGapSessions[0].kind == .main, "30 分钟空洞应合并为同一次主睡眠")
    expect(shortGapSessions[0].segments.count == 2, "空洞不应被补造为清醒或其他阶段")

    let realDays = SleepAnalysis.days(
        shortGapSessions,
        ending: makeDate(cal, 2026, 5, 2, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false
    )
    let may2Real = findDay(realDays, in: cal, year: 2026, month: 5, day: 2)
    guard let night = may2Real.night else { preconditionFailure("5-2 缺少主睡眠") }
    expect(night.minutes == 420, "空洞时长不得计入睡眠，应为 420 分钟")
    expect(night.wakes == 0 && night.minutes(in: .awake) == 0, "空洞不得计为清醒")
    expect(night.unknown == 30, "未覆盖空洞应为 30 分钟，实际 \(night.unknown)")
    expect(may2Real.tip == "有 30分钟 未覆盖，只统计已记录的睡眠。", "缺段提示文案不符: \(may2Real.tip)")

    // demo 模式下只要存在空洞（covered != span），也不得计算效率
    let demoDays = SleepAnalysis.days(
        shortGapSessions,
        ending: makeDate(cal, 2026, 5, 2, 12, 0),
        calendar: cal,
        goal: 480,
        demo: true
    )
    expect(findDay(demoDays, in: cal, year: 2026, month: 5, day: 2).night?.efficiency == nil,
           "存在未覆盖空洞时不应计算效率")

    // 边界：恰好 45 分钟空洞不拆分，46 分钟空洞拆分为两段（较长者为主睡眠，较短者降为歧义）
    let exact45 = SleepAnalysis.classify([
        segment(cal, 2026, 5, 3, 23, 0, 2026, 5, 4, 1, 0, .core),
        segment(cal, 2026, 5, 4, 1, 45, 2026, 5, 4, 5, 45, .core)
    ], calendar: cal)
    expect(exact45.count == 1 && exact45[0].kind == .main, "恰好 45 分钟空洞不应拆分会话")

    let gap46 = SleepAnalysis.resolve(SleepAnalysis.classify([
        segment(cal, 2026, 5, 4, 23, 0, 2026, 5, 5, 1, 0, .core),
        segment(cal, 2026, 5, 5, 1, 46, 2026, 5, 5, 5, 46, .core)
    ], calendar: cal), overrides: [:])
    expect(gap46.count == 2, "46 分钟空洞应拆分为 2 个会话")
    expect(gap46[0].kind == .ambiguous && gap46[0].minutes == 120, "同醒来日较短夜间段应降级为 .ambiguous")
    expect(gap46[1].kind == .main && gap46[1].minutes == 240, "同醒来日较长夜间段应保留为 .main")

    // 10 秒微小空洞应向上取整为 1 分钟
    let tinyGapStart = makeDate(cal, 2026, 5, 6, 23, 0)
    let tinyGapMid1 = makeDate(cal, 2026, 5, 7, 1, 0, second: 0)
    let tinyGapMid2 = makeDate(cal, 2026, 5, 7, 1, 0, second: 10)
    let tinyGapEnd = makeDate(cal, 2026, 5, 7, 5, 0)
    let tinySessions = SleepAnalysis.classify([
        SleepSegment(start: tinyGapStart, end: tinyGapMid1, stage: .core),
        SleepSegment(start: tinyGapMid2, end: tinyGapEnd, stage: .core)
    ], calendar: cal)
    let tinyDays = SleepAnalysis.days(tinySessions, ending: makeDate(cal, 2026, 5, 7, 12, 0), calendar: cal, goal: 480, demo: false)
    expect(findDay(tinyDays, in: cal, year: 2026, month: 5, day: 7).night?.unknown == 1,
           "10 秒空洞 ceil 后应为 1 分钟")
}

// MARK: - 6. 清醒裁剪、合并与纯清醒过滤

private func testAwakeHandling() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 纯清醒与极短睡眠（四舍五入为 0 分钟）均应被过滤
    let ignored = SleepAnalysis.classify([
        segment(cal, 2026, 5, 10, 23, 0, 2026, 5, 11, 0, 30, .awake),
        SleepSegment(
            start: makeDate(cal, 2026, 5, 11, 2, 0, second: 0),
            end: makeDate(cal, 2026, 5, 11, 2, 0, second: 20),
            stage: .core
        )
    ], calendar: cal)
    expect(ignored.isEmpty, "纯清醒与 0 分钟极短片段不应生成睡眠会话")

    // 首尾清醒裁剪 + 中间相邻清醒合并
    let samples = [
        segment(cal, 2026, 5, 11, 22, 45, 2026, 5, 11, 23, 0, .awake), // 首部清醒
        segment(cal, 2026, 5, 11, 23, 0, 2026, 5, 12, 1, 0, .core),    // 120m
        segment(cal, 2026, 5, 12, 1, 0, 2026, 5, 12, 1, 10, .awake),   // 相邻清醒 A
        segment(cal, 2026, 5, 12, 1, 10, 2026, 5, 12, 1, 20, .awake),  // 相邻清醒 B -> 合并为 20m
        segment(cal, 2026, 5, 12, 1, 20, 2026, 5, 12, 4, 20, .deep),   // 180m
        segment(cal, 2026, 5, 12, 4, 20, 2026, 5, 12, 4, 30, .awake),  // 第二次夜醒 10m
        segment(cal, 2026, 5, 12, 4, 30, 2026, 5, 12, 6, 30, .rem),    // 120m
        segment(cal, 2026, 5, 12, 6, 30, 2026, 5, 12, 6, 50, .awake)   // 尾部清醒
    ]
    let sessions = SleepAnalysis.classify(samples, calendar: cal)
    expect(sessions.count == 1 && sessions[0].kind == .main, "应生成 1 次主睡眠")
    let days = SleepAnalysis.days(sessions, ending: makeDate(cal, 2026, 5, 12, 12, 0), calendar: cal, goal: 480, demo: false)
    guard let night = findDay(days, in: cal, year: 2026, month: 5, day: 12).night else {
        preconditionFailure("5-12 缺少主睡眠")
    }
    expect(night.start == makeDate(cal, 2026, 5, 11, 23, 0), "首部清醒应被裁剪")
    expect(night.end == makeDate(cal, 2026, 5, 12, 6, 30), "尾部清醒应被裁剪")
    expect(night.minutes == 420, "净睡眠应为 420 分钟，实际 \(night.minutes)")
    expect(night.wakes == 2, "相邻清醒合并后应计 2 次夜醒，实际 \(night.wakes)")
    expect(night.minutes(in: .awake) == 30, "清醒总时长应为 30 分钟，实际 \(night.minutes(in: .awake))")
    expect(night.unknown == 0, "完整记录不应出现未覆盖时长")
}

// MARK: - 7. 白天长睡、小睡边界与歧义场景

private func testDaytimeLongSleepAndAmbiguous() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 1) 下午标准小睡（45m）与边界小睡（120m）
    let normalNaps = SleepAnalysis.classify([
        segment(cal, 2026, 5, 15, 13, 30, 2026, 5, 15, 14, 15, .core),
        segment(cal, 2026, 5, 16, 14, 0, 2026, 5, 16, 16, 0, .core)
    ], calendar: cal)
    expect(normalNaps.count == 2 && normalNaps[0].kind == .nap && normalNaps[1].kind == .nap,
           "12:00–19:00 内不超过 120 分钟的当日睡眠应识别为 .nap")

    // 2) 白天长睡（> 120m）、夜班/上午睡眠（08:30 开始）、过短夜睡（< 90m）、跨午夜下午段 -> 均应为 .ambiguous
    let ambiguousSamples = [
        segment(cal, 2026, 5, 17, 13, 0, 2026, 5, 17, 15, 30, .core),  // 白天长睡 150m
        segment(cal, 2026, 5, 18, 8, 30, 2026, 5, 18, 14, 30, .core),  // 上午/夜班补觉 360m
        segment(cal, 2026, 5, 19, 23, 30, 2026, 5, 20, 0, 45, .core),  // 夜间短睡 75m
        // 18:30 入睡、跨午夜醒来且净睡眠仅 70m（借由连续清醒跨日）
        segment(cal, 2026, 5, 21, 18, 30, 2026, 5, 21, 19, 15, .core),
        segment(cal, 2026, 5, 21, 19, 15, 2026, 5, 21, 23, 50, .awake),
        segment(cal, 2026, 5, 21, 23, 50, 2026, 5, 22, 0, 15, .core)
    ]
    let ambiguousSessions = SleepAnalysis.classify(ambiguousSamples, calendar: cal)
    expect(ambiguousSessions.count == 4, "应生成 4 段歧义会话，实际 \(ambiguousSessions.count)")
    expect(ambiguousSessions.allSatisfy { $0.kind == .ambiguous },
           "白天长睡/上午睡眠/夜间短睡/跨日午后睡均应判为 .ambiguous")

    let days = SleepAnalysis.days(
        normalNaps + ambiguousSessions,
        ending: makeDate(cal, 2026, 5, 22, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false
    )
    let may15 = findDay(days, in: cal, year: 2026, month: 5, day: 15)
    expect(may15.night == nil && may15.naps.count == 1 && may15.napMinutes == 45,
           "仅小睡日应单列小睡且主睡眠为空")
    expect(may15.tip == "这晚没有主睡眠记录，不计入平均值。", "仅小睡日提示不符")

    let may17 = findDay(days, in: cal, year: 2026, month: 5, day: 17)
    expect(may17.night == nil && may17.naps.isEmpty, "未确认的白天长睡不应自动进入主睡眠或小睡")
    expect(may17.tip == "有时段待确认，请查看睡眠分类。", "含歧义时段日提示不符: \(may17.tip)")
    expect(may17.baselineCount == 0 && may17.average == nil, "仅小睡日不得计入后续基线均值")
}

// MARK: - 8. 手动修正分类与恢复自动

private func testManualOverrides() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 同醒来日：白天长睡（180m，初始 .ambiguous）+ 常规小睡（30m，初始 .nap）
    let day1Sessions = SleepAnalysis.classify([
        segment(cal, 2026, 6, 1, 13, 0, 2026, 6, 1, 16, 0, .core),
        segment(cal, 2026, 6, 1, 17, 0, 2026, 6, 1, 17, 30, .core)
    ], calendar: cal)
    expect(day1Sessions.count == 2, "6-1 应有 2 个会话")
    let longDay = day1Sessions[0]
    expect(longDay.kind == .ambiguous && day1Sessions[1].kind == .nap, "初始应为 1 个歧义 + 1 个小睡")

    // 修正为 .main：进入主睡眠并影响次日基线
    let asMainDays = SleepAnalysis.days(
        day1Sessions,
        ending: makeDate(cal, 2026, 6, 2, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false,
        overrides: [longDay.id: .main]
    )
    let jun1Main = findDay(asMainDays, in: cal, year: 2026, month: 6, day: 1)
    let jun2Main = findDay(asMainDays, in: cal, year: 2026, month: 6, day: 2)
    expect(jun1Main.night?.minutes == 180 && jun1Main.napMinutes == 30, "改为主睡眠后应保留原小睡并计入夜间主睡眠")
    expect(jun1Main.sessions.first(where: { $0.id == longDay.id })?.override == .main, "应记录手动修正标记")
    expect(jun2Main.baselineCount == 1 && jun2Main.average == 180, "改为主睡眠后应计入次日基线")

    // 修正为 .nap：合并进入零星小睡，且不计入次日基线
    let asNapDays = SleepAnalysis.days(
        day1Sessions,
        ending: makeDate(cal, 2026, 6, 2, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false,
        overrides: [longDay.id: .nap]
    )
    let jun1Nap = findDay(asNapDays, in: cal, year: 2026, month: 6, day: 1)
    let jun2Nap = findDay(asNapDays, in: cal, year: 2026, month: 6, day: 2)
    expect(jun1Nap.night == nil && jun1Nap.naps.count == 2 && jun1Nap.napMinutes == 210,
           "改为小睡后应并入零星小睡合计 210 分钟")
    expect(jun2Nap.baselineCount == 0 && jun2Nap.average == nil, "改为小睡后不得计入后续基线")

    // 手动主睡眠优先于同醒来日更长的自动主睡眠，并可恢复自动归类
    let day2Sessions = SleepAnalysis.classify([
        segment(cal, 2026, 6, 2, 23, 0, 2026, 6, 3, 6, 0, .core),  // 自动主睡眠 420m
        segment(cal, 2026, 6, 3, 8, 30, 2026, 6, 3, 11, 30, .core) // 上午长睡 180m (.ambiguous)
    ], calendar: cal)
    let autoMain = day2Sessions[0]
    let morningLong = day2Sessions[1]
    expect(autoMain.kind == .main && morningLong.kind == .ambiguous, "自动归类应选夜间 420m 为主睡眠")

    let manualDays = SleepAnalysis.days(
        day2Sessions,
        ending: makeDate(cal, 2026, 6, 3, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false,
        overrides: [morningLong.id: .main]
    )
    let jun3Manual = findDay(manualDays, in: cal, year: 2026, month: 6, day: 3)
    expect(jun3Manual.night?.minutes == 180, "手动指定的主睡眠应覆盖更长的自动主睡眠")
    expect(jun3Manual.sessions.first(where: { $0.id == autoMain.id })?.kind == .ambiguous,
           "被替换的自动主睡眠应降级为 .ambiguous")

    let restoredDays = SleepAnalysis.days(
        day2Sessions,
        ending: makeDate(cal, 2026, 6, 3, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false,
        overrides: [:]
    )
    let jun3Restored = findDay(restoredDays, in: cal, year: 2026, month: 6, day: 3)
    expect(jun3Restored.night?.minutes == 420 && jun3Restored.sessions.allSatisfy { $0.override == nil },
           "清除修正后应恢复自动归类")
}

// MARK: - 9. 缺测、基线窗口（排除当晚与缺测/小睡）及目标变更

private func testMissingDaysBaselineAndGoal() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 均值辅助函数校验（空数组返回 nil，.5 向上取整）
    expect(SleepAnalysis.mean([]) == nil, "空数组均值应为 nil")
    expect(SleepAnalysis.mean([400, 401]) == 401, "400.5 应四舍五入为 401")

    // 完全无数据时展示空态，不将缺失视为 0 睡眠
    let emptyDays = SleepAnalysis.days(
        [],
        ending: makeDate(cal, 2026, 6, 20, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false
    )
    expect(emptyDays.count == 90, "空数据也应生成 90 天窗口")
    expect(emptyDays.allSatisfy {
        $0.night == nil && $0.naps.isEmpty && $0.average == nil && $0.baselineCount == 0 && $0.score == nil
            && $0.tip == "这晚没有主睡眠记录，不计入平均值。"
    }, "空态日不应有主睡眠、均值或评分")

    // 构造稀疏样本：
    // 6-10: 300m（在 6-20 的前 7 天窗口之外）
    // 6-14: 420m，6-15: 缺测，6-16: 仅小睡 40m，6-17: 480m，6-18: 缺测，6-19: 450m
    // 6-20: 430m 主睡眠 + 30m 下午小睡
    let samples = [
        segment(cal, 2026, 6, 9, 23, 0, 2026, 6, 10, 4, 0, .core),   // 300m
        segment(cal, 2026, 6, 13, 23, 0, 2026, 6, 14, 6, 0, .core),  // 420m
        segment(cal, 2026, 6, 16, 14, 0, 2026, 6, 16, 14, 40, .core),// 仅小睡 40m
        segment(cal, 2026, 6, 16, 23, 0, 2026, 6, 17, 7, 0, .core),  // 480m
        segment(cal, 2026, 6, 18, 23, 0, 2026, 6, 19, 6, 30, .core), // 450m
        segment(cal, 2026, 6, 19, 23, 0, 2026, 6, 20, 6, 10, .core), // 430m
        segment(cal, 2026, 6, 20, 14, 0, 2026, 6, 20, 14, 30, .core) // 小睡 30m
    ]
    let sessions = SleepAnalysis.classify(samples, calendar: cal)

    let daysGoal480 = SleepAnalysis.days(
        sessions,
        ending: makeDate(cal, 2026, 6, 20, 12, 0),
        calendar: cal,
        goal: 480,
        demo: false
    )

    // 6-19 前 7 天（6-12..6-18）仅 6-14(420) 与 6-17(480) 两晚有效，排除 6-10、缺测日与 6-16 小睡日
    let jun19 = findDay(daysGoal480, in: cal, year: 2026, month: 6, day: 19)
    expect(jun19.baselineCount == 2 && jun19.average == 450, "6-19 基线应为 2 晚均值 450，实际 \(jun19.baselineCount)/\(String(describing: jun19.average))")
    expect(jun19.reason == "与此前 2 晚平均时长相同", "等值对比文案不符: \(jun19.reason)")
    expect(jun19.tip == "近期记录较少，暂不提供作息建议。", "不足 3 晚基线时不应给出目标作息建议")

    // 6-20 前 7 天（6-13..6-19）共 3 晚有效：420, 480, 450 -> 均值 450，当晚 430（不含小睡 30m）
    let jun20Goal480 = findDay(daysGoal480, in: cal, year: 2026, month: 6, day: 20)
    expect(jun20Goal480.baselineCount == 3 && jun20Goal480.average == 450, "6-20 基线应为 3 晚均值 450")
    expect(jun20Goal480.night?.minutes == 430 && jun20Goal480.napMinutes == 30, "小睡不得混入主睡眠")
    expect(jun20Goal480.reason == "比此前 3 晚平均少睡了 20分钟", "6-20 对比文案不符: \(jun20Goal480.reason)")
    expect(jun20Goal480.tip == "比个人目标少 50分钟，可适当提前休息。", "低于目标 480 的提示不符: \(jun20Goal480.tip)")

    // 将目标下调为 420：实际时长与均值不变，仅目标达标提示变化
    let daysGoal420 = SleepAnalysis.days(
        sessions,
        ending: makeDate(cal, 2026, 6, 20, 12, 0),
        calendar: cal,
        goal: 420,
        demo: false
    )
    let jun20Goal420 = findDay(daysGoal420, in: cal, year: 2026, month: 6, day: 20)
    expect(jun20Goal420.night?.minutes == 430 && jun20Goal420.average == 450 && jun20Goal420.baselineCount == 3,
           "修改目标不应改变实际时长与历史基线")
    expect(jun20Goal420.tip == "已达到个人目标，可保持相近的作息。", "达标后提示不符: \(jun20Goal420.tip)")
}

// MARK: - 10. 删除记录后重算（不保留过期结果）

private func testDeletionAndRecalculation() {
    let cal = makeCalendar(timeZoneID: "Asia/Shanghai")

    // 场景 A：删除历史某晚后，该日立即清空且后续日期基线/对比/建议全部重算
    let n1 = segment(cal, 2026, 7, 1, 23, 0, 2026, 7, 2, 6, 0, .core)   // 7-2: 420m
    let n2 = segment(cal, 2026, 7, 2, 23, 0, 2026, 7, 3, 7, 0, .core)   // 7-3: 480m（待删除）
    let n3 = segment(cal, 2026, 7, 3, 23, 0, 2026, 7, 4, 6, 30, .core)  // 7-4: 450m
    let n4 = segment(cal, 2026, 7, 4, 23, 0, 2026, 7, 5, 6, 40, .core)  // 7-5: 460m
    let endDate = makeDate(cal, 2026, 7, 5, 12, 0)

    let beforeDays = SleepAnalysis.days(
        SleepAnalysis.classify([n1, n2, n3, n4], calendar: cal),
        ending: endDate,
        calendar: cal,
        goal: 480,
        demo: false
    )
    let jul5Before = findDay(beforeDays, in: cal, year: 2026, month: 7, day: 5)
    expect(jul5Before.baselineCount == 3 && jul5Before.average == 450, "删除前 7-5 基线应为 3 晚均值 450")
    expect(jul5Before.reason == "比此前 3 晚平均多睡了 10分钟", "删除前对比文案不符")
    expect(jul5Before.tip == "比个人目标少 20分钟，可适当提前休息。", "删除前建议不符")

    // 删除 n2（7-3）后重算
    let afterDays = SleepAnalysis.days(
        SleepAnalysis.classify([n1, n3, n4], calendar: cal),
        ending: endDate,
        calendar: cal,
        goal: 480,
        demo: false
    )
    let jul3After = findDay(afterDays, in: cal, year: 2026, month: 7, day: 3)
    let jul5After = findDay(afterDays, in: cal, year: 2026, month: 7, day: 5)
    expect(jul3After.night == nil && jul3After.tip == "这晚没有主睡眠记录，不计入平均值。",
           "被删除的 7-3 不应保留过期主睡眠")
    expect(jul5After.baselineCount == 2 && jul5After.average == 435,
           "删除 7-3 后 7-5 基线应重算为 2 晚均值 435，实际 \(jul5After.baselineCount)/\(String(describing: jul5After.average))")
    expect(jul5After.reason == "比此前 2 晚平均多睡了 25分钟", "删除后对比文案未同步重算")
    expect(jul5After.tip == "近期记录较少，暂不提供作息建议。", "有效基线跌破 3 晚后应撤回目标建议")

    // 场景 B：同醒来日原本有两段夜间记录，删除较长主睡眠后重算应自动将剩余段升为主睡眠
    let partA = segment(cal, 2026, 7, 9, 23, 0, 2026, 7, 10, 2, 0, .core) // 180m
    let partB = segment(cal, 2026, 7, 10, 3, 0, 2026, 7, 10, 5, 0, .core) // 120m（间隔 60m > 45m）
    let splitEnd = makeDate(cal, 2026, 7, 10, 12, 0)

    let splitBefore = SleepAnalysis.days(
        SleepAnalysis.classify([partA, partB], calendar: cal),
        ending: splitEnd,
        calendar: cal,
        goal: 480,
        demo: false
    )
    let jul10Before = findDay(splitBefore, in: cal, year: 2026, month: 7, day: 10)
    expect(jul10Before.night?.minutes == 180 && jul10Before.sessions.count == 2,
           "删除前应以较长的 180m 段为主睡眠")

    let splitAfter = SleepAnalysis.days(
        SleepAnalysis.classify([partB], calendar: cal),
        ending: splitEnd,
        calendar: cal,
        goal: 480,
        demo: false
    )
    let jul10After = findDay(splitAfter, in: cal, year: 2026, month: 7, day: 10)
    expect(jul10After.night?.minutes == 120 && jul10After.sessions.count == 1 && jul10After.sessions[0].kind == .main,
           "删除较长段并重算后，剩余 120m 夜间段应自动成为主睡眠")
}

// MARK: - 测试入口

private let tests: [(String, () -> Void)] = [
    ("P6 样例（12 月 27 日）", testP6DemoSample),
    ("时区切换与夏令时", testTimeZoneAndDST),
    ("重叠区间规范化", testOverlapNormalization),
    ("多源合并与去重", testMultiSourceMerging),
    ("缺段与空洞处理", testGapsAndMissingSegments),
    ("清醒裁剪与合并", testAwakeHandling),
    ("白天长睡与歧义分类", testDaytimeLongSleepAndAmbiguous),
    ("手动修正与恢复自动", testManualOverrides),
    ("缺测基线与目标变更", testMissingDaysBaselineAndGoal),
    ("删除记录后重算", testDeletionAndRecalculation)
]

for (name, body) in tests {
    body()
    print("[PASS] \(name)")
}
print("全部 \(tests.count) 项 SleepAnalysis 测试通过。")
