import SwiftUI

struct AdvisorView: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.colorScheme) private var colorScheme

    @State private var recent = false
    @State private var preferRemote = false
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
        let recent: Bool
        var summary: String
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
        let recent: Bool
        let summary: String
        let retryTurnID: UUID?
        let clearDraft: Bool
    }

    private var canUseRemote: Bool { !store.isDemo && store.advisor.enabled && store.advisor.hasKey }
    private var willSendRemotely: Bool { canUseRemote && preferRemote }
    private var accentInk: Color { colorScheme == .dark ? SleepTheme.background : .white }
    private var recentDays: Int { min(7, min(store.index + 1, store.days.count)) }
    private var canSubmit: Bool { !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !store.advisor.loading }
    private var badge: String { store.isDemo ? "仅本机·模拟" : (canUseRemote ? (preferRemote ? "直连·需确认" : "本机/可直连") : "仅本机") }
    private var presets: [String] {
        recent
            ? ["总结近期睡眠变化", "近期均值和目标差距大吗？", "近期阶段与清醒记录如何？"]
            : ["解读这晚的睡眠情况", "这晚的阶段与清醒记录如何？", "结合这晚记录，作息有什么建议？"]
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
                        ForEach(turns) { turnCard($0) }
                        presetStrip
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
        .onAppear(perform: syncRevision)
        .onChange(of: store.revision) { _, _ in syncRevision() }
        .onChange(of: canUseRemote) { _, ok in if !ok { preferRemote = false; pendingDispatch = nil } }
        .onChange(of: store.advisor.loading) { _, _ in syncAdvisor() }
        .onChange(of: store.advisor.reply) { _, _ in syncAdvisor() }
        .onChange(of: store.advisor.error) { _, _ in syncAdvisor() }
        .sheet(item: $pendingDispatch) { preview in
            confirmationSheet(preview).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        }
    }

    private var controlsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(recent ? "截至 \(store.day.label) · 近 \(recentDays) 天" : store.day.label, systemImage: "calendar")
                    .font(.caption.weight(.semibold)).foregroundStyle(SleepTheme.ink)
                Spacer(minLength: 4)
                if !recent {
                    Text(store.day.night.map { "主睡眠 \(duration($0.minutes))" } ?? "当晚无夜间记录")
                        .font(.caption).monospacedDigit().foregroundStyle(SleepTheme.muted)
                }
            }
            Picker("分析范围", selection: $recent) { Text("单晚解读").tag(false); Text("近期变化").tag(true) }
                .pickerStyle(.segmented)
            if canUseRemote {
                Toggle("DeepSeek 直连（每次确认）", isOn: $preferRemote)
                    .font(.footnote.weight(.medium)).foregroundStyle(SleepTheme.ink).tint(SleepTheme.accent)
            } else {
                HStack(spacing: 8) {
                    Text(store.isDemo ? "模拟模式仅本机分析，不联网。" : "默认仅本机分析，断网可用；密钥与开关在设置。")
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
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.summary(recent: recent))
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
                Label("本地依据与最少摘要", systemImage: "checklist").font(.subheadline.weight(.semibold)).foregroundStyle(SleepTheme.ink)
            }
            .tint(SleepTheme.accent)
        }
        .advisorCard()
    }

    private func turnCard(_ turn: Turn) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .trailing, spacing: 3) {
                Text(turn.recent ? "近期 · 截至 \(turn.dayLabel)" : "单晚 · \(turn.dayLabel)")
                    .font(.caption2).foregroundStyle(SleepTheme.muted)
                Text(turn.question).font(.subheadline).foregroundStyle(accentInk)
                    .padding(.horizontal, 13).padding(.vertical, 9)
                    .background(SleepTheme.accent, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
            .frame(maxWidth: .infinity, alignment: .trailing)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Label(turn.remoteReply != nil ? "DeepSeek 解读" : (store.isDemo ? "本机模拟解读" : "本机统计解读"),
                          systemImage: turn.remoteReply != nil ? "sparkles" : "cpu")
                        .font(.caption.weight(.semibold)).foregroundStyle(SleepTheme.accent)
                    Spacer(minLength: 0)
                    if turn.awaitingRemote {
                        ProgressView().controlSize(.mini)
                        Button("取消等待") { store.advisor.cancel() }
                            .font(.caption2.weight(.semibold)).foregroundStyle(SleepTheme.muted).buttonStyle(.plain)
                    }
                }
                Text(turn.remoteReply ?? turn.localAnswer).font(.subheadline).foregroundStyle(SleepTheme.ink).textSelection(.enabled)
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
                            openPreview(question: turn.question, recent: turn.recent, retryTurnID: turn.id, clearDraft: false)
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
                    Button(question) { submit(question, clearDraft: false) }
                        .font(.caption.weight(.medium)).foregroundStyle(SleepTheme.ink)
                        .padding(.horizontal, 12).padding(.vertical, 8).background(SleepTheme.soft, in: Capsule())
                        .buttonStyle(.plain).disabled(store.advisor.loading)
                }
                if !turns.isEmpty {
                    Button("清空") { resetSession() }
                        .font(.caption.weight(.medium)).foregroundStyle(SleepTheme.muted)
                        .padding(.horizontal, 12).padding(.vertical, 8).background(SleepTheme.card, in: Capsule())
                        .overlay(Capsule().strokeBorder(SleepTheme.line, lineWidth: 0.5)).buttonStyle(.plain)
                }
            }
        }
    }

    private var composerBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                TextField(turns.isEmpty ? "输入睡眠问题…" : "继续追问…", text: $inputText)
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
            Text(willSendRemotely ? "外发前逐次完整预览问题与最少摘要，确认才发送；不作医学诊断。" : "默认仅本机统计解读，断网可用；仅供参考，不作医学诊断。")
                .font(.caption2).foregroundStyle(SleepTheme.muted)
        }
        .padding(.horizontal, 16).padding(.vertical, 8)
        .background(SleepTheme.background.opacity(0.96)).overlay(alignment: .top) { Divider() }
    }

    private func confirmationSheet(_ preview: DispatchPreview) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Label("仅发送下方完整展示的问题与最少摘要；原始样本、设备标识与精确时间线不发送，取消不发起请求。", systemImage: "lock.shield")
                        .font(.footnote).foregroundStyle(SleepTheme.muted).fixedSize(horizontal: false, vertical: true)
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(SleepTheme.soft, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    previewField("将发送的问题", preview.question)
                    previewField(preview.recent ? "将发送的近期最少摘要（截至 \(preview.dayLabel)）" : "将发送的单晚最少摘要（\(preview.dayLabel)）", preview.summary)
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

    private func submitDraft() {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !store.advisor.loading else { return }
        isInputFocused = false
        if !willSendRemotely { inputText = "" }
        submit(String(trimmed.prefix(AdvisorCodec.maxQuestionLength)), clearDraft: willSendRemotely)
    }

    private func submit(_ question: String, clearDraft: Bool) {
        let clean = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        notice = nil
        if willSendRemotely { openPreview(question: clean, recent: recent, retryTurnID: nil, clearDraft: clearDraft); return }
        turns.append(Turn(dayLabel: store.day.label, question: clean, recent: recent,
                          summary: store.summary(recent: recent), localAnswer: localAnswer(for: clean, recent: recent)))
    }

    private func openPreview(question: String, recent: Bool, retryTurnID: UUID?, clearDraft: Bool) {
        guard canUseRemote, !store.advisor.loading else { return }
        pendingDispatch = DispatchPreview(revision: store.revision, dayLabel: store.day.label, question: question,
                                          recent: recent, summary: store.summary(recent: recent), retryTurnID: retryTurnID, clearDraft: clearDraft)
    }

    private func confirmDispatch(_ preview: DispatchPreview) {
        pendingDispatch = nil
        let retryValid = preview.retryTurnID.map { id in turns.contains { $0.id == id } } ?? true
        guard canUseRemote, !store.advisor.loading, retryValid,
              preview.revision == store.revision, store.day.label == preview.dayLabel,
              store.summary(recent: preview.recent) == preview.summary else {
            notice = "睡眠数据或设置已变更，旧预览已失效，未发送任何请求。"
            return
        }
        if preview.clearDraft { inputText = "" }
        if let retryID = preview.retryTurnID, let idx = turns.firstIndex(where: { $0.id == retryID }) {
            turns[idx].summary = preview.summary; turns[idx].remoteReply = nil; turns[idx].remoteError = nil; turns[idx].awaitingRemote = true
            pendingTurnID = retryID
        } else {
            let turn = Turn(dayLabel: preview.dayLabel, question: preview.question, recent: preview.recent,
                            summary: preview.summary, localAnswer: localAnswer(for: preview.question, recent: preview.recent), awaitingRemote: true)
            turns.append(turn)
            pendingTurnID = turn.id
        }
        store.advisor.send(question: preview.question, summary: preview.summary)
        syncAdvisor()
    }

    private func syncRevision() {
        if let last = lastRevision, last != store.revision { resetSession() }
        lastRevision = store.revision
    }

    private func resetSession() {
        turns.removeAll(); pendingTurnID = nil; pendingDispatch = nil; inputText = ""; notice = nil; isInputFocused = false
        store.advisor.clear()
    }

    private func syncAdvisor() {
        guard let id = pendingTurnID, let idx = turns.firstIndex(where: { $0.id == id }) else { return }
        if let reply = store.advisor.reply, !reply.isEmpty { turns[idx].remoteReply = reply; turns[idx].remoteError = nil }
        else if let error = store.advisor.error, !error.isEmpty { turns[idx].remoteError = error }
        else if store.advisor.loading { return }
        turns[idx].awaitingRemote = false
        pendingTurnID = nil
    }

    private func localAnswer(for question: String, recent: Bool) -> String {
        var lines = [store.summary(recent: recent)]
        let asksStage = ["阶段", "深睡", "快速眼动", "REM"].contains { question.contains($0) }
        let asksAwake = ["清醒", "醒", "效率"].contains { question.contains($0) }
        if recent {
            let slice = store.days.isEmpty ? [] : Array(store.days.prefix(min(store.index + 1, store.days.count)).suffix(7))
            let nights = slice.compactMap(\.night)
            guard !nights.isEmpty else { return (lines + ["缺失日期不计作 0 分钟，也不会拉低均值。"]).joined(separator: "\n") }
            if slice.count > nights.count { lines.append("另有 \(slice.count - nights.count) 晚缺测，未计入均值。") }
            if nights.count >= 2, let lo = nights.map(\.minutes).min(), let hi = nights.map(\.minutes).max() { lines.append("有效夜间时长范围 \(duration(lo))–\(duration(hi))。") }
            if asksStage {
                let deep = nights.compactMap { $0.segments.contains { $0.stage == .deep } ? $0.minutes(in: .deep) : nil }
                let rem = nights.compactMap { $0.segments.contains { $0.stage == .rem } ? $0.minutes(in: .rem) : nil }
                let parts = [SleepAnalysis.mean(deep).map { "深睡均值 \(duration($0))（\(deep.count) 晚）" },
                             SleepAnalysis.mean(rem).map { "快速眼动均值 \(duration($0))（\(rem.count) 晚）" }].compactMap { $0 }
                lines.append(parts.isEmpty ? "近期缺少睡眠阶段细分记录，不按 0 估算各阶段。" : parts.joined(separator: "，") + "；缺少阶段的日期未计入。")
            }
            if asksAwake {
                let awake = nights.compactMap { $0.wakes > 0 ? $0.minutes(in: .awake) : nil }
                lines.append(SleepAnalysis.mean(awake).map { "含清醒记录 \(awake.count) 晚均值 \(duration($0))；未记录清醒的日期未计入。" } ?? "近期未记录夜间清醒片段，不按 0 估算夜醒。")
            }
            if !asksStage && !asksAwake, let avg = SleepAnalysis.mean(nights.map(\.minutes)) {
                let delta = avg - store.goal
                lines.append(delta == 0 ? "近期均值与目标一致。" : "较个人目标平均\(delta > 0 ? "多" : "少") \(duration(abs(delta)))。")
            }
            let napDays = slice.filter { !$0.naps.isEmpty }.count
            if napDays > 0 { lines.append("其中 \(napDays) 天含零星小睡，均未计入夜间时长与均值。") }
            return lines.joined(separator: "\n")
        }
        let day = store.day
        guard let night = day.night else {
            lines.append("这晚不计入平均时长与评分。")
            if !day.naps.isEmpty { lines.append("当天另有 \(day.naps.count) 次零星小睡，共 \(duration(day.napMinutes))，单独统计。") }
            return lines.joined(separator: "\n")
        }
        lines.append("记录时段 \(clock(night.start))–\(clock(night.end))。")
        if asksStage {
            let stages: [SleepStage] = [.deep, .core, .rem].filter { s in night.segments.contains { $0.stage == s } }
            let unspec = night.segments.contains { $0.stage == .unspecified } ? "，未分期 \(duration(night.minutes(in: .unspecified)))" : ""
            lines.append(stages.isEmpty ? "当晚缺少睡眠阶段细分记录，不按 0 估算各阶段。" : "已记录阶段：\(stages.map { "\($0.label) \(duration(night.minutes(in: $0)))" }.joined(separator: "、"))\(unspec)。")
        }
        if asksAwake {
            lines.append(night.wakes > 0 ? "已记录夜间清醒 \(night.wakes) 次，合计 \(duration(night.minutes(in: .awake)))。" : "当晚未记录夜间清醒片段，不据此推定全程无醒来。")
            if let eff = night.efficiency { lines.append("参考效率 \(eff)%。") }
        }
        if night.unknown > 0 { lines.append("存在 \(duration(night.unknown)) 未覆盖间隔，仅统计已记录时段。") }
        if !day.tip.isEmpty { lines.append("本地提示：\(day.tip)") }
        if !day.naps.isEmpty {
            let spans = day.naps.map { "\(clock($0.start))–\(clock($0.end))（\(duration($0.minutes))）" }.joined(separator: "、")
            lines.append("零星小睡 \(duration(day.napMinutes))：\(spans)，未计入夜间时长与评分。")
        } else if question.contains("小睡") || question.contains("午睡") {
            lines.append("当天无零星小睡记录。")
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
