import SwiftUI

struct SleepSheetView: View {
    let sheet: SleepSheet

    var body: some View {
        Group {
            switch sheet {
            case .calendar:
                NavigationStack {
                    SleepCalendarSheet()
                }
            case .detail:
                NavigationStack {
                    SleepDetailSheet()
                }
            case .naps:
                NavigationStack {
                    SleepNapsSheet()
                }
            case .report:
                NavigationStack {
                    SleepReportSheet()
                }
            case .settings:
                SleepSettingsView()
            case .importSleep:
                SleepImportSheet()
            }
        }
        .tint(SleepTheme.accent)
        .presentationDragIndicator(.visible)
        .presentationCornerRadius(28)
        .presentationBackground(SleepTheme.background)
    }
}

// MARK: - 日期选择

private struct SleepCalendarSheet: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    private let weekdays = ["一", "二", "三", "四", "五", "六", "日"]
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)

    private var monthSections: [CalendarMonthSection] {
        let calendar = Calendar(identifier: .gregorian)
        var sections: [CalendarMonthSection] = []

        for (index, day) in store.days.enumerated() {
            let comps = calendar.dateComponents([.year, .month, .day, .weekday], from: day.date)
            let year = comps.year ?? 0
            let month = comps.month ?? 0
            let dayNum = comps.day ?? 0
            let weekday = comps.weekday ?? 1
            let key = year * 100 + month

            let item = CalendarDayItem(
                index: index,
                dayNumber: dayNum,
                weekday: weekday,
                day: day
            )

            if let lastIdx = sections.indices.last, sections[lastIdx].id == key {
                sections[lastIdx].items.append(item)
            } else {
                sections.append(
                    CalendarMonthSection(
                        id: key,
                        title: "\(year) 年 \(month) 月",
                        items: [item]
                    )
                )
            }
        }
        return sections
    }

    private var selectedMonthID: Int? {
        guard store.days.indices.contains(store.index) else { return nil }
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month], from: store.days[store.index].date)
        return (comps.year ?? 0) * 100 + (comps.month ?? 0)
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if monthSections.isEmpty {
                        ContentUnavailableView(
                            "暂无可选日期",
                            systemImage: "calendar",
                            description: Text("当前没有可浏览的睡眠记录日期。")
                        )
                        .padding(.top, 48)
                    } else {
                        Text("带短线的日期缺少夜间睡眠记录，不计入均值与趋势。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        ForEach(monthSections) { section in
                            monthCard(section)
                                .id(section.id)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .background(SleepTheme.background)
            .onAppear {
                if let targetID = selectedMonthID {
                    proxy.scrollTo(targetID, anchor: .center)
                }
            }
        }
        .navigationTitle("选择日期")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                }
                .accessibilityLabel("关闭")
            }
        }
    }

    private func monthCard(_ section: CalendarMonthSection) -> some View {
        let cells = buildGridCells(for: section.items)

        return SheetCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(section.title)
                    .font(.headline)

                LazyVGrid(columns: columns, spacing: 6) {
                    ForEach(weekdays, id: \.self) { name in
                        Text(name)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.bottom, 2)
                    }

                    ForEach(cells) { cell in
                        if let item = cell.item {
                            dayCellButton(item)
                        } else {
                            Color.clear
                                .frame(height: 42)
                        }
                    }
                }
            }
        }
    }

    private func dayCellButton(_ item: CalendarDayItem) -> some View {
        let isSelected = item.index == store.index
        let isMissing = item.day.night == nil

        return Button {
            store.select(item.index)
            dismiss()
        } label: {
            VStack(spacing: 3) {
                Text("\(item.dayNumber)")
                    .font(.subheadline.weight(isSelected ? .bold : .medium))
                    .monospacedDigit()
                    .foregroundStyle(
                        isSelected
                            ? SleepTheme.accent
                            : (isMissing ? .secondary : .primary)
                    )

                Capsule()
                    .fill(
                        isMissing
                            ? (isSelected ? SleepTheme.accent : Color.secondary.opacity(0.65))
                            : Color.clear
                    )
                    .frame(width: 12, height: 2)
            }
            .frame(maxWidth: .infinity, minHeight: 42)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(isSelected ? SleepTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.14) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(isSelected ? SleepTheme.accent : Color.clear, lineWidth: 1.5)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(accessibilityText(for: item.day))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func accessibilityText(for day: SleepDay) -> String {
        if let night = day.night {
            return "\(day.label)，夜间睡眠 \(duration(night.minutes))"
        }
        return "\(day.label)，缺少夜间睡眠记录"
    }

    private func buildGridCells(for items: [CalendarDayItem]) -> [CalendarGridCell] {
        guard let first = items.first else { return [] }
        var cells: [CalendarGridCell] = []
        // Monday = 0 ... Sunday = 6
        let leadingBlanks = (first.weekday + 5) % 7
        for offset in 0..<leadingBlanks {
            cells.append(CalendarGridCell(id: "lead-\(first.index)-\(offset)", item: nil))
        }

        var previousDayNumber: Int?
        for item in items {
            if let prev = previousDayNumber, item.dayNumber > prev + 1 {
                for gap in (prev + 1)..<item.dayNumber {
                    cells.append(CalendarGridCell(id: "gap-\(item.index)-\(gap)", item: nil))
                }
            }
            cells.append(CalendarGridCell(id: "day-\(item.index)", item: item))
            previousDayNumber = item.dayNumber
        }
        return cells
    }
}

private struct CalendarMonthSection: Identifiable {
    let id: Int
    let title: String
    var items: [CalendarDayItem]
}

private struct CalendarDayItem {
    let index: Int
    let dayNumber: Int
    let weekday: Int
    let day: SleepDay
}

private struct CalendarGridCell: Identifiable {
    let id: String
    let item: CalendarDayItem?
}

// MARK: - 夜间详情

private struct SleepDetailSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SleepDetailContent()
            .navigationTitle("睡眠详情")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("关闭")
                }
            }
    }
}

