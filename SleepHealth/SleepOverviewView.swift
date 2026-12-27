import SwiftUI

struct SleepOverviewView: View {
    @Environment(SleepStore.self) private var store

    var body: some View {
        @Bindable var store = store

        TabView(selection: $store.tab) {
            Tab("睡眠", systemImage: "moon.fill", value: 0) {
                SleepHomeTabView()
            }

            Tab("趋势", systemImage: "chart.bar.fill", value: 1) {
                TrendView()
            }

            Tab("AI 顾问", systemImage: "sparkles", value: 2) {
                AdvisorView()
            }
        }
        .tint(SleepTheme.accent)
        .sheet(item: $store.sheet) { sheet in
            SleepSheetView(sheet: sheet)
        }
    }
}

// MARK: - Sleep Home Tab

private struct SleepHomeTabView: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let day = store.day

        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    if let banner = store.importBanner, !store.isDemo {
                        HStack(alignment: .center, spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(SleepTheme.accent)
                            Text(banner)
                                .font(.caption)
                                .foregroundStyle(SleepTheme.ink)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                            Button {
                                store.dismissImportBanner()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(SleepTheme.muted)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("关闭同步提示")
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SleepTheme.accent.opacity(0.11), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    if !store.isDemo && (!store.hasDataSource || store.message != nil || store.isLoading) {
                        ConnectionView()
                    }

                    DateSwitcherBar(
                        label: day.label,
                        isFirst: store.isFirst,
                        isLatest: store.isLatest,
                        onPrev: { moveDay(-1) },
                        onNext: { moveDay(1) },
                        onPick: { store.sheet = .calendar }
                    )
                    .simultaneousGesture(daySwipeGesture)

                    HeroSleepCard(
                        day: day,
                        isLatest: store.isLatest,
                        onOpenDetail: { store.sheet = .detail }
                    )
                    .simultaneousGesture(daySwipeGesture)

                    StagesSummaryCard(
                        night: day.night,
                        onOpenDetail: { store.sheet = .detail }
                    )

                    NapsSummaryCard(
                        naps: day.naps,
                        napMinutes: day.napMinutes,
                        onOpenNaps: { store.sheet = .naps }
                    )

                    if !store.isDemo && day.sessions.contains(where: { $0.kind == .ambiguous }) {
                        Button("有待确认的睡眠时段，查看分类") { store.sheet = .detail }
                            .font(.subheadline)
                    }

                    TipReportBar(
                        day: day,
                        canUseDeepSeek: store.canUseRemoteAdvisor,
                        onOpenReport: { store.sheet = .report },
                        onAskDeepSeek: {
                            let question = day.night != nil
                                ? "结合这晚的主睡眠时长、阶段结构、夜醒、小睡与近 7/30 天基线，给出清晰的睡眠评估和今晚可执行作息建议。"
                                : "这晚缺少夜间主睡眠记录，结合此前 7/30 天基线与当天小睡情况，帮我分析近期节律并给今晚建议。"
                            store.askAdvisor(scope: .night, question: question)
                        }
                    )
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 16)
            }
            .refreshable { await store.pullToRefresh() }
            .scrollIndicators(.hidden)
            .background(SleepTheme.background.ignoresSafeArea())
            .navigationTitle("睡眠")
            .toolbarTitleDisplayMode(.inlineLarge)
            .toolbar {
                if store.isDemo {
                    ToolbarItem(placement: .topBarTrailing) {
                        Text("模拟数据")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SleepTheme.accent)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(SleepTheme.accent.opacity(0.10), in: Capsule())
                            .overlay(
                                Capsule()
                                    .strokeBorder(SleepTheme.accent.opacity(0.24), lineWidth: 0.5)
                            )
                            .accessibilityLabel("当前展示为模拟数据")
                    }
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        store.sheet = .settings
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.body.weight(.medium))
                            .foregroundStyle(SleepTheme.ink)
                    }
                    .accessibilityLabel("设置")
                }
            }
            .sensoryFeedback(.selection, trigger: day.label)
        }
    }

    private func moveDay(_ offset: Int) {
        if offset < 0 && store.isFirst { return }
        if offset > 0 && store.isLatest { return }
        if reduceMotion {
            store.move(offset)
        } else {
            withAnimation(.snappy(duration: 0.24)) {
                store.move(offset)
            }
        }
    }

    private var daySwipeGesture: some Gesture {
        DragGesture(minimumDistance: 24, coordinateSpace: .local)
            .onEnded { value in
                let dx = value.translation.width
                let dy = value.translation.height
                guard abs(dx) >= 42, abs(dx) > abs(dy) * 1.5 else { return }
                moveDay(dx < 0 ? 1 : -1)
            }
    }
}

