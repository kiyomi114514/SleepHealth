import SwiftUI

struct TrendView: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    @State private var range: TrendRange = .week
    @State private var selectedMetric: TrendMetric = .sleep
    @State private var inspectedIndex: Int?

    private var availableMetrics: [TrendMetric] {
        var metrics: [TrendMetric] = [.sleep, .bedtime]
        let hasStages = store.days.contains { day in
            guard let night = day.night else { return false }
            return night.minutes(in: .deep) > 0
                || night.minutes(in: .core) > 0
                || night.minutes(in: .rem) > 0
        }
        if hasStages {
            metrics.append(.deep)
            metrics.append(.rem)
        }
        if store.days.contains(where: { $0.score != nil }) {
            metrics.append(.score)
        }
        return metrics
    }

    private var activeMetric: TrendMetric {
        availableMetrics.contains(selectedMetric) ? selectedMetric : .sleep
    }

    private var windowEntries: [TrendEntry] {
        let total = store.days.count
        guard total > 0 else { return [] }
        let start = max(0, total - range.rawValue)
        return (start..<total).map { idx in
            TrendEntry(index: idx, day: store.days[idx])
        }
    }

    private var validMetricValues: [Int] {
        windowEntries.compactMap { metricValue(for: $0.day, metric: activeMetric) }
    }

    private var effectiveInspectedEntry: TrendEntry? {
        if let idx = inspectedIndex, let match = windowEntries.first(where: { $0.index == idx }) {
            return match
        }
        return windowEntries.last
    }

    var body: some View {
        @Bindable var store = store

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    rangePicker

                    metricSelector

                    chartCard

                    comparisonSection

                    advisorTrendCard

                    footnoteSection
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .background(SleepTheme.background)
            .navigationTitle("趋势")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if store.isDemo {
                        Text("模拟数据")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(SleepTheme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(SleepTheme.accent.opacity(0.12), in: Capsule())
                    }

                    Button {
                        store.sheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body.weight(.medium))
                    }
                    .accessibilityLabel("设置")
                }
            }
        }
        .tint(SleepTheme.accent)
        .onChange(of: availableMetrics) { _, newMetrics in
            if !newMetrics.contains(selectedMetric) {
                selectedMetric = newMetrics.first ?? .sleep
            }
        }
        .onChange(of: range) {
            if let idx = inspectedIndex, !windowEntries.contains(where: { $0.index == idx }) {
                inspectedIndex = windowEntries.last?.index
            }
        }
    }

    // MARK: - 范围与指标切换

    private var rangePicker: some View {
        Picker("时间范围", selection: $range) {
            ForEach(TrendRange.allCases) { item in
                Text(item.label).tag(item)
            }
        }
        .pickerStyle(.segmented)
    }

    private var metricSelector: some View {
        HStack(spacing: 8) {
            ForEach(availableMetrics) { metric in
                let isSelected = activeMetric == metric
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        selectedMetric = metric
                    }
                } label: {
                    Text(metric.label)
                        .font(.subheadline.weight(isSelected ? .semibold : .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .foregroundStyle(isSelected ? SleepTheme.accent : .secondary)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(
                            Capsule()
                                .fill(
                                    isSelected
                                        ? SleepTheme.accent.opacity(colorScheme == .dark ? 0.24 : 0.14)
                                        : SleepTheme.card
                                )
                        )
                        .overlay(
                            Capsule()
                                .strokeBorder(
                                    isSelected ? SleepTheme.accent : Color.primary.opacity(0.08),
                                    lineWidth: isSelected ? 1.25 : 0.5
                                )
                        )
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
    }

    // MARK: - 趋势图卡片

    private var chartCard: some View {
        let values = validMetricValues
        let avg = trendMean(values)

        return TrendCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text("\(activeMetric.label)走势")
                        .font(.headline)
                    Spacer()
                    Text(range == .week ? "轻点柱体进详情" : "点选或滑动查单日")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if values.isEmpty {
                    emptyChartView
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(avg.map { formatValue($0, for: activeMetric) } ?? "暂无记录")
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .monospacedDigit()

                        Text("平均 · \(values.count) / \(windowEntries.count) 晚有效")
                            .font(.footnote)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    if let focused = effectiveInspectedEntry {
                        inspectedDayBar(entry: focused)
                    }

                    TrendBarChart(
                        entries: windowEntries,
                        metric: activeMetric,
                        range: range,
                        goalMinutes: store.goal,
                        inspectedIndex: effectiveInspectedEntry?.index,
                        valueProvider: { metricValue(for: $0, metric: activeMetric) },
                        formatter: { formatValue($0, for: activeMetric) },
                        onInspect: { idx in
                            inspectedIndex = idx
                        },
                        onOpenDetail: { idx in
                            inspectedIndex = idx
                            openDetail(at: idx)
                        }
                    )

                    Text(chartFootnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func inspectedDayBar(entry: TrendEntry) -> some View {
        let value = metricValue(for: entry.day, metric: activeMetric)
        let position = windowEntries.firstIndex(where: { $0.index == entry.index }) ?? 0

        return HStack(spacing: 8) {
            Button {
                if position > 0 {
                    inspectedIndex = windowEntries[position - 1].index
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
                    .background(SleepTheme.card, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(position <= 0)
            .opacity(position > 0 ? 1 : 0.35)
            .accessibilityLabel("前一天")

            Button {
                openDetail(at: entry.index)
            } label: {
                HStack(spacing: 6) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(entry.day.label)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Text(value.map { formatValue($0, for: activeMetric) } ?? missingLabel(for: entry.day))
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(value == nil ? .secondary : .primary)
                    }

                    Spacer(minLength: 4)

                    HStack(spacing: 2) {
                        Text("详情")
                            .font(.caption.weight(.semibold))
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.bold))
                    }
                    .foregroundStyle(SleepTheme.accent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                if position < windowEntries.count - 1 {
                    inspectedIndex = windowEntries[position + 1].index
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .frame(width: 28, height: 28)
                    .background(SleepTheme.card, in: Circle())
            }
            .buttonStyle(.plain)
            .disabled(position >= windowEntries.count - 1)
            .opacity(position < windowEntries.count - 1 ? 1 : 0.35)
            .accessibilityLabel("后一天")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(SleepTheme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private var emptyChartView: some View {
        VStack(spacing: 8) {
            Image(systemName: "moon.zzz")
                .font(.title2)
                .foregroundStyle(.secondary)
            Text("近 \(range.rawValue) 天暂无可用\(activeMetric.label)数据")
                .font(.subheadline.weight(.semibold))
            Text("缺测日不计为 0，也不参与均值统计。")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(SleepTheme.accent.opacity(0.06), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private var chartFootnote: String {
        switch activeMetric {
        case .sleep:
            return "按醒来日统计截至最后一天，虚线为睡眠目标（\(duration(store.goal))），缺测日以底线短杠标识、不计作 0。零星小睡另计。"
        case .bedtime:
            return "作息取每晚夜间入睡时刻，已处理跨午夜时段；缺测日不计入均值。"
        case .deep, .rem:
            return "仅统计包含细分睡眠阶段的夜间记录，缺少阶段分布的日期不计作 0。"
        case .score:
            return store.isDemo
                ? "基于演示评分规则（目标时长、连续性与入睡规律）统计，不含白天小睡，不作医学诊断。"
                : "仅统计满足评分依据的夜间记录，不含白天小睡，仅供日常作息参考。"
        }
    }

    // MARK: - 对比与基线摘要

    private var comparisonSection: some View {
        let validDays = windowEntries.map(\.day).filter { $0.night != nil }
        let calendar = Calendar(identifier: .gregorian)
        let workdays = validDays.filter {
            let wd = calendar.component(.weekday, from: $0.date)
            return wd >= 2 && wd <= 6
        }
        let weekends = validDays.filter {
            let wd = calendar.component(.weekday, from: $0.date)
            return wd == 1 || wd == 7
        }
        let bedtimeOffsets = validDays.compactMap { sleepOnsetOffset($0) }
        let avgBedtime = trendMean(bedtimeOffsets)
        let avgDeviation: Int? = {
            guard let avgBedtime, !bedtimeOffsets.isEmpty else { return nil }
            let deviations = bedtimeOffsets.map { abs($0 - avgBedtime) }
            return trendMean(deviations)
        }()

        return VStack(alignment: .leading, spacing: 10) {
            Text("对比与基线")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            if validDays.isEmpty {
                TrendCard {
                    Text("近 \(range.rawValue) 天暂无足够的夜间记录用于工作日与作息对比。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                summaryStatCard(
                    title: "工作日",
                    value: trendMean(workdays.compactMap { $0.night?.minutes }).map(duration) ?? "暂无记录",
                    note: workdays.isEmpty ? "所选时段无工作日有效记录" : "\(workdays.count) 晚有效平均，按醒来日统计"
                )

                summaryStatCard(
                    title: "周末",
                    value: trendMean(weekends.compactMap { $0.night?.minutes }).map(duration) ?? "暂无记录",
                    note: weekends.isEmpty ? "所选时段无周末有效记录" : "\(weekends.count) 晚有效平均，不含小睡"
                )

                summaryStatCard(
                    title: "平均入睡",
                    value: avgBedtime.map(trendClockFromOffset) ?? "暂无记录",
                    note: avgDeviation.map { "入睡时间平均偏差 \(duration($0)) · \(bedtimeOffsets.count) 晚有效" } ?? "暂无可比较的入睡记录"
                )
            }
        }
    }

    private func summaryStatCard(title: String, value: String, note: String) -> some View {
        TrendCard {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.title3.weight(.bold))
                    .monospacedDigit()
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var advisorTrendCard: some View {
        let targetScope: AdvisorScope = range == .week ? .week : .month
        let title = store.canUseRemoteAdvisor
            ? "让 DeepSeek 复盘\(targetScope.label)趋势"
            : "用 AI 顾问解读\(targetScope.label)趋势"
        let subtitle = targetScope == .week
            ? "附带有效晚数、缺测日、阶段均值与作息波动，发送前完整预览"
            : "附带 30 天均值变化、工作日/周末时差与近 7 晚明细，发送前完整预览"
        let prompt = targetScope == .week
            ? "全面复盘近 7 天的睡眠时长、作息波动、阶段结构与缺测情况，指出最主要短板并给出下周可执行调整建议。"
            : "分析近 30 天的睡眠趋势变化、工作日与周末作息时差、目标达成率与作息稳定性，总结最值得先改善的 2 个习惯。"

        return Button {
            if !store.days.isEmpty {
                store.select(store.days.count - 1)
            }
            store.askAdvisor(scope: targetScope, question: prompt)
        } label: {
            TrendCard {
                HStack(spacing: 12) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                        .frame(width: 36, height: 36)
                        .background(SleepTheme.soft, in: RoundedRectangle(cornerRadius: 11, style: .continuous))

                    VStack(alignment: .leading, spacing: 3) {
                        Text(title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(subtitle)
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

    private var footnoteSection: some View {
        let hasScore = store.days.contains { $0.score != nil }
        let hasEfficiency = store.days.contains { $0.night?.efficiency != nil }

        return VStack(alignment: .leading, spacing: 4) {
            Text("统计周期截至最近一天，仅包含夜间主睡眠，下午零星小睡单列不计入趋势。")
            if store.isDemo && (hasScore || hasEfficiency) {
                Text("当前使用合成演示数据，其中评分与效率仅用于展示规则，真实版将在依据充足时按本地记录计算。")
            } else if !store.isDemo {
                Text("分析结果仅基于本机 Apple 健康记录，缺失日期不视为零睡眠，不作医学诊断。")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - 导航与数值映射

    private func openDetail(at index: Int) {
        guard store.days.indices.contains(index) else { return }
        store.select(index)
        store.sheet = .detail
    }

    private func metricValue(for day: SleepDay, metric: TrendMetric) -> Int? {
        guard let night = day.night else { return nil }
        switch metric {
        case .sleep:
            return night.minutes
        case .bedtime:
            return sleepOnsetOffset(day)
        case .deep:
            guard night.hasFullStages else { return nil }
            return night.minutes(in: .deep)
        case .rem:
            guard night.hasFullStages else { return nil }
            return night.minutes(in: .rem)
        case .score:
            return day.score?.total
        }
    }

    private func missingLabel(for day: SleepDay) -> String {
        if day.night == nil { return "无夜间记录" }
        switch activeMetric {
        case .deep, .rem:
            return "无阶段记录"
        case .score:
            return "依据不足未评分"
        case .sleep, .bedtime:
            return "无夜间记录"
        }
    }

    private func formatValue(_ value: Int, for metric: TrendMetric) -> String {
        switch metric {
        case .bedtime:
            return trendClockFromOffset(value)
        case .score:
            return "\(value) 分"
        case .sleep, .deep, .rem:
            return duration(value)
        }
    }
}

// MARK: - 趋势柱状图组件

private struct TrendBarChart: View {
    let entries: [TrendEntry]
    let metric: TrendMetric
    let range: TrendRange
    let goalMinutes: Int
    let inspectedIndex: Int?
    let valueProvider: (SleepDay) -> Int?
    let formatter: (Int) -> String
    let onInspect: (Int) -> Void
    let onOpenDetail: (Int) -> Void

    private var validValues: [Int] {
        entries.compactMap { valueProvider($0.day) }
    }

    private var yBounds: (low: Int, high: Int) {
        let vals = validValues
        switch metric {
        case .bedtime:
            let minVal = vals.min() ?? -60
            let maxVal = vals.max() ?? 120
            let lo = min(-90, Int(floor(Double(minVal) / 30.0)) * 30)
            let hi = max(180, Int(ceil(Double(maxVal) / 30.0)) * 30)
            return (lo, max(lo + 60, hi))
        case .score:
            return (0, 100)
        case .sleep:
            let peak = max(vals.max() ?? 480, goalMinutes)
            let hi = max(120, Int(ceil(Double(peak) / 60.0)) * 60)
            return (0, hi)
        case .deep, .rem:
            let peak = vals.max() ?? 60
            let hi = max(60, Int(ceil(Double(peak) / 30.0)) * 30)
            return (0, hi)
        }
    }

    private var barColor: Color {
        switch metric {
        case .deep:
            return SleepStage.deep.color
        case .rem:
            return SleepStage.rem.color
        case .sleep, .bedtime, .score:
            return SleepTheme.accent
        }
    }

    var body: some View {
        let bounds = yBounds
        let midTick = (bounds.low + bounds.high) / 2
        let ticks = [bounds.high, midTick, bounds.low]
        let plotHeight: CGFloat = 176

        HStack(alignment: .top, spacing: 6) {
            // Y-axis tick labels
            VStack(alignment: .trailing) {
                ForEach(Array(ticks.enumerated()), id: \.offset) { idx, tick in
                    Text(shortAxisTick(tick))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                    if idx < ticks.count - 1 {
                        Spacer()
                    }
                }
            }
            .frame(width: 44, height: plotHeight, alignment: .trailing)

            VStack(spacing: 6) {
                GeometryReader { geo in
                    let width = max(1, geo.size.width)
                    let span = max(1, bounds.high - bounds.low)
                    let spacing: CGFloat = range == .week ? 8 : (range == .month ? 2.5 : 1)

                    ZStack(alignment: .bottomLeading) {
                        // Horizontal gridlines
                        VStack(spacing: 0) {
                            ForEach(0..<3, id: \.self) { idx in
                                Path { path in
                                    path.move(to: CGPoint(x: 0, y: 0.5))
                                    path.addLine(to: CGPoint(x: width, y: 0.5))
                                }
                                .stroke(
                                    Color.primary.opacity(0.08),
                                    style: StrokeStyle(lineWidth: 0.75, dash: [3, 3])
                                )
                                .frame(height: 1)

                                if idx < 2 {
                                    Spacer()
                                }
                            }
                        }
                        .frame(height: plotHeight)

                        // Goal reference line for sleep duration
                        if metric == .sleep, goalMinutes > bounds.low, goalMinutes <= bounds.high {
                            let goalFrac = CGFloat(goalMinutes - bounds.low) / CGFloat(span)
                            let goalY = plotHeight * (1 - goalFrac)
                            Path { path in
                                path.move(to: CGPoint(x: 0, y: goalY))
                                path.addLine(to: CGPoint(x: width, y: goalY))
                            }
                            .stroke(
                                SleepTheme.accent.opacity(0.45),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])
                            )
                        }

                        // Bars
                        HStack(alignment: .bottom, spacing: spacing) {
                            ForEach(entries) { entry in
                                let value = valueProvider(entry.day)
                                let isFocused = inspectedIndex == entry.index

                                barColumn(
                                    entry: entry,
                                    value: value,
                                    low: bounds.low,
                                    span: span,
                                    plotHeight: plotHeight,
                                    isFocused: isFocused
                                )
                            }
                        }
                        .frame(width: width, height: plotHeight, alignment: .bottom)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { location in
                        guard let entry = entry(at: location.x, width: width) else { return }
                        if range == .week || inspectedIndex == entry.index {
                            onOpenDetail(entry.index)
                        } else {
                            onInspect(entry.index)
                        }
                    }
                    .simultaneousGesture(
                        DragGesture(minimumDistance: 10)
                            .onChanged { value in
                                guard abs(value.translation.width) >= abs(value.translation.height) else { return }
                                if let entry = entry(at: value.location.x, width: width) {
                                    if inspectedIndex != entry.index {
                                        onInspect(entry.index)
                                    }
                                }
                            }
                    )
                }
                .frame(height: plotHeight)

                xAxisLabels
            }
        }
        .sensoryFeedback(.selection, trigger: inspectedIndex)
    }

    @ViewBuilder
    private func barColumn(
        entry: TrendEntry,
        value: Int?,
        low: Int,
        span: Int,
        plotHeight: CGFloat,
        isFocused: Bool
    ) -> some View {
        let corner: CGFloat = range == .week ? 6 : (range == .month ? 3 : 1.5)

        if let val = value {
            let normalized = min(1, max(0, CGFloat(val - low) / CGFloat(span)))
            let barHeight = max(6, normalized * (plotHeight - 4))
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(barColor.opacity(isFocused ? 1.0 : (range == .week ? 0.78 : 0.62)))
                .frame(maxWidth: range == .week ? 28 : .infinity)
                .frame(height: barHeight)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityLabel("\(entry.day.label)，\(formatter(val))")
        } else {
            // Missing record indicator: never plotted as 0-minute bar
            Capsule()
                .fill(Color.secondary.opacity(isFocused ? 0.85 : 0.4))
                .frame(maxWidth: range == .week ? 16 : .infinity)
                .frame(height: 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .accessibilityLabel("\(entry.day.label)，无记录")
        }
    }

    @ViewBuilder
    private var xAxisLabels: some View {
        if range == .week {
            HStack(spacing: 8) {
                ForEach(entries) { entry in
                    Text(shortDateLabel(entry.day.date))
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(inspectedIndex == entry.index ? SleepTheme.accent : .secondary)
                        .frame(maxWidth: .infinity)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
        } else if let first = entries.first, let last = entries.last {
            let mid = entries[entries.count / 2]
            HStack {
                Text(shortDateLabel(first.day.date))
                Spacer()
                Text(shortDateLabel(mid.day.date))
                Spacer()
                Text(shortDateLabel(last.day.date))
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }

    private func entry(at x: CGFloat, width: CGFloat) -> TrendEntry? {
        guard !entries.isEmpty, width > 0 else { return nil }
        let ratio = min(0.9999, max(0, x / width))
        let idx = Int(ratio * CGFloat(entries.count))
        return entries[min(max(0, idx), entries.count - 1)]
    }

    private func shortAxisTick(_ value: Int) -> String {
        switch metric {
        case .bedtime:
            return trendClockFromOffset(value)
        case .score:
            return "\(value)分"
        case .sleep, .deep, .rem:
            if value == 0 { return "0" }
            if value % 60 == 0 { return "\(value / 60)时" }
            if value < 60 { return "\(value)分" }
            return "\(value / 60)h\(value % 60)"
        }
    }

    private func shortDateLabel(_ date: Date) -> String {
        let comps = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        return "\(comps.month ?? 0)/\(comps.day ?? 0)"
    }
}

// MARK: - 私有模型与工具

private enum TrendRange: Int, CaseIterable, Identifiable, Sendable {
    case week = 7
    case month = 30
    case quarter = 90

    var id: Int { rawValue }

    var label: String {
        "\(rawValue)天"
    }
}

private enum TrendMetric: String, Identifiable, Equatable, Sendable {
    case sleep
    case bedtime
    case deep
    case rem
    case score

    var id: String { rawValue }

    var label: String {
        switch self {
        case .sleep: return "时长"
        case .bedtime: return "作息"
        case .deep: return "深睡"
        case .rem: return "REM"
        case .score: return "评分"
        }
    }
}

private struct TrendEntry: Identifiable {
    let index: Int
    let day: SleepDay

    var id: Int { index }
}

private struct TrendCard<Content: View>: View {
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

private func trendClockFromOffset(_ minutes: Int) -> String {
    let normalized = ((minutes % 1440) + 1440) % 1440
    let hour = normalized / 60
    let minute = normalized % 60
    return String(format: "%02d:%02d", hour, minute)
}

private func trendMean(_ values: [Int]) -> Int? {
    guard !values.isEmpty else { return nil }
    let sum = values.reduce(0, +)
    return Int((Double(sum) / Double(values.count)).rounded())
}