private struct SleepDetailContent: View {
    @Environment(SleepStore.self) private var store

    var body: some View {
        let day = store.day

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if let night = day.night {
                    heroSummaryCard(day: day, night: night)

                    if let score = day.score {
                        ScoreExplanationCard(
                            day: day,
                            night: night,
                            score: score,
                            goal: store.goal,
                            isDemo: store.isDemo
                        )
                    }

                    SleepStageTimelineCard(night: night)

                    stageBreakdownCard(night: night)

                    napsEntryCard(day: day)

                    baselineAndLimitationsCard(day: day)
                } else {
                    missingNightCard(day: day)

                    if day.napMinutes > 0 || !day.naps.isEmpty {
                        napsEntryCard(day: day)
                    }
                }

                detailAdvisorCard(day: day)

                ClassificationView()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(SleepTheme.background)
    }

    private func heroSummaryCard(day: SleepDay, night: SleepNight) -> some View {
        SheetCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Text(day.label)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.isDemo {
                        DemoTagPill()
                    }
                }

                DurationHeadlineView(minutes: night.minutes)

                HStack(spacing: 12) {
                    Label("入睡 \(clock(night.start))", systemImage: "bed.double.fill")
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Label("醒来 \(clock(night.end))", systemImage: "sun.horizon.fill")
                }
                .font(.subheadline.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(.primary)

                if !day.reason.isEmpty {
                    Text(day.reason)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func stageBreakdownCard(night: SleepNight) -> some View {
        let detailedStages: [SleepStage] = [.deep, .core, .rem]
        let hasDetailed = detailedStages.contains { night.minutes(in: $0) > 0 }
        let hasUnspecified = night.minutes(in: .unspecified) > 0

        let rows: [SleepStage] = {
            var list: [SleepStage] = []
            if hasDetailed {
                list.append(contentsOf: [.deep, .core, .rem])
            }
            if hasUnspecified {
                list.append(.unspecified)
            }
            list.append(.awake)
            return list.filter { night.minutes(in: $0) > 0 }
        }()

        let ribbonTotal = rows.reduce(0) { $0 + night.minutes(in: $1) }

        return SheetCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("阶段分布与统计")
                    .font(.headline)

                if ribbonTotal > 0 {
                    GeometryReader { geo in
                        let activeRows = rows.filter { night.minutes(in: $0) > 0 }
                        let totalGap = CGFloat(max(0, activeRows.count - 1)) * 3
                        let usableWidth = max(1, geo.size.width - totalGap)

                        HStack(spacing: 3) {
                            ForEach(Array(activeRows.enumerated()), id: \.offset) { _, stage in
                                let ratio = CGFloat(night.minutes(in: stage)) / CGFloat(ribbonTotal)
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(stage.color)
                                    .frame(width: max(4, usableWidth * ratio))
                            }
                        }
                    }
                    .frame(height: 14)
                    .clipShape(Capsule())
                }

                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.offset) { idx, stage in
                        let mins = night.minutes(in: stage)
                        HStack(spacing: 8) {
                            Circle()
                                .fill(stage.color)
                                .frame(width: 9, height: 9)
                            Text(stage.label)
                                .font(.subheadline)
                            Spacer()
                            Text(stageSummaryValue(stage: stage, minutes: mins, night: night))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.primary)
                        }
                        .padding(.vertical, 11)

                        if idx < rows.count - 1 || night.unknown > 0 || night.efficiency != nil {
                            Divider()
                        }
                    }

                    if night.unknown > 0 {
                        HStack {
                            Text("未记录时段")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(duration(night.unknown))
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 11)

                        if night.efficiency != nil {
                            Divider()
                        }
                    }

                    if let eff = night.efficiency {
                        HStack {
                            Text("睡眠效率")
                                .font(.subheadline)
                            Spacer()
                            Text("\(eff)%")
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                        .padding(.vertical, 11)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    if !hasDetailed && hasUnspecified {
                        Text("当前记录仅包含可确认的总睡眠区间，未细分为深度、核心与快速眼动阶段。")
                    } else if !hasDetailed && !hasUnspecified {
                        Text("当前记录仅包含可确认的总睡眠时长（\(duration(night.minutes))），缺少分阶段明细。")
                    } else {
                        Text("各睡眠阶段占比按实际睡眠总时长计算，清醒与白天小睡均不计入。")
                    }
                    if night.efficiency != nil {
                        Text(
                            store.isDemo
                                ? "睡眠效率 = 实际睡眠 ÷ 卧床时间（演示含 12 分钟入睡准备）；存在未覆盖时段时不计算。"
                                : "睡眠效率 = 实际睡眠 ÷ 统计卧床区间；存在未覆盖时段时不计算。"
                        )
                    } else if night.unknown > 0 {
                        Text("区间内存在 \(duration(night.unknown)) 未覆盖时段，系统不补造阶段，也不估算睡眠效率。")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func stageSummaryValue(stage: SleepStage, minutes: Int, night: SleepNight) -> String {
        switch stage {
        case .awake:
            return "\(duration(minutes)) · \(night.wakes) 次"
        case .deep, .core, .rem, .unspecified:
            if night.minutes > 0 {
                let pct = Int((Double(minutes) / Double(night.minutes) * 100).rounded())
                return "\(duration(minutes)) · \(pct)%"
            }
            return duration(minutes)
        }
    }

    private func napsEntryCard(day: SleepDay) -> some View {
        NavigationLink {
            SleepNapsContent()
                .navigationTitle("零星小睡")
                .navigationBarTitleDisplayMode(.inline)
        } label: {
            SheetCard {
                HStack(spacing: 12) {
                    Image(systemName: "sun.max.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.warm)
                        .frame(width: 32, height: 32)
                        .background(SleepTheme.warm.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("零星小睡")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(day.napMinutes > 0 ? "共 \(day.naps.count) 次 · 单独统计" : "当天无小睡记录")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    Text(day.napMinutes > 0 ? duration(day.napMinutes) : "无记录")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(day.napMinutes > 0 ? SleepTheme.warm : .secondary)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func baselineAndLimitationsCard(day: SleepDay) -> some View {
        SheetCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("基线依据与数据局限", systemImage: "info.circle")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)

                VStack(alignment: .leading, spacing: 6) {
                    if let avg = day.average, day.baselineCount > 0 {
                        Text("• 个人基线：参考此前 \(day.baselineCount) 晚有效记录，均值 \(duration(avg))（比较时排除当晚及缺测日）。")
                    } else {
                        Text("• 个人基线：此前有效夜间记录不足，暂不生成历史均值对比。")
                    }

                    Text("• 统计口径：按醒来日归属，重叠记录已去重；白天小睡单列，不计入夜间总时长、趋势与评分。")

                    if day.score == nil {
                        Text("• 评分状态：当前可用依据不足，暂不展示综合评分。")
                    }

                    if store.isDemo {
                        Text("• 数据来源：当前为合成演示数据，未连接 Apple 健康，不作医学诊断。")
                    } else {
                        Text("• 数据来源：基于本地 Apple 健康睡眠记录分析，不补造缺失阶段或生理指标，仅供作息参考，不作医学诊断。")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func missingNightCard(day: SleepDay) -> some View {
        SheetCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Label("无夜间记录", systemImage: "moon.zzz")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(SleepTheme.accent.opacity(0.12), in: Capsule())
                    Spacer()
                    Text(day.label)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Text("当晚暂无夜间睡眠数据")
                    .font(.title3.weight(.bold))

                Text("缺少记录不会记作 0 分钟，也不参与个人均值、趋势或评分计算。如该时段被误归类为小睡，可在下方调整归类。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func detailAdvisorCard(day: SleepDay) -> some View {
        Button {
            let question = day.night != nil
                ? "结合这晚的主睡眠时长、阶段占比、夜醒、小睡与近 7/30 天基线，深度评估这晚睡得怎么样，并给出今晚作息建议。"
                : "这晚缺少夜间主睡眠记录，结合此前 7/30 天基线与当天小睡情况，帮我分析近期节律并给今晚建议。"
            store.askAdvisor(scope: .night, question: question, fromSheet: true)
        } label: {
            SheetCard {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(SleepTheme.soft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))

                    VStack(alignment: .leading, spacing: 2) {
                        Text(store.canUseRemoteAdvisor ? "让 DeepSeek 深度分析这晚" : "前往 AI 顾问解读这晚")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(store.canUseRemoteAdvisor ? "携带阶段、夜醒与 7/30 天基线摘要，发送前完整预览" : "查看本机结构化摘要与作息建议")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 评分解释（可展开）

private struct ScoreExplanationCard: View {
    let day: SleepDay
    let night: SleepNight
    let score: SleepScore
    let goal: Int
    let isDemo: Bool

    @State private var isExpanded = false

    var body: some View {
        SheetCard {
            VStack(alignment: .leading, spacing: 12) {
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        isExpanded.toggle()
                    }
                } label: {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("睡眠评分")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(isExpanded ? "收起评分构成与依据" : "点击展开评分构成与依据")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(score.total)")
                                .font(.title2.weight(.bold))
                                .monospacedDigit()
                                .foregroundStyle(SleepTheme.accent)
                            Text("分")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }

                        Image(systemName: "chevron.down")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isExpanded ? 180 : 0))
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                if isExpanded {
                    Divider()

                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(Array(score.parts.enumerated()), id: \.offset) { idx, part in
                            let (title, earned, maxScore) = part
                            let progress = maxScore > 0 ? min(1, max(0, Double(earned) / Double(maxScore))) : 0

                            VStack(alignment: .leading, spacing: 5) {
                                HStack {
                                    Text(title)
                                        .font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text("\(earned) / \(maxScore)")
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(SleepTheme.accent)
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule()
                                            .fill(SleepTheme.accent.opacity(0.14))
                                        Capsule()
                                            .fill(SleepTheme.accent)
                                            .frame(width: max(0, geo.size.width * progress))
                                    }
                                }
                                .frame(height: 6)

                                if let explanation = partExplanation(index: idx, title: title) {
                                    Text(explanation)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            }
                        }

                        Text(
                            isDemo
                                ? "演示评分按当前目标（\(duration(goal))）、夜间清醒时长及前 \(day.baselineCount) 晚入睡基线四舍五入计算，各项最低 0 分。白天小睡不参与夜间评分，权重仅作演示参考，不作医学诊断。"
                                : "评分基于本地夜间时长、目标达成度（\(duration(goal))）、连续性与近期个人基线汇总，白天小睡不计入，仅供日常参考，不作医学诊断。"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 2)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                }
            }
        }
    }

    private func partExplanation(index: Int, title: String) -> String? {
        guard isDemo else { return nil }
        if title.contains("时长") || index == 0 {
            return "实际睡眠 \(duration(night.minutes))，按达到 \(duration(goal)) 目标的比例计分。"
        }
        if title.contains("连续") || index == 1 {
            return "夜间中途清醒 \(night.wakes) 次，共 \(duration(night.minutes(in: .awake)))，每 3 分钟扣 1 分。"
        }
        if title.contains("规律") || index == 2 {
            return "基于此前 \(day.baselineCount) 晚有效入睡时间计算偏差，每偏差 6 分钟扣 1 分。"
        }
        return nil
    }
}

// MARK: - 可拖动阶段时间轴（精确选择，无心率）

private struct SleepStageTimelineCard: View {
    let night: SleepNight

    @State private var selectedSecond: Int = 0
    @State private var isDragging = false

    private var sortedSegments: [SleepSegment] {
        night.segments.sorted { $0.start < $1.start }
    }

    private var totalSpanSeconds: Int {
        max(1, Int(ceil(night.end.timeIntervalSince(night.start))))
    }

    private var lanes: [TimelineLane] {
        let hasDetailed = night.minutes(in: .deep) > 0
            || night.minutes(in: .core) > 0
            || night.minutes(in: .rem) > 0
        let hasUnspecified = night.minutes(in: .unspecified) > 0

        if hasDetailed {
            var base: [TimelineLane] = [.awake, .rem, .core, .deep]
            if hasUnspecified {
                base.append(.unspecified)
            }
            return base
        }
        return [.awake, .unspecified]
    }

    private var clampedSecond: Int {
        min(max(0, selectedSecond), max(0, totalSpanSeconds - 1))
    }

    private var selectedDate: Date {
        night.start.addingTimeInterval(Double(clampedSecond))
    }

    private var activeSegmentIndex: Int? {
        let target = selectedDate
        if let idx = sortedSegments.firstIndex(where: { $0.start <= target && target < $0.end }) {
            return idx
        }
        if clampedSecond >= totalSpanSeconds - 1,
           let lastIdx = sortedSegments.indices.last,
           target >= sortedSegments[lastIdx].start && target <= sortedSegments[lastIdx].end {
            return lastIdx
        }
        return nil
    }

    private var activeSegment: SleepSegment? {
        guard let idx = activeSegmentIndex else { return nil }
        return sortedSegments[idx]
    }

    private var midDate: Date {
        night.start.addingTimeInterval(night.end.timeIntervalSince(night.start) / 2.0)
    }

    var body: some View {
        SheetCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("睡眠阶段时间轴")
                        .font(.headline)
                    Spacer()
                    Text("\(clock(night.start)) – \(clock(night.end))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if sortedSegments.isEmpty {
                    Text("该晚仅记录了睡眠起止与总时长，暂无逐段睡眠阶段时间线。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                } else {
                    readoutBanner

                    timelinePlot
                        .padding(.top, 2)

                    Text("左右拖动时间轴可逐分钟查看各时段阶段，或轻点左右箭头逐段切换。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            selectedSecond = 0
        }
        .onChange(of: night.start) {
            selectedSecond = 0
        }
        .onChange(of: night.end) {
            selectedSecond = min(selectedSecond, max(0, totalSpanSeconds - 1))
        }
        .onChange(of: night.segments.count) {
            selectedSecond = min(selectedSecond, max(0, totalSpanSeconds - 1))
        }
        .sensoryFeedback(.selection, trigger: activeSegmentIndex)
    }

    private var readoutBanner: some View {
        HStack(spacing: 10) {
            if let seg = activeSegment {
                Circle()
                    .fill(seg.stage.color)
                    .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(clock(selectedDate))
                            .font(.subheadline.weight(.bold))
                            .monospacedDigit()
                        Text(seg.stage.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(seg.stage.color)
                    }
                    Text("本段 \(clock(seg.start)) – \(clock(seg.end)) · \(duration(seg.minutes))")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            } else {
                Circle()
                    .fill(Color.secondary.opacity(0.45))
                    .frame(width: 10, height: 10)

                VStack(alignment: .leading, spacing: 2) {
                    Text("\(clock(selectedDate)) · 暂无阶段记录")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                    Text("该时刻位于记录空洞内")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: 4)

            HStack(spacing: 4) {
                Button {
                    stepSegment(by: -1)
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.caption.weight(.bold))
                        .frame(width: 30, height: 30)
                        .background(SleepTheme.card, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canStep(by: -1))
                .opacity(canStep(by: -1) ? 1 : 0.35)
                .accessibilityLabel("上一阶段")

                Button {
                    stepSegment(by: 1)
                } label: {
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .frame(width: 30, height: 30)
                        .background(SleepTheme.card, in: Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canStep(by: 1))
                .opacity(canStep(by: 1) ? 1 : 0.35)
                .accessibilityLabel("下一阶段")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(SleepTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var timelinePlot: some View {
        let laneHeight: CGFloat = 34
        let plotHeight = CGFloat(lanes.count) * laneHeight
        let totalSeconds = max(60, night.end.timeIntervalSince(night.start))

        return HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(lanes) { lane in
                    Text(lane.shortLabel)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .frame(height: laneHeight, alignment: .center)
                }
            }
            .frame(width: 50, alignment: .leading)

            VStack(spacing: 6) {
                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    let pointerFraction = Double(clampedSecond) / Double(max(1, totalSpanSeconds - 1))
                    let pointerX = min(width, max(0, width * pointerFraction))

                    ZStack(alignment: .topLeading) {
                        // Horizontal lane guides
                        ForEach(Array(lanes.enumerated()), id: \.element.id) { rowIdx, _ in
                            let centerY = (CGFloat(rowIdx) + 0.5) * laneHeight
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: centerY))
                                path.addLine(to: CGPoint(x: width, y: centerY))
                            }
                            .stroke(
                                Color.primary.opacity(0.08),
                                style: StrokeStyle(lineWidth: 0.75, dash: [3, 3])
                            )
                        }

                        // Vertical connectors between contiguous segments
                        ForEach(Array(sortedSegments.enumerated()), id: \.element.id) { idx, seg in
                            if idx > 0 {
                                let prev = sortedSegments[idx - 1]
                                let gapSeconds = seg.start.timeIntervalSince(prev.end)
                                if abs(gapSeconds) <= 90,
                                   let prevRow = laneIndex(for: prev.stage),
                                   let currRow = laneIndex(for: seg.stage),
                                   prevRow != currRow {
                                    let x = width * CGFloat(seg.start.timeIntervalSince(night.start) / totalSeconds)
                                    let y1 = (CGFloat(prevRow) + 0.5) * laneHeight
                                    let y2 = (CGFloat(currRow) + 0.5) * laneHeight
                                    Path { path in
                                        path.move(to: CGPoint(x: x, y: min(y1, y2)))
                                        path.addLine(to: CGPoint(x: x, y: max(y1, y2)))
                                    }
                                    .stroke(SleepTheme.accent.opacity(0.28), lineWidth: 1.5)
                                }
                            }
                        }

                        // Stage blocks
                        ForEach(Array(sortedSegments.enumerated()), id: \.element.id) { idx, seg in
                            if let rowIdx = laneIndex(for: seg.stage) {
                                let startFrac = max(0, seg.start.timeIntervalSince(night.start) / totalSeconds)
                                let endFrac = min(1, seg.end.timeIntervalSince(night.start) / totalSeconds)
                                let x = width * CGFloat(startFrac)
                                let segWidth = max(2.5, width * CGFloat(max(0, endFrac - startFrac)))
                                let clampedCenterX = min(width - segWidth / 2, max(segWidth / 2, x + segWidth / 2))
                                let y = (CGFloat(rowIdx) + 0.5) * laneHeight
                                let isCurrent = activeSegmentIndex == idx

                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(seg.stage.color)
                                    .opacity(isDragging && !isCurrent ? 0.52 : 1.0)
                                    .frame(width: segWidth, height: isCurrent ? 18 : 15)
                                    .position(x: clampedCenterX, y: y)
                            }
                        }

                        // Scrubber pointer
                        Path { path in
                            path.move(to: CGPoint(x: pointerX, y: 2))
                            path.addLine(to: CGPoint(x: pointerX, y: plotHeight - 2))
                        }
                        .stroke(Color.primary.opacity(0.72), lineWidth: 1.5)

                        Circle()
                            .fill(activeSegment?.stage.color ?? SleepTheme.accent)
                            .frame(width: 9, height: 9)
                            .overlay(Circle().strokeBorder(SleepTheme.card, lineWidth: 1.5))
                            .position(x: pointerX, y: 4)
                    }
                    .contentShape(Rectangle())
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 5)
                            .onChanged { value in
                                guard abs(value.translation.width) > abs(value.translation.height) else { return }
                                isDragging = true
                                let fraction = min(1, max(0, value.location.x / width))
                                let target = Int((fraction * Double(max(1, totalSpanSeconds - 1))).rounded())
                                if target != selectedSecond {
                                    selectedSecond = target
                                }
                            }
                            .onEnded { _ in
                                isDragging = false
                            }
                    )
                }
                .frame(height: plotHeight)
                .accessibilityElement()
                .accessibilityLabel("睡眠阶段时间轴")
                .accessibilityValue(accessibilityReadout)
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment:
                        stepSegment(by: 1)
                    case .decrement:
                        stepSegment(by: -1)
                    @unknown default:
                        break
                    }
                }

                HStack {
                    Text(clock(night.start))
                    Spacer()
                    Text(clock(midDate))
                    Spacer()
                    Text(clock(night.end))
                }
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
    }

    private var accessibilityReadout: String {
        if let seg = activeSegment {
            return "\(clock(selectedDate))，\(seg.stage.label)，本段时长 \(duration(seg.minutes))"
        }
        return "\(clock(selectedDate))，暂无阶段记录"
    }

    private func laneIndex(for stage: SleepStage) -> Int? {
        let target: TimelineLane
        switch stage {
        case .awake: target = .awake
        case .rem: target = .rem
        case .core: target = .core
        case .deep: target = .deep
        case .unspecified: target = .unspecified
        }
        return lanes.firstIndex(of: target)
    }

    private func canStep(by delta: Int) -> Bool {
        guard !sortedSegments.isEmpty else { return false }
        if let idx = activeSegmentIndex {
            return sortedSegments.indices.contains(idx + delta)
        }
        return true
    }

    private func stepSegment(by delta: Int) {
        guard !sortedSegments.isEmpty else { return }
        let targetIdx: Int
        if let idx = activeSegmentIndex {
            targetIdx = min(max(0, idx + delta), sortedSegments.count - 1)
        } else {
            targetIdx = delta > 0 ? 0 : sortedSegments.count - 1
        }
        let seg = sortedSegments[targetIdx]
        let midpoint = seg.start.addingTimeInterval(seg.end.timeIntervalSince(seg.start) / 2.0)
        let offset = Int(midpoint.timeIntervalSince(night.start))
        selectedSecond = min(max(0, offset), max(0, totalSpanSeconds - 1))
    }
}

private enum TimelineLane: Int, Identifiable, Equatable, Sendable {
    case awake
    case rem
    case core
    case deep
    case unspecified

    var id: Int { rawValue }

    var shortLabel: String {
        switch self {
        case .awake: return "清醒"
        case .rem: return "快速眼动"
        case .core: return "核心睡眠"
        case .deep: return "深度睡眠"
        case .unspecified: return "睡眠"
        }
    }
}

// MARK: - 零星小睡

private struct SleepNapsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        SleepNapsContent()
            .navigationTitle("零星小睡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel("关闭")
                }
            }
    }
}

private struct SleepNapsContent: View {
    @Environment(SleepStore.self) private var store

    var body: some View {
        let day = store.day

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if day.naps.isEmpty {
                    SheetCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 8) {
                                Image(systemName: "sun.max.fill")
                                    .foregroundStyle(SleepTheme.warm)
                                Text("\(day.label) · 白天")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            Text("当天没有小睡记录")
                                .font(.title3.weight(.bold))
                            Text("下午或白天的零星小睡会按醒来日单独列出，不计入夜间睡眠时长、趋势均值或夜间评分。")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                } else {
                    SheetCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label("\(day.label) · 白天", systemImage: "sun.max.fill")
                                    .font(.subheadline.weight(.medium))
                                    .foregroundStyle(SleepTheme.warm)
                                Spacer()
                                Text("共 \(day.naps.count) 次")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(SleepTheme.warm)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(SleepTheme.warm.opacity(0.14), in: Capsule())
                            }

                            DurationHeadlineView(minutes: day.napMinutes)
                        }
                    }

                    SheetCard {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("逐次小睡记录")
                                .font(.headline)
                                .padding(.bottom, 6)

                            ForEach(Array(day.naps.enumerated()), id: \.element.id) { idx, nap in
                                HStack(spacing: 10) {
                                    Image(systemName: "sun.max.fill")
                                        .font(.footnote)
                                        .foregroundStyle(SleepTheme.warm)
                                        .frame(width: 26, height: 26)
                                        .background(SleepTheme.warm.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                                    VStack(alignment: .leading, spacing: 1) {
                                        Text("\(clock(nap.start)) – \(clock(nap.end))")
                                            .font(.subheadline.weight(.medium))
                                            .monospacedDigit()
                                        Text("第 \(idx + 1) 次小睡")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Text(duration(nap.minutes))
                                        .font(.subheadline.weight(.semibold))
                                        .monospacedDigit()
                                }
                                .padding(.vertical, 10)

                                if idx < day.naps.count - 1 {
                                    Divider()
                                }
                            }
                        }
                    }

                    Text("下午每次小睡单独列出，不计入夜间睡眠时长、趋势均值和夜间评分。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }

                ClassificationView()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(SleepTheme.background)
    }
}

// MARK: - 睡眠报告

private struct SleepReportSheet: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    private var priorSevenDays: [SleepDay] {
        guard store.index > 0, !store.days.isEmpty else { return [] }
        let upper = min(store.index, store.days.count)
        let lower = max(0, upper - 7)
        return Array(store.days[lower..<upper])
    }

    private var priorThirtyDays: [SleepDay] {
        guard store.index > 0, !store.days.isEmpty else { return [] }
        let upper = min(store.index, store.days.count)
        let lower = max(0, upper - 30)
        return Array(store.days[lower..<upper])
    }

    private var recentSevenUpToCurrent: [SleepDay] {
        guard !store.days.isEmpty, store.days.indices.contains(store.index) else { return [] }
        let lower = max(0, store.index - 6)
        return Array(store.days[lower...store.index])
    }

    var body: some View {
        let day = store.day

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Text("\(day.label) · \(store.isDemo ? "本地模拟解读" : "本地统计摘要")")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if store.isDemo {
                        DemoTagPill()
                    }
                }
                .padding(.horizontal, 4)

                if let night = day.night {
                    overviewCard(day: day, night: night)

                    if let score = day.score {
                        ScoreExplanationCard(
                            day: day,
                            night: night,
                            score: score,
                            goal: store.goal,
                            isDemo: store.isDemo
                        )
                    }

                    comparisonCard(day: day, night: night)

                    if !day.tip.isEmpty {
                        suggestionCard(day: day)
                    }

                    NavigationLink {
                        SleepDetailContent()
                            .navigationTitle("睡眠详情")
                            .navigationBarTitleDisplayMode(.inline)
                    } label: {
                        SheetCard {
                            HStack {
                                Label("查看完整时间轴与归类详情", systemImage: "chart.bar.xaxis")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(SleepTheme.accent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    missingReportCard(day: day)
                    if !store.sessions.isEmpty { ClassificationView() }
                }

                Button {
                    let question = day.night != nil
                        ? "基于这份睡眠报告对应的当晚阶段、夜醒、小睡及 7/30 天基线，给出深入复盘与今晚可执行作息建议。"
                        : "当晚缺少夜间记录，请结合近 7/30 天基线与当天小睡情况帮我分析近期睡眠状态。"
                    store.askAdvisor(scope: .night, question: question, fromSheet: true)
                    dismiss()
                } label: {
                    Label(
                        store.canUseRemoteAdvisor ? "让 DeepSeek 深度解读这份报告" : "问问 AI 顾问",
                        systemImage: "sparkles"
                    )
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(SleepTheme.accent)
                .controlSize(.large)
                .padding(.top, 4)

                Text("报告仅基于本地记录与统计规则生成，不替代专业医疗意见。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
        }
        .background(SleepTheme.background)
        .navigationTitle("睡眠报告")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                }
                .accessibilityLabel("关闭")
            }
        }
    }

    private func overviewCard(day: SleepDay, night: SleepNight) -> some View {
        let awakeMins = night.minutes(in: .awake)
        let awakeText = night.wakes > 0 ? "记录到清醒 \(night.wakes) 次，共 \(duration(awakeMins))。" : "暂无清醒片段记录。"
        let headline = reportHeadline(night: night, goal: store.goal)

        return SheetCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(headline)
                    .font(.title3.weight(.bold))

                Text(
                    "当晚实际睡眠 \(duration(night.minutes))（\(clock(night.start)) – \(clock(night.end))），\(day.reason.isEmpty ? "已纳入个人睡眠记录" : day.reason)。\(awakeText)"
                )
                .font(.subheadline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

                if let eff = night.efficiency {
                    Text("当晚睡眠效率 \(eff)%。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if night.unknown > 0 {
                    Text("区间内存在 \(duration(night.unknown)) 未记录时段，因此未计算睡眠效率。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                if day.napMinutes > 0 {
                    Text("白天另记录 \(day.naps.count) 次零星小睡，共 \(duration(day.napMinutes))（不计入夜间统计）。")
                        .font(.footnote)
                        .foregroundStyle(SleepTheme.warm)
                }
            }
        }
    }

    private func comparisonCard(day: SleepDay, night: SleepNight) -> some View {
        let priorBedtimes = priorSevenDays.compactMap { sleepOnsetOffset($0) }
        let avgBedtime = meanInt(priorBedtimes)
        let prior30Nights = priorThirtyDays.compactMap(\.night)
        let avg30Sleep = meanInt(prior30Nights.map(\.minutes))

        return SheetCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("和往常相比")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 8) {
                    if let avg = day.average, day.baselineCount > 0 {
                        let diff = night.minutes - avg
                        let diffText = diff == 0
                            ? "与此前 \(day.baselineCount) 晚有效均值（\(duration(avg))）持平。"
                            : "较此前 \(day.baselineCount) 晚有效均值（\(duration(avg))）\(diff > 0 ? "多" : "少")睡了 \(duration(abs(diff)))。"
                        Text(diffText)
                    } else {
                        Text("此前有效夜间记录不足，暂无法建立短期时长基线。")
                    }

                    if let avgBed = avgBedtime {
                        let currentBed = sleepOnsetOffset(day)
                        let deltaText: String = {
                            guard let currentBed else { return "" }
                            let diff = currentBed - avgBed
                            if abs(diff) <= 5 { return "，与近期入睡习惯基本一致" }
                            return diff > 0 ? "，较往常偏晚 \(duration(diff))" : "，较往常偏早 \(duration(abs(diff)))"
                        }()
                        Text("这晚 \(clock(night.start)) 入睡，此前 \(priorBedtimes.count) 晚平均入睡时间为 \(clockFromOffset(avgBed))\(deltaText)。")
                    }

                    if let avg30 = avg30Sleep, !prior30Nights.isEmpty {
                        Text("此前 30 天有 \(prior30Nights.count) 晚有效记录，平均每晚睡 \(duration(avg30))。")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func suggestionCard(day: SleepDay) -> some View {
        SheetCard {
            VStack(alignment: .leading, spacing: 8) {
                Label("今晚建议", systemImage: "sparkles")
                    .font(.headline)
                    .foregroundStyle(SleepTheme.accent)

                Text(day.tip)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text(
                    store.isDemo
                        ? "按当前目标（\(duration(store.goal))）、当晚清醒时间与示例 12 分钟入睡准备估算。"
                        : "结合当前目标（\(duration(store.goal))）与当晚本地记录生成，仅供作息参考。"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func missingReportCard(day: SleepDay) -> some View {
        let validRecent = recentSevenUpToCurrent.compactMap(\.night)
        let recentAvg = meanInt(validRecent.map(\.minutes))

        return SheetCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("当晚暂无夜间记录")
                    .font(.title3.weight(.bold))

                if let avg = recentAvg, !validRecent.isEmpty {
                    Text("最近 7 天共有 \(validRecent.count) 晚有效夜间记录，平均睡眠 \(duration(avg))。缺测晚不计入平均。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text("最近 7 天暂无可用的夜间睡眠记录。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                if day.napMinutes > 0 {
                    Text("当天另有 \(day.naps.count) 次零星小睡，合计 \(duration(day.napMinutes))（单独统计）。")
                        .font(.footnote)
                        .foregroundStyle(SleepTheme.warm)
                }
            }
        }
    }

    private func reportHeadline(night: SleepNight, goal: Int) -> String {
        if night.minutes < goal - 60 { return "睡得有点短" }
        if night.minutes(in: .awake) > 40 { return "夜间清醒偏久" }
        if night.minutes >= goal { return "达到睡眠目标" }
        return "接近睡眠目标"
    }
}

// MARK: - 局部共享视图与计算辅助

private struct SheetCard<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        content()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(SleepTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
            )
    }
}

private struct DurationHeadlineView: View {
    let minutes: Int

    var body: some View {
        let hours = minutes / 60
        let mins = minutes % 60

        HStack(alignment: .firstTextBaseline, spacing: 3) {
            if hours > 0 {
                Text("\(hours)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text("小时")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            if mins > 0 || hours == 0 {
                Text("\(mins)")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(hours > 0 ? "分" : "分钟")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(duration(minutes))
    }
}

private struct DemoTagPill: View {
    var body: some View {
        Text("模拟数据")
            .font(.caption2.weight(.semibold))
            .foregroundStyle(SleepTheme.accent)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(SleepTheme.accent.opacity(0.12), in: Capsule())
    }
}

private func clockFromOffset(_ minutes: Int) -> String {
    let normalized = ((minutes % 1440) + 1440) % 1440
    let hour = normalized / 60
    let minute = normalized % 60
    return String(format: "%02d:%02d", hour, minute)
}

private func meanInt(_ values: [Int]) -> Int? {
    guard !values.isEmpty else { return nil }
    let sum = values.reduce(0, +)
    return Int((Double(sum) / Double(values.count)).rounded())
}