// MARK: - Date Switcher Bar

private struct DateSwitcherBar: View {
    let label: String
    let isFirst: Bool
    let isLatest: Bool
    let onPrev: () -> Void
    let onNext: () -> Void
    let onPick: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onPrev) {
                Image(systemName: "chevron.left")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.ink)
                    .frame(minWidth: 44, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .disabled(isFirst)
            .opacity(isFirst ? 0.26 : 1)
            .accessibilityLabel("上一天")

            Button(action: onPick) {
                HStack(spacing: 6) {
                    Image(systemName: "calendar")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(SleepTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, minHeight: 42)
                .contentShape(Rectangle())
            }
            .accessibilityLabel("选择日期，当前\(label)")

            Button(action: onNext) {
                Image(systemName: "chevron.right")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.ink)
                    .frame(minWidth: 44, minHeight: 40)
                    .contentShape(Rectangle())
            }
            .disabled(isLatest)
            .opacity(isLatest ? 0.26 : 1)
            .accessibilityLabel("下一天")
        }
        .padding(.horizontal, 2)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(SleepTheme.card.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(SleepTheme.line, lineWidth: 0.5)
        )
        .accessibilityElement(children: .contain)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: onNext()
            case .decrement: onPrev()
            @unknown default: break
            }
        }
    }
}

// MARK: - Hero Sleep Card

private struct HeroSleepCard: View {
    let day: SleepDay
    let isLatest: Bool
    let onOpenDetail: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .largeTitle) private var heroNumberSize: CGFloat = 48
    @ScaledMetric(relativeTo: .body) private var heroUnitSize: CGFloat = 17

    var body: some View {
        if let night = day.night {
            Button(action: onOpenDetail) {
                populatedContent(night: night)
            }
            .buttonStyle(SleepCardButtonStyle())
            .accessibilityElement(children: .combine)
            .accessibilityHint("轻点查看夜间睡眠详情，左右滑动切换日期")
        } else {
            emptyContent
                .accessibilityElement(children: .combine)
                .accessibilityHint("左右滑动切换日期")
        }
    }

    private func populatedContent(night: SleepNight) -> some View {
        let title = isLatest ? "昨夜睡眠" : "夜间睡眠"

        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(SleepTheme.ink)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SleepTheme.ink.opacity(0.55))
            }

            Text(formattedHeroDuration(night.minutes))
                .lineLimit(1)
                .minimumScaleFactor(0.72)
                .accessibilityLabel(duration(night.minutes))

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) {
                    Text("入睡 \(clock(night.start))")
                    Circle()
                        .fill(SleepTheme.muted)
                        .frame(width: 3, height: 3)
                        .accessibilityHidden(true)
                    Text("醒来 \(clock(night.end))")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("入睡 \(clock(night.start))")
                    Text("醒来 \(clock(night.end))")
                }
            }
            .font(.subheadline.weight(.medium))
            .monospacedDigit()
            .foregroundStyle(SleepTheme.ink)

            if !day.reason.isEmpty {
                Text(day.reason)
                    .font(.footnote)
                    .foregroundStyle(SleepTheme.heroReason)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 2)
                    .padding(.trailing, dynamicTypeSize.isAccessibilitySize ? 0 : 28)
            }
        }
        .padding(.vertical, 16)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 172, alignment: .leading)
        .background {
            ZStack {
                SleepTheme.hero
                NightSceneryView(isEmpty: false, colorScheme: colorScheme)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(SleepTheme.heroLine, lineWidth: 0.5)
        )
        .shadow(color: SleepTheme.cardShadow, radius: 12, x: 0, y: 6)
    }

    private var emptyContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("无夜间记录", systemImage: "moon.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(SleepTheme.muted)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(SleepTheme.soft, in: Capsule())

            Text("暂无夜间数据")
                .font(.title3.weight(.bold))
                .foregroundStyle(SleepTheme.ink)

            Text(day.reason.isEmpty ? "这晚不计入平均时长。" : day.reason)
                .font(.footnote)
                .foregroundStyle(SleepTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.trailing, dynamicTypeSize.isAccessibilitySize ? 0 : 28)
        }
        .padding(.vertical, 18)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 164, alignment: .leading)
        .background {
            ZStack {
                SleepTheme.card
                NightSceneryView(isEmpty: true, colorScheme: colorScheme)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(SleepTheme.line, lineWidth: 0.5)
        )
        .shadow(color: SleepTheme.cardShadow, radius: 10, x: 0, y: 4)
    }

    private func formattedHeroDuration(_ totalMinutes: Int) -> AttributedString {
        let clamped = max(0, totalMinutes)
        let hours = clamped / 60
        let minutes = clamped % 60
        let numberFont = Font.system(size: min(heroNumberSize, 64), weight: .bold).monospacedDigit()
        let unitFont = Font.system(size: min(heroUnitSize, 24), weight: .semibold)

        var output = AttributedString()

        if hours > 0 {
            var hValue = AttributedString("\(hours)")
            hValue.font = numberFont
            hValue.foregroundColor = SleepTheme.ink
            output.append(hValue)

            var hUnit = AttributedString("\u{2009}小时\u{2009}")
            hUnit.font = unitFont
            hUnit.foregroundColor = SleepTheme.heroUnit
            output.append(hUnit)
        }

        if minutes > 0 || hours == 0 {
            var mValue = AttributedString("\(minutes)")
            mValue.font = numberFont
            mValue.foregroundColor = SleepTheme.ink
            output.append(mValue)

            var mUnit = AttributedString(hours > 0 ? "\u{2009}分" : "\u{2009}分钟")
            mUnit.font = unitFont
            mUnit.foregroundColor = SleepTheme.heroUnit
            output.append(mUnit)
        }

        return output
    }
}

