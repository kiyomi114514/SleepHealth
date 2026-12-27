import SwiftUI

struct AdvisorView: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    @State private var scope: AdvisorScope = .night
    @State private var preferRemote = true
    @State private var includeHistory = true
    @State private var inputText = ""
    @State private var turns: [Turn] = []
    @State private var pendingTurnID: UUID?
    @State private var pendingDispatch: DispatchPreview?
    @State private var notice: String?
    @State private var lastRevision: Int?
    @FocusState private var isInputFocused: Bool

    private struct Turn: Identifiable, Sendable {
        let id = UUID()
        let dayLabel: String
        let question: String
        let scope: AdvisorScope
        var summary: String
        var historyCount: Int = 0
        let localAnswer: String
        var remoteReply: String? = nil
        var remoteError: String? = nil
        var awaitingRemote: Bool = false
    }

    private struct DispatchPreview: Identifiable, Sendable {
        let id = UUID()
        let revision: Int
        let dayLabel: String
        let question: String
        let scope: AdvisorScope
        let summary: String
        let history: [AdvisorHistoryTurn]
        let retryTurnID: UUID?
        let clearDraft: Bool
    }

    private var canUseRemote: Bool { store.canUseRemoteAdvisor }
    private var willSendRemotely: Bool { canUseRemote && preferRemote }
    private var accentInk: Color { colorScheme == .dark ? SleepTheme.background : .white }
    private var windowDays: Int { min(scope.windowDays, min(store.index + 1, store.days.count)) }
    private var canSubmit: Bool { !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.advisor.loading }
    private var badge: String {
        if store.isDemo { return "仅本机·模拟" }
        if canUseRemote { return preferRemote ? "DeepSeek·确认发" : "本机/可直连" }
        return "仅本机"
    }

    private var presets: [String] {
        switch scope {
        case .night:
            return [
                "综合评估这晚睡眠结构与质量",
                "结合基线，今晚几点上床更合适？",
                "分析夜醒、阶段占比与小睡影响",
                "明天精力恢复有什么实用建议？"
            ]
        case .week:
            return [
                "全面复盘近 7 天睡眠规律与短板",
                "入睡和起床波动大吗？如何稳住节律？",
                "近 7 天深睡与 REM 结构如何？",
                "制定下周可执行的作息调整计划"
            ]
        case .month:
            return [
                "对比近 30 天长期趋势与近期变化",
                "分析工作日与周末的作息时差",
                "结合达标率，需要调整睡眠目标吗？",
                "总结最值得先改善的 2 个睡眠习惯"
            ]
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        controlsCard
                        if let notice {
                            HStack(spacing: 8) {
                                Label(notice, systemImage: "info.circle.fill").font(.caption).foregroundStyle(SleepTheme.ink)
                                Spacer(minLength: 4)
                                Button { self.notice = nil } label: { Image(systemName: "xmark").font(.caption2).foregroundStyle(SleepTheme.muted) }
                                    .buttonStyle(.plain).accessibilityLabel("关闭提示")
                            }
                            .padding(11).background(SleepTheme.warmSoft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        if turns.isEmpty {
                            quickLaunchCard
                        }
                        ForEach(turns) { turnCard($0) }
                        if !turns.isEmpty {
                            presetStrip
                        }
                        Color.clear.frame(height: 6).id("bottom")
                    }
                    .padding(.horizontal, 16).padding(.vertical, 8)
                }
                .scrollDismissesKeyboard(.interactively)
                .background(SleepTheme.background.ignoresSafeArea())
                .safeAreaInset(edge: .bottom, spacing: 0) { composerBar }
                .onChange(of: turns.count) { _, _ in
                    withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo("bottom", anchor: .bottom) }
                }
            }
            .navigationTitle("AI 顾问")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Text(badge).font(.caption2.weight(.semibold)).foregroundStyle(SleepTheme.accent)
                        .padding(.horizontal, 9).padding(.vertical, 4).background(SleepTheme.soft, in: Capsule())
                    Button { store.sheet = .settings } label: { Image(systemName: "gearshape").foregroundStyle(SleepTheme.ink) }
                        .accessibilityLabel("设置")
                }
            }
        }
        .onAppear {
            syncRevision()
            handlePendingTrigger()
        }
        .onChange(of: store.revision) { _, _ in syncRevision() }
        .onChange(of: store.pendingAdvisorTrigger) { _, _ in handlePendingTrigger() }
        .onChange(of: canUseRemote) { _, ok in
            if ok {
                preferRemote = true
            } else {
                pendingDispatch = nil
            }
        }
        .onChange(of: store.advisor.loading) { _, _ in syncAdvisor() }
        .onChange(of: store.advisor.reply) { _, _ in syncAdvisor() }
        .onChange(of: store.advisor.error) { _, _ in syncAdvisor() }
        .sheet(item: $pendingDispatch) { preview in
            confirmationSheet(preview).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
    }

    private var controlsCard: some View {
        @Bindable var advisor = store.advisor

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(
                    scope == .night ? store.day.label : "截至 \(store.day.label) · 近 \(windowDays) 天",
                    systemImage: "calendar"
                )
                .font(.caption.weight(.semibold)).foregroundStyle(SleepTheme.ink)
                Spacer(minLength: 4)
                if scope == .night {
                    Text(store.day.night.map { "主睡眠 \(duration($0.minutes))" } ?? "当晚无夜间记录")
                        .font(.caption).monospacedDigit().foregroundStyle(SleepTheme.muted)
                } else {
                    Text("结构化多日摘要")
                        .font(.caption).foregroundStyle(SleepTheme.muted)
                }
            }

            Picker("分析范围", selection: $scope) {
                ForEach(AdvisorScope.allCases) { item in
                    Text(item.label).tag(item)
                }
            }
            .pickerStyle(.segmented)

            if canUseRemote {
                Toggle("DeepSeek 直连（每次确认）", isOn: $preferRemote)
                    .font(.footnote.weight(.medium)).foregroundStyle(SleepTheme.ink).tint(SleepTheme.accent)
                if preferRemote && !turns.isEmpty {
                    Toggle("追问附带前 \(min(completedHistoryCount, AdvisorCodec.maxHistoryTurns)) 轮上下文", isOn: $includeHistory)
                        .font(.caption).foregroundStyle(SleepTheme.muted).tint(SleepTheme.accent)
                }
            } else {
                HStack(spacing: 8) {
                    Text(store.isDemo ? "模拟模式仅本机分析，不联网。" : "默认仅本机分析，断网可用；开启 DeepSeek 与密钥在设置。")
                        .font(.caption).foregroundStyle(SleepTheme.muted)
                    if !store.isDemo {
                        Spacer(minLength: 4)
                        Button("去设置") { store.sheet = .settings }
                            .font(.caption.weight(.semibold)).foregroundStyle(SleepTheme.accent).buttonStyle(.plain)
                    }
                }
            }

            Divider()

            DisclosureGroup {
                VStack(alignment: .leading, spacing: 10) {
                    Toggle("摘要附带入睡/醒来钟点", isOn: $advisor.includeClock)
                        .font(.caption.weight(.medium)).foregroundStyle(SleepTheme.ink).tint(SleepTheme.accent)
                    Text(store.summary(scope: scope))
                        .font(.footnote).monospacedDigit().foregroundStyle(SleepTheme.ink).textSelection(.enabled)
                        .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                        .background(SleepTheme.pill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    HStack(spacing: 14) {
                        Button("夜间详情") { store.sheet = .detail }.disabled(store.day.night == nil)
                            .foregroundStyle(store.day.night == nil ? SleepTheme.muted : SleepTheme.accent)
                        Button("睡眠报告") { store.sheet = .report }.foregroundStyle(SleepTheme.accent)
                        if !store.day.naps.isEmpty { Button("零星小睡") { store.sheet = .naps }.foregroundStyle(SleepTheme.warm) }
                        Spacer(minLength: 0)
                        Button("趋势") { store.tab = 1 }.foregroundStyle(SleepTheme.muted)
                    }
                    .font(.caption.weight(.semibold)).buttonStyle(.plain)
                }
                .padding(.top, 6)
            } label: {
                Label("查看结构化摘要与本地依据", systemImage: "checklist")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(SleepTheme.ink)
            }
            .tint(SleepTheme.accent)
        }
        .advisorCard()
    }

    private var quickLaunchCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: willSendRemotely ? "sparkles" : "cpu")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(SleepTheme.accent)
                Text(willSendRemotely ? "让 DeepSeek 深度参与分析（\(scope.label)）" : "快速开始（\(scope.label)）")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.ink)
            }

            Text(
                willSendRemotely
                ? "已自动整理阶段、夜醒、小睡、7/30 天基线与作息波动；点下方问题即可预览并确认发送。"
                : "点下方问题立即查看本机结构化分析；若在设置中开启 DeepSeek，还可进一步深度追问。"
            )
            .font(.caption)
            .foregroundStyle(SleepTheme.muted)
            .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 8) {
                ForEach(presets, id: \.self) { question in
                    Button {
                        submit(question, scope: scope, clearDraft: false)
                    } label: {
                        HStack(spacing: 8) {
                            Text(question)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(SleepTheme.ink)
                                .multilineTextAlignment(.leading)
                            Spacer(minLength: 6)
                            Image(systemName: willSendRemotely ? "sparkles" : "arrow.up.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(SleepTheme.accent)
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(SleepTheme.soft, in: RoundedRectangle(cornerRadius: 13, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(store.advisor.loading)
                }
            }
        }
        .advisorCard(radius: 18)
    }

    private func turnCard(_ turn: Turn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .trailing, spacing: 3) {
                Text("\(turn.scope.label) · \(turn.scope == .night ? turn.dayLabel : "截至 \(turn.dayLabel)")")
                    .font(.caption2).foregroundStyle(SleepTheme.muted)
                Text(turn.question).font(.subheadline).foregroundStyle(accentInk)
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(SleepTheme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Label(
                        turn.remoteReply != nil ? "DeepSeek 解读" : (store.isDemo ? "本机模拟解读" : "本机统计解读"),
                        systemImage: turn.remoteReply != nil ? "sparkles" : "cpu"
                    )
                    .font(.caption.weight(.semibold)).foregroundStyle(SleepTheme.accent)

                    if turn.remoteReply != nil && turn.historyCount > 0 {
                        Text("含 \(turn.historyCount) 轮上下文")
                            .font(.caption2)
                            .foregroundStyle(SleepTheme.muted)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(SleepTheme.pill, in: Capsule())
                    }

                    Spacer(minLength: 0)
                    if turn.awaitingRemote {
                        ProgressView().controlSize(.mini)
                        Button("取消等待") { store.advisor.cancel() }
                            .font(.caption2.weight(.semibold)).foregroundStyle(SleepTheme.muted).buttonStyle(.plain)
                    }
                }
                Text(turn.remoteReply ?? turn.localAnswer)
                    .font(.subheadline)
                    .foregroundStyle(SleepTheme.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                if let error = turn.remoteError, turn.remoteReply == nil {
                    Label("\(error) 已保留上方本机分析。", systemImage: "wifi.exclamationmark")
                        .font(.caption).foregroundStyle(SleepTheme.warm)
                        .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                        .background(SleepTheme.warmSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                if turn.remoteReply != nil {
                    DisclosureGroup("对照本机解读与发送摘要") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(turn.localAnswer).font(.caption).foregroundStyle(SleepTheme.muted)
                            Divider()
                            Text(turn.summary).font(.caption).monospacedDigit().foregroundStyle(SleepTheme.muted).textSelection(.enabled)
                        }
                        .padding(.top, 4)
                    }
                    .font(.caption.weight(.medium)).tint(SleepTheme.accent)
                }
                Divider()
                HStack(spacing: 12) {
                    if store.day.night != nil { Button("回查详情") { store.sheet = .detail }.foregroundStyle(SleepTheme.accent) }
                    Button("报告") { store.sheet = .report }.foregroundStyle(SleepTheme.muted)
                    Spacer(minLength: 0)
                    if canUseRemote && !turn.awaitingRemote {
                        Button(turn.remoteReply == nil ? "用 DeepSeek 解读" : "重新确认发送") {
                            openPreview(question: turn.question, scope: turn.scope, retryTurnID: turn.id, clearDraft: false)
                        }
                        .foregroundStyle(SleepTheme.accent).disabled(store.advisor.loading)
                    }
                }
                .font(.caption.weight(.semibold)).buttonStyle(.plain)
            }
            .advisorCard(radius: 18)
        }
    }

    private var presetStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(presets, id: \.self) { question in
                    Button(question) { submit(question, scope: scope, clearDraft: false) }
                        .font(.caption.weight(.medium)).foregroundStyle(SleepTheme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 8).background(SleepTheme.soft, in: Capsule())
                        .buttonStyle(.plain).disabled(store.advisor.loading)
                }
                Button("清空对话") { resetSession() }
                    .font(.caption.weight(.medium)).foregroundStyle(SleepTheme.muted)
                    .padding(.horizontal, 12).padding(.vertical, 8).background(SleepTheme.card, in: Capsule())
                    .overlay(Capsule().strokeBorder(SleepTheme.line, lineWidth: 0.5)).buttonStyle(.plain)
            }
        }
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField(turns.isEmpty ? "输入想让顾问分析的问题…" : "继续追问…", text: $inputText)
                    .textFieldStyle(.plain).font(.body).focused($isInputFocused).submitLabel(.send)
                    .onSubmit(submitDraft).padding(.horizontal, 12).padding(.vertical, 9)
                Button(action: submitDraft) {
                    Text(willSendRemotely ? "预览发送" : "发送").font(.subheadline.weight(.semibold)).foregroundStyle(accentInk)
                        .padding(.horizontal, 13).padding(.vertical, 8)
                        .background(canSubmit ? SleepTheme.accent : SleepTheme.accent.opacity(0.38), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                }
                .buttonStyle(.plain).disabled(!canSubmit).padding(.trailing, 5)
            }
            .background(SleepTheme.card, in: RoundedRectangle(cornerRadius: 15, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(isInputFocused ? SleepTheme.accent.opacity(0.6) : SleepTheme.line, lineWidth: isInputFocused ? 1 : 0.5))
            Text(willSendRemotely ? "外发前完整预览问题、结构化摘要与上下文，确认才发送；不作医学诊断。" : "默认仅本机统计解读，断网可用；仅供参考，不作医学诊断。")
                .font(.caption2).foregroundStyle(SleepTheme.muted)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(SleepTheme.background.opacity(0.96)).overlay(alignment: .top) { Divider() }
    }

    private func confirmationSheet(_ preview: DispatchPreview) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("仅发送下方完整展示的内容；原始健康样本、设备标识与逐分钟阶段时间线永不发送，取消不发起请求。", systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(SleepTheme.muted).fixedSize(horizontal: false, vertical: true)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(SleepTheme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                    previewField("将发送的问题", preview.question)

                    previewField(
                        preview.scope == .night
                        ? "将发送的结构化摘要（单晚 · \(preview.dayLabel)）"
                        : "将发送的结构化摘要（\(preview.scope.label) · 截至 \(preview.dayLabel)）",
                        preview.summary
                    )

                    if !preview.history.isEmpty {
                        DisclosureGroup("附带本轮前 \(preview.history.count) 轮对话上下文") {
                            VStack(alignment: .leading, spacing: 10) {
                                ForEach(Array(preview.history.enumerated()), id: \.offset) { idx, item in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("第 \(idx + 1) 轮 · 问：\(item.question)")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(SleepTheme.ink)
                                        Text("答：\(item.answer)")
                                            .font(.caption)
                                            .foregroundStyle(SleepTheme.muted)
                                            .lineLimit(4)
                                    }
                                    if idx < preview.history.count - 1 { Divider() }
                                }
                            }
                            .padding(.top, 6)
                        }
                        .font(.caption.weight(.semibold))
                        .tint(SleepTheme.accent)
                        .advisorCard(radius: 14)
                    }

                    Text("AI 解读不改写本地统计，不作医学诊断。").font(.caption).foregroundStyle(SleepTheme.muted)
                }
                .padding(16)
            }
            .background(SleepTheme.background.ignoresSafeArea())
            .navigationTitle("确认发送到 DeepSeek").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("取消") { pendingDispatch = nil } } }
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 10) {
                    Button { pendingDispatch = nil } label: { Text("取消").frame(maxWidth: .infinity) }.buttonStyle(.bordered)
                    Button { confirmDispatch(preview) } label: { Text("确认发送").foregroundStyle(accentInk).frame(maxWidth: .infinity) }.buttonStyle(.borderedProminent)
                }
                .controlSize(.large).tint(SleepTheme.accent).padding(.horizontal, 16).padding(.vertical, 10)
                .background(SleepTheme.background.opacity(0.96)).overlay(alignment: .top) { Divider() }
            }
        }
    }

    private func previewField(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(SleepTheme.muted)
            Text(text).font(.footnote).monospacedDigit().foregroundStyle(SleepTheme.ink)
                .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading).advisorCard(radius: 14)
        }
    }

    private var completedHistoryCount: Int {
        turns.filter { !$0.awaitingRemote && !($0.remoteReply ?? $0.localAnswer).isEmpty }.count
    }

    private func historyTurns(before retryTurnID: UUID?) -> [AdvisorHistoryTurn] {
        guard includeHistory else { return [] }
        let eligible: [Turn]
        if let retryTurnID, let idx = turns.firstIndex(where: { $0.id == retryTurnID }) {
            eligible = Array(turns[..<idx])
        } else {
            eligible = turns
        }
        return eligible
            .filter { !$0.awaitingRemote }
            .compactMap { turn -> AdvisorHistoryTurn? in
                let answer = (turn.remoteReply ?? turn.localAnswer).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !answer.isEmpty else { return nil }
                return AdvisorHistoryTurn(question: turn.question, answer: answer)
            }
            .suffix(AdvisorCodec.maxHistoryTurns)
            .map { $0 }
    }

    private func submitDraft() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !store.advisor.loading else { return }
        isInputFocused = false
        if !willSendRemotely { inputText = "" }
        submit(String(trimmed.prefix(AdvisorCodec.maxQuestionLength)), scope: scope, clearDraft: willSendRemotely)
    }

    private func submit(_ question: String, scope: AdvisorScope, clearDraft: Bool) {
        let clean = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        notice = nil
        if willSendRemotely {
            openPreview(question: clean, scope: scope, retryTurnID: nil, clearDraft: clearDraft)
            return
        }
        let summary = store.summary(scope: scope)
        turns.append(
            Turn(
                dayLabel: store.day.label,
                question: clean,
                scope: scope,
                summary: summary,
                localAnswer: localAnswer(for: clean, scope: scope, summary: summary)
            )
        )
    }

    private func openPreview(question: String, scope: AdvisorScope, retryTurnID: UUID?, clearDraft: Bool) {
        guard canUseRemote, !store.advisor.loading else { return }
        let summary = store.summary(scope: scope)
        let history = historyTurns(before: retryTurnID)
        pendingDispatch = DispatchPreview(
            revision: store.revision,
            dayLabel: store.day.label,
            question: question,
            scope: scope,
            summary: summary,
            history: history,
            retryTurnID: retryTurnID,
            clearDraft: clearDraft
        )
    }

    private func confirmDispatch(_ preview: DispatchPreview) {
        pendingDispatch = nil
        let retryValid = preview.retryTurnID.map { id in turns.contains { $0.id == id } } ?? true
        guard canUseRemote, !store.advisor.loading, retryValid,
              preview.revision == store.revision, store.day.label == preview.dayLabel,
              store.summary(scope: preview.scope) == preview.summary else {
            notice = "睡眠数据或设置已变更，旧预览已失效，未发送任何请求。"
            return
        }
        if preview.clearDraft { inputText = "" }
        if let retryID = preview.retryTurnID, let idx = turns.firstIndex(where: { $0.id == retryID }) {
            turns[idx].summary = preview.summary
            turns[idx].historyCount = preview.history.count
            turns[idx].remoteReply = nil
            turns[idx].remoteError = nil
            turns[idx].awaitingRemote = true
            pendingTurnID = retryID
        } else {
            let turn = Turn(
                dayLabel: preview.dayLabel,
                question: preview.question,
                scope: preview.scope,
                summary: preview.summary,
                historyCount: preview.history.count,
                localAnswer: localAnswer(for: preview.question, scope: preview.scope, summary: preview.summary),
                awaitingRemote: true
            )
            turns.append(turn)
            pendingTurnID = turn.id
        }
        store.advisor.send(question: preview.question, summary: preview.summary, history: preview.history)
        syncAdvisor()
    }

    private func handlePendingTrigger() {
        syncRevision()
        guard let trigger = store.consumeAdvisorTrigger() else { return }
        scope = trigger.scope
        notice = nil
        if canUseRemote {
            preferRemote = true
            if trigger.autoPreview && !store.advisor.loading {
                if trigger.fromSheet {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(380))
                        guard canUseRemote, !store.advisor.loading, store.tab == 2 else { return }
                        openPreview(question: trigger.question, scope: trigger.scope, retryTurnID: nil, clearDraft: false)
                    }
                } else {
                    openPreview(question: trigger.question, scope: trigger.scope, retryTurnID: nil, clearDraft: false)
                }
            } else {
                inputText = trigger.question
            }
        } else {
            submit(trigger.question, scope: trigger.scope, clearDraft: false)
        }
    }

    private func syncRevision() {
        if let last = lastRevision, last != store.revision { resetSession() }
        lastRevision = store.revision
    }

    private func resetSession() {
        turns.removeAll()
        pendingTurnID = nil
        pendingDispatch = nil
        inputText = ""
        notice = nil
        isInputFocused = false
        store.advisor.clear()
    }

    private func syncAdvisor() {
        guard let id = pendingTurnID, let idx = turns.firstIndex(where: { $0.id == id }) else { return }
        if let reply = store.advisor.reply, !reply.isEmpty {
            turns[idx].remoteReply = reply
            turns[idx].remoteError = nil
        } else if let error = store.advisor.error, !error.isEmpty {
            turns[idx].remoteError = error
        } else if store.advisor.loading {
            return
        }
        turns[idx].awaitingRemote = false
        pendingTurnID = nil
    }

    private func localAnswer(for question: String, scope: AdvisorScope, summary: String) -> String {
        var lines = [summary]
        if scope == .night {
            let day = store.day
            if !day.tip.isEmpty {
                lines.append("本地提示：\(day.tip)")
            }
        } else {
            let sliceCount = min(scope.windowDays, min(store.index + 1, store.days.count))
            let slice = store.days.isEmpty ? [] : Array(store.days.prefix(min(store.index + 1, store.days.count)).suffix(sliceCount))
            let nights = slice.compactMap(\.night)
            if let avg = SleepAnalysis.mean(nights.map(\.minutes)) {
                let delta = avg - store.goal
                lines.append(
                    delta == 0
                    ? "本地结论：该时段平均时长与个人目标基本一致。"
                    : "本地结论：该时段平均时长较个人目标\(delta > 0 ? "多" : "少") \(duration(abs(delta)))。"
                )
            }
        }
        return lines.joined(separator: "\n")
    }
}

private extension View {
    func advisorCard(radius: CGFloat = 20) -> some View {
        padding(14)
            .background(SleepTheme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(SleepTheme.line, lineWidth: 0.5))
    }
}