// MARK: - Sleep Stages Summary Card

private struct StagesSummaryCard: View {
    let night: SleepNight?
    let onOpenDetail: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private struct StageEntry: Identifiable {
        let id: String
        let stage: SleepStage
        let minutes: Int
    }

    var body: some View {
        if let night {
            Button(action: onOpenDetail) {
                VStack(alignment: .leading, spacing: 11) {
                    HStack {
                        Text("睡眠阶段")
                            .font(.headline)
                            .foregroundStyle(SleepTheme.ink)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SleepTheme.muted.opacity(0.72))
                    }

                    let summary = stageSummary(for: night)
                    if summary.ribbon.isEmpty {
                        emptyStagesBody
                    } else {
                        StageRibbonBar(entries: summary.ribbon)
                            .frame(height: 15)

                        legendGrid(entries: summary.legend)

                        if summary.isUnspecifiedOnly {
                            Text("仅记录总睡眠时长，暂无细分阶段")
                                .font(.caption)
                                .foregroundStyle(SleepTheme.muted)
                        }
                    }
                }
                .padding(.vertical, 12)
                .padding(.horizontal, 14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .sleepCardSurface(cornerRadius: 22)
            }
            .buttonStyle(SleepCardButtonStyle())
            .accessibilityHint("轻点展开睡眠阶段详情")
        } else {
            VStack(alignment: .leading, spacing: 11) {
                Text("睡眠阶段")
                    .font(.headline)
                    .foregroundStyle(SleepTheme.ink)

                emptyStagesBody
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .sleepCardSurface(cornerRadius: 22)
        }
    }

    private var emptyStagesBody: some View {
        VStack(alignment: .leading, spacing: 10) {
            Capsule()
                .fill(SleepTheme.soft.opacity(0.85))
                .frame(height: 18)
                .accessibilityHidden(true)

            Text("暂无可展示的睡眠阶段分布")
                .font(.caption)
                .foregroundStyle(SleepTheme.muted)
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder
    private func legendGrid(entries: [StageEntry]) -> some View {
        let columnsCount = dynamicTypeSize.isAccessibilitySize ? min(2, entries.count) : max(1, entries.count)
        let columns = Array(repeating: GridItem(.flexible(), spacing: 6, alignment: .leading), count: columnsCount)

        LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
            ForEach(entries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(entry.stage.color)
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        Text(entry.stage.label)
                            .font(.caption)
                            .foregroundStyle(SleepTheme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }

                    Text(duration(entry.minutes))
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(SleepTheme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
            }
        }
    }

    private func stageSummary(for night: SleepNight) -> (ribbon: [StageEntry], legend: [StageEntry], isUnspecifiedOnly: Bool) {
        let deep = max(0, night.minutes(in: .deep))
        let core = max(0, night.minutes(in: .core))
        let rem = max(0, night.minutes(in: .rem))
        let awake = max(0, night.minutes(in: .awake))
        let unspecified = max(0, night.minutes(in: .unspecified))

        if deep + core + rem > 0 {
            let legend: [StageEntry] = [
                StageEntry(id: "deep", stage: .deep, minutes: deep),
                StageEntry(id: "core", stage: .core, minutes: core),
                StageEntry(id: "rem", stage: .rem, minutes: rem),
                StageEntry(id: "awake", stage: .awake, minutes: awake)
            ]
            var ribbon = legend.filter { $0.minutes > 0 }
            if unspecified > 0 {
                ribbon.append(StageEntry(id: "unspecified", stage: .unspecified, minutes: unspecified))
            }
            return (ribbon, ribbon, false)
        }

        let fallbackTotal = unspecified > 0 ? unspecified : max(0, night.minutes)
        if fallbackTotal > 0 {
            var entries = [StageEntry(id: "unspecified", stage: .unspecified, minutes: fallbackTotal)]
            if awake > 0 {
                entries.append(StageEntry(id: "awake", stage: .awake, minutes: awake))
            }
            return (entries, entries, true)
        }

        return ([], [], false)
    }

    private struct StageRibbonBar: View {
        let entries: [StageEntry]

        var body: some View {
            GeometryReader { proxy in
                let gap: CGFloat = 3
                let widths = segmentWidths(totalWidth: proxy.size.width, gap: gap)

                HStack(spacing: gap) {
                    ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                            .fill(entry.stage.color)
                            .frame(width: widths[index])
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7.5, style: .continuous))
            .accessibilityHidden(true)
        }

        private func segmentWidths(totalWidth: CGFloat, gap: CGFloat) -> [CGFloat] {
            guard !entries.isEmpty else { return [] }
            guard totalWidth > 0 else { return Array(repeating: 0, count: entries.count) }
            let usable = max(0, totalWidth - gap * CGFloat(entries.count - 1))
            let totalMinutes = Double(entries.reduce(0) { $0 + $1.minutes })
            guard totalMinutes > 0 else {
                return Array(repeating: usable / CGFloat(entries.count), count: entries.count)
            }

            let minSliver: CGFloat = min(5, usable / CGFloat(entries.count))
            let raw = entries.map { entry in
                max(minSliver, usable * CGFloat(Double(entry.minutes) / totalMinutes))
            }
            let sum = raw.reduce(0, +)
            guard sum > usable, sum > 0 else { return raw }
            let scale = usable / sum
            return raw.map { $0 * scale }
        }
    }
}

// MARK: - Naps Summary Card

private struct NapsSummaryCard: View {
    let naps: [SleepNap]
    let napMinutes: Int
    let onOpenNaps: () -> Void

    var body: some View {
        let shownNaps = Array(naps.prefix(2))
        let extraCount = max(0, naps.count - shownNaps.count)

        Button(action: onOpenNaps) {
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 8) {
                    HStack(spacing: 7) {
                        Image(systemName: "sun.max.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(SleepTheme.warm)
                            .frame(width: 24, height: 24)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(SleepTheme.warmSoft)
                            )
                            .accessibilityHidden(true)

                        Text("零星小睡")
                            .font(.headline)
                            .foregroundStyle(SleepTheme.ink)
                    }

                    Spacer()

                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(SleepTheme.muted.opacity(0.72))
                }

                if naps.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("暂无小睡记录")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(SleepTheme.ink)
                        Text("小睡单独统计，不计入夜间时长")
                            .font(.caption)
                            .foregroundStyle(SleepTheme.muted)
                    }
                    .padding(.vertical, 4)
                } else {
                    HStack(alignment: .firstTextBaseline) {
                        Text(duration(napMinutes))
                            .font(.title2.weight(.bold))
                            .monospacedDigit()
                            .foregroundStyle(SleepTheme.ink)

                        Spacer()

                        Text("共 \(naps.count) 次")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(SleepTheme.muted)
                    }

                    VStack(spacing: 5) {
                        ForEach(shownNaps) { nap in
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(SleepTheme.warm)
                                    .frame(width: 6, height: 6)
                                    .accessibilityHidden(true)

                                Text("\(clock(nap.start))–\(clock(nap.end))")
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(SleepTheme.ink)

                                Spacer()

                                Text(duration(nap.minutes))
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(SleepTheme.muted)
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .frame(minHeight: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(SleepTheme.pill)
                            )
                        }

                        if extraCount > 0 {
                            Text("另有 \(extraCount) 次小睡")
                                .font(.caption2)
                                .foregroundStyle(SleepTheme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.leading, 2)
                        }
                    }
                }
            }
            .padding(.vertical, 11)
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sleepCardSurface(cornerRadius: 22)
        }
        .buttonStyle(SleepCardButtonStyle())
        .accessibilityHint("轻点查看零星小睡记录")
    }
}

// MARK: - Tip & Report Bar

private struct TipReportBar: View {
    let day: SleepDay
    let canUseDeepSeek: Bool
    let onOpenReport: () -> Void
    let onAskDeepSeek: () -> Void

    var body: some View {
        let hasTip = day.night != nil && !day.tip.isEmpty
        let tag = hasTip ? "今晚建议" : "睡眠洞察"
        let message = hasTip
            ? day.tip
            : (day.tip.isEmpty ? "这晚缺少记录，查看近期睡眠时长。" : day.tip)

        HStack(spacing: 10) {
            Button(action: onOpenReport) {
                HStack(spacing: 10) {
                    Image(systemName: "sparkles")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                        .frame(width: 34, height: 34)
                        .background(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(SleepTheme.accent.opacity(0.13))
                        )
                        .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(tag)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(SleepTheme.accent)
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(SleepTheme.ink)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("轻点查看睡眠报告")

            if canUseDeepSeek {
                Button(action: onAskDeepSeek) {
                    Text("深度解读")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(SleepTheme.soft, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("用 DeepSeek 深度解读这晚睡眠")
            } else {
                Button(action: onOpenReport) {
                    Image(systemName: "arrow.right")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(SleepTheme.muted.opacity(0.72))
                        .frame(width: 28, height: 28)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHidden(true)
            }
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .sleepCardSurface(cornerRadius: 20)
    }
}

// MARK: - Native Night Lake & Mountain Scenery Illustration

private struct NightSceneryView: View {
    let isEmpty: Bool
    let colorScheme: ColorScheme

    private static let geometry = SceneGeometry()

    var body: some View {
        let palette = SleepTheme.SceneryPalette(colorScheme: colorScheme)
        let scene = Self.geometry

        Canvas(opaque: false, rendersAsynchronously: false) { context, size in
            guard size.width > 0, size.height > 0 else { return }

            let scale = max(size.height / 260.0, (size.width * 1.46) / 700.0)
            let translateX = size.width - 609.26 * scale
            let translateY = (size.height - 260.0 * scale) * 0.5

            context.concatenate(
                CGAffineTransform(translationX: translateX, y: translateY)
                    .scaledBy(x: scale, y: scale)
            )

            // 1. Sky gradient
            let skyRect = CGRect(x: 0, y: 0, width: 700, height: 200)
            context.fill(
                Path(skyRect),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: palette.sky1, location: 0.0),
                        .init(color: palette.sky2, location: 0.6),
                        .init(color: palette.sky3, location: 1.0)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 126, y: 200)
                )
            )

            // 2. Moon glow & full moon
            let moonCenter = CGPoint(x: 499, y: 80)
            let glowRect = CGRect(x: 499 - 124, y: 80 - 124, width: 248, height: 248)
            context.fill(
                Path(ellipseIn: glowRect),
                with: .radialGradient(
                    Gradient(colors: [palette.glowInner, palette.glowOuter]),
                    center: moonCenter,
                    startRadius: 0,
                    endRadius: 124
                )
            )
            context.fill(
                Path(ellipseIn: CGRect(x: 499 - 35, y: 80 - 35, width: 70, height: 70)),
                with: .color(palette.moon)
            )

            // 3. Stars & 4-point sparkles
            for star in scene.stars {
                let rect = CGRect(
                    x: star.x - star.radius,
                    y: star.y - star.radius,
                    width: star.radius * 2,
                    height: star.radius * 2
                )
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(star.opacity)))
            }
            context.fill(scene.sparkleStars, with: .color(.white))

            // 4. Layered mountain ridges & distant pines
            context.fill(scene.farMountain, with: .color(palette.far))
            context.fill(scene.midMountain, with: .color(palette.mid))
            context.fill(scene.nearLayer, with: .color(palette.near))

            // 5. Moonlit lake & water reflections
            let lakeRect = CGRect(x: 0, y: 186, width: 700, height: 74)
            context.fill(
                Path(lakeRect),
                with: .linearGradient(
                    Gradient(colors: [palette.sky3, palette.water]),
                    startPoint: CGPoint(x: 0, y: 186),
                    endPoint: CGPoint(x: 0, y: 260)
                )
            )
            for ripple in scene.ripples {
                context.fill(
                    Path(roundedRect: ripple.rect, cornerRadius: 0.65),
                    with: .color(palette.shimmer.opacity(ripple.opacity))
                )
            }

            // 6. Mid-foreground shorelines & pine forests
            context.fill(scene.pineLayer, with: .color(palette.pine))

            // 7. Foreground headlands & tall pine silhouettes
            context.fill(scene.frontLayer, with: .color(palette.front))

            // 8. Soft left atmospheric haze
            context.fill(
                Path(CGRect(x: 0, y: 0, width: 700, height: 260)),
                with: .linearGradient(
                    Gradient(stops: [
                        .init(color: palette.haze, location: 0.0),
                        .init(color: palette.haze.opacity(0), location: 0.56)
                    ]),
                    startPoint: CGPoint(x: 0, y: 0),
                    endPoint: CGPoint(x: 700, y: 0)
                )
            )
        }
        .opacity(isEmpty ? 0.28 : 0.92)
        .mask {
            LinearGradient(
                stops: [
                    .init(color: .clear, location: 0.0),
                    .init(color: .clear, location: 0.40),
                    .init(color: .black.opacity(0.14), location: 0.51),
                    .init(color: .black, location: 0.77),
                    .init(color: .black, location: 1.0)
                ],
                startPoint: .leading,
                endPoint: .trailing
            )
        }
    }

    private struct StarDot: Sendable {
        let x: CGFloat
        let y: CGFloat
        let radius: CGFloat
        let opacity: Double
    }

    private struct LakeRipple: Sendable {
        let rect: CGRect
        let opacity: Double
    }

    private struct SeededRandom: Sendable {
        private var seed: Int64 = 71

        mutating func next() -> Double {
            seed = (seed * 16_807) % 2_147_483_647
            return Double(seed) / 2_147_483_647.0
        }
    }

    private struct SceneGeometry: Sendable {
        let stars: [StarDot]
        let sparkleStars: Path
        let farMountain: Path
        let midMountain: Path
        let nearLayer: Path
        let ripples: [LakeRipple]
        let pineLayer: Path
        let frontLayer: Path

        init() {
            var rng = SeededRandom()

            var starList: [StarDot] = []
            starList.reserveCapacity(62)
            for _ in 0..<62 {
                let x = floor(rng.next() * 700.0)
                let y = floor(120.0 * rng.next())
                let r = 0.35 + rng.next()
                let opacity = 0.45 + 0.55 * rng.next()
                starList.append(StarDot(x: x, y: y, radius: r, opacity: opacity))
            }
            stars = starList

            var sparkles = Path()
            let sparkleCenters: [(CGFloat, CGFloat)] = [
                (405, 53), (589, 34), (329, 82),
                (642, 85), (250, 43), (444, 113)
            ]
            for (cx, cy) in sparkleCenters {
                sparkles.move(to: CGPoint(x: cx, y: cy - 6))
                sparkles.addQuadCurve(to: CGPoint(x: cx + 5, y: cy), control: CGPoint(x: cx, y: cy))
                sparkles.addQuadCurve(to: CGPoint(x: cx, y: cy + 6), control: CGPoint(x: cx, y: cy))
                sparkles.addQuadCurve(to: CGPoint(x: cx - 5, y: cy), control: CGPoint(x: cx, y: cy))
                sparkles.addQuadCurve(to: CGPoint(x: cx, y: cy - 6), control: CGPoint(x: cx, y: cy))
                sparkles.closeSubpath()
            }
            sparkleStars = sparkles

            var far = Path()
            far.move(to: CGPoint(x: 0, y: 148))
            far.addQuadCurve(to: CGPoint(x: 138, y: 102), control: CGPoint(x: 100, y: 138))
            far.addQuadCurve(to: CGPoint(x: 280, y: 111), control: CGPoint(x: 176, y: 66))
            far.addQuadCurve(to: CGPoint(x: 343, y: 116), control: CGPoint(x: 306, y: 124))
            far.addQuadCurve(to: CGPoint(x: 416, y: 131), control: CGPoint(x: 380, y: 108))
            far.addQuadCurve(to: CGPoint(x: 518, y: 136), control: CGPoint(x: 470, y: 154))
            far.addQuadCurve(to: CGPoint(x: 608, y: 110), control: CGPoint(x: 566, y: 118))
            far.addQuadCurve(to: CGPoint(x: 700, y: 84), control: CGPoint(x: 650, y: 102))
            far.addLine(to: CGPoint(x: 700, y: 192))
            far.addLine(to: CGPoint(x: 0, y: 192))
            far.closeSubpath()
            farMountain = far

            var mid = Path()
            mid.move(to: CGPoint(x: 0, y: 122))
            mid.addQuadCurve(to: CGPoint(x: 169, y: 119), control: CGPoint(x: 86, y: 72))
            mid.addQuadCurve(to: CGPoint(x: 310, y: 145), control: CGPoint(x: 252, y: 166))
            mid.addCurve(
                to: CGPoint(x: 459, y: 159),
                control1: CGPoint(x: 368, y: 138),
                control2: CGPoint(x: 409, y: 172)
            )
            mid.addCurve(
                to: CGPoint(x: 607, y: 128),
                control1: CGPoint(x: 509, y: 146),
                control2: CGPoint(x: 554, y: 121)
            )
            mid.addCurve(
                to: CGPoint(x: 700, y: 111),
                control1: CGPoint(x: 660, y: 135),
                control2: CGPoint(x: 667, y: 98)
            )
            mid.addLine(to: CGPoint(x: 700, y: 191))
            mid.addLine(to: CGPoint(x: 0, y: 191))
            mid.closeSubpath()
            midMountain = mid

            var near = Path()
            near.move(to: CGPoint(x: 0, y: 100))
            near.addCurve(
                to: CGPoint(x: 341, y: 167),
                control1: CGPoint(x: 161, y: 71),
                control2: CGPoint(x: 248, y: 157)
            )
            near.addLine(to: CGPoint(x: 454, y: 187))
            near.addLine(to: CGPoint(x: 0, y: 187))
            near.closeSubpath()

            near.move(to: CGPoint(x: 700, y: 109))
            near.addLine(to: CGPoint(x: 495, y: 188))
            near.addLine(to: CGPoint(x: 700, y: 188))
            near.closeSubpath()

            Self.appendForest(to: &near, from: 530, to: 708, y: 176, dy: -66, count: 115, height: 15, rng: &rng)
            nearLayer = near

            var rippleList: [LakeRipple] = []
            rippleList.reserveCapacity(48)
            for i in 0..<48 {
                let x = round(499.0 + (rng.next() - 0.6) * Double(i + 18))
                let width = round(5.0 + 18.0 * rng.next())
                let opacity = max(0.15, 0.85 - rng.next() * 0.5)
                let rect = CGRect(x: x, y: 186.0 + Double(i) * 1.45, width: width, height: 1.3)
                rippleList.append(LakeRipple(rect: rect, opacity: opacity))
            }
            ripples = rippleList

            var pine = Path()
            pine.move(to: CGPoint(x: 700, y: 165))
            pine.addLine(to: CGPoint(x: 544, y: 197))
            pine.addLine(to: CGPoint(x: 700, y: 201))
            pine.closeSubpath()

            pine.move(to: CGPoint(x: 0, y: 138))
            pine.addLine(to: CGPoint(x: 388, y: 193))
            pine.addLine(to: CGPoint(x: 338, y: 197))
            pine.addLine(to: CGPoint(x: 438, y: 211))
            pine.addLine(to: CGPoint(x: 0, y: 219))
            pine.closeSubpath()

            Self.appendForest(to: &pine, from: 550, to: 701, y: 196, dy: -30, count: 84, height: 27, rng: &rng)
            Self.appendForest(to: &pine, from: 70, to: 370, y: 150, dy: 43, count: 130, height: 33, rng: &rng)
            pineLayer = pine

            var front = Path()
            front.move(to: CGPoint(x: 700, y: 181))
            front.addQuadCurve(to: CGPoint(x: 543, y: 238), control: CGPoint(x: 609, y: 226))
            front.addLine(to: CGPoint(x: 455, y: 260))
            front.addLine(to: CGPoint(x: 700, y: 260))
            front.closeSubpath()

            front.move(to: CGPoint(x: 0, y: 204))
            front.addQuadCurve(to: CGPoint(x: 412, y: 260), control: CGPoint(x: 249, y: 186))
            front.addLine(to: CGPoint(x: 0, y: 260))
            front.closeSubpath()

            Self.appendForest(to: &front, from: 581, to: 706, y: 230, dy: -47, count: 45, height: 58, rng: &rng)
            Self.appendForest(to: &front, from: 666, to: 728, y: 213, dy: -26, count: 11, height: 102, rng: &rng)
            Self.appendForest(to: &front, from: 25, to: 245, y: 206, dy: 10, count: 72, height: 62, rng: &rng)
            frontLayer = front
        }

        private static let pineTemplatePoints: [CGPoint] = [
            CGPoint(x: 0, y: -50),
            CGPoint(x: -5, y: -35),
            CGPoint(x: -3, y: -36),
            CGPoint(x: -9, y: -23),
            CGPoint(x: -5, y: -24),
            CGPoint(x: -13, y: -10),
            CGPoint(x: -7, y: -12),
            CGPoint(x: -16, y: 2),
            CGPoint(x: 16, y: 2),
            CGPoint(x: 7, y: -12),
            CGPoint(x: 13, y: -10),
            CGPoint(x: 5, y: -24),
            CGPoint(x: 9, y: -23),
            CGPoint(x: 3, y: -36),
            CGPoint(x: 5, y: -35)
        ]

        private static func appendForest(
            to path: inout Path,
            from startX: Double,
            to endX: Double,
            y baseY: Double,
            dy deltaY: Double,
            count: Int,
            height: Double,
            rng: inout SeededRandom
        ) {
            guard count > 0 else { return }
            let countDouble = Double(count)
            for i in 0..<count {
                let t = Double(i) / countDouble
                let x = startX + (endX - startX) * t
                let y = baseY + deltaY * t
                let scale = ((0.18 + 0.82 * rng.next()) * height) / 50.0

                guard let first = pineTemplatePoints.first else { continue }
                path.move(to: CGPoint(x: x + Double(first.x) * scale, y: y + Double(first.y) * scale))
                for point in pineTemplatePoints.dropFirst() {
                    path.addLine(to: CGPoint(x: x + Double(point.x) * scale, y: y + Double(point.y) * scale))
                }
                path.closeSubpath()
            }
        }
    }
}

// MARK: - Shared Card Surface & Press Style

private struct SleepCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985 : 1.0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

extension View {
    func sleepCardSurface(cornerRadius: CGFloat) -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(SleepTheme.card)
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(SleepTheme.line, lineWidth: 0.5)
            )
            .shadow(color: SleepTheme.cardShadow, radius: 10, x: 0, y: 4)
    }
}
