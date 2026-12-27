import SwiftUI
import UIKit

// MARK: - 独立设置 Sheet（含导航与关闭）

struct SleepSettingsView: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var updateTask: Task<Void, Never>?
    @State private var keyInput = ""
    @State private var keyFeedback: KeyFeedback?
    @State private var showDeleteKeyAlert = false
    @State private var showImportSheet = false
    @State private var showClearImportedAlert = false

    private struct KeyFeedback {
        let message: String
        let isError: Bool
    }

    var body: some View {
        @Bindable var store = store
        @Bindable var advisor = store.advisor

        let goalSliderBinding = Binding<Double>(
            get: { Double(min(600, max(360, store.goal))) },
            set: { newValue in
                let clamped = min(600, max(360, Int(newValue.rounded())))
                if clamped != store.goal {
                    store.setGoal(clamped)
                }
            }
        )

        NavigationStack {
            Form {
                if let warning = store.storageWarning {
                    Text(warning).foregroundStyle(.secondary)
                }
                // 1. 夜间睡眠目标（360...600 分钟）
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline) {
                            Text("每晚目标时长")
                                .font(.body)
                            Spacer()
                            Text(duration(store.goal))
                                .font(.title3.bold())
                                .foregroundStyle(SleepTheme.accent)
                                .monospacedDigit()
                        }

                        Slider(value: goalSliderBinding, in: 360...600, step: 15)
                            .tint(SleepTheme.accent)
                            .accessibilityLabel("夜间睡眠目标时长")
                            .accessibilityValue(duration(store.goal))

                        HStack {
                            Text("6 小时")
                            Spacer()
                            Text("8 小时")
                            Spacer()
                            Text("10 小时")
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                        Stepper("微调（每次 15 分钟）") {
                            store.setGoal(min(600, store.goal + 15))
                        } onDecrement: {
                            store.setGoal(max(360, store.goal - 15))
                        }
                        .font(.subheadline)
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("睡眠目标")
                } footer: {
                    Text("修改目标后仅重新计算评分与今晚建议，不会改动实际睡眠时长；零星小睡不抵扣夜间目标。")
                }

                // 2. Apple 健康连接与数据源说明
                Section {
                    HStack {
                        Label("当前数据源", systemImage: store.isDemo ? "sparkles.rectangle.stack" : "heart.text.square")
                        Spacer()
                        Text(sourceStatusText)
                            .foregroundStyle(.secondary)
                    }

                    if let message = store.message, !message.isEmpty {
                        Text(message)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        store.connect()
                    } label: {
                        HStack {
                            Label(
                                store.connected ? "重新读取 Apple 健康" : "连接 Apple 健康",
                                systemImage: store.connected ? "arrow.clockwise" : "heart.fill"
                            )
                            .foregroundStyle(SleepTheme.accent)

                            Spacer()

                            if store.isLoading {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                    }
                    .disabled(store.isLoading || store.isDemo)

                    HealthPermissionLinks(compact: false)

                    if !store.isDemo {
                        Button {
                            showImportSheet = true
                        } label: {
                            HStack {
                                Label("快捷指令 / 文件导入睡眠", systemImage: "square.and.arrow.down.on.square")
                                    .foregroundStyle(SleepTheme.accent)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let archive = store.importedArchive, !archive.records.isEmpty {
                            HStack {
                                Text("本地导入记录")
                                Spacer()
                                Text("共 \(archive.records.count) 段")
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                            .font(.footnote)

                            Button(role: .destructive) {
                                showClearImportedAlert = true
                            } label: {
                                Label("清除已导入睡眠数据", systemImage: "trash")
                            }
                        }
                    }
                } header: {
                    Text("Apple 健康与导入")
                } footer: {
                    if store.isDemo {
                        Text("演示模式不请求健康权限。")
                    } else {
                        Text("免费侧载若无法直接授权健康，可用「快捷指令 / 文件导入睡眠」定时同步最近 90 天真实记录，全本地处理。")
                    }
                }

                // 3. 可选 DeepSeek 睡眠解读与 Keychain 密钥管理
                Section {
                    Toggle(isOn: $advisor.enabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("启用 DeepSeek 睡眠解读")
                            Text("开启状态仅本机保存，每次发送前仍需完整预览并手动确认")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(SleepTheme.accent)
                    .disabled(store.isDemo)

                    Toggle(isOn: $advisor.includeClock) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("摘要附带入睡/醒来钟点")
                            Text("用于分析作息规律与波动；逐分钟时间线永不发送")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .tint(SleepTheme.accent)
                    .disabled(store.isDemo)

                    if store.isDemo {
                        Label("模拟模式下仅运行本地总结，不会外发请求。", systemImage: "info.circle")
                            .font(.footnote)
                            .foregroundStyle(SleepTheme.warm)
                    } else if advisor.enabled && !advisor.hasKey {
                        Label("请先在下方保存 API 密钥，之后才可确认发送。", systemImage: "key")
                            .font(.footnote)
                            .foregroundStyle(SleepTheme.warm)
                    }

                    HStack {
                        Text("密钥状态")
                        Spacer()
                        Text(advisor.hasKey ? "已保存在系统钥匙串" : "未配置")
                            .foregroundStyle(advisor.hasKey ? SleepTheme.accent : .secondary)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        SecureField(
                            advisor.hasKey ? "输入新 API 密钥以替换" : "输入 DeepSeek API 密钥",
                            text: $keyInput
                        )
                        .disabled(store.isDemo)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .onSubmit {
                            saveKey()
                        }

                        HStack(spacing: 10) {
                            Button {
                                saveKey()
                            } label: {
                                Text(advisor.hasKey ? "替换密钥" : "保存密钥")
                                    .font(.subheadline.weight(.semibold))
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(SleepTheme.accent)
                            .disabled(store.isDemo || keyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                            if advisor.hasKey {
                                Button(role: .destructive) {
                                    showDeleteKeyAlert = true
                                } label: {
                                    Text("删除密钥")
                                        .font(.subheadline.weight(.semibold))
                                }
                                .buttonStyle(.bordered)
                            }
                        }

                        if let feedback = keyFeedback {
                            Label(
                                feedback.message,
                                systemImage: feedback.isError ? "exclamationmark.circle" : "checkmark.circle"
                            )
                            .font(.caption)
                            .foregroundStyle(feedback.isError ? SleepTheme.warm : SleepTheme.accent)
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.vertical, 4)
                } header: {
                    Text("可选 AI 解读与密钥")
                } footer: {
                    Text("密钥仅加密保存在本机系统钥匙串（Keychain），不写入日志也不上传同步。原始健康样本、设备标识与精确时间线不会发送给外部模型。")
                }

                UpdateSection(isDemo: store.isDemo, checkTask: $updateTask)

                // 外观、隐私与说明
                Section {
                    HStack {
                        Text("外观")
                        Spacer()
                        Text("跟随系统")
                            .foregroundStyle(.secondary)
                    }

                    HStack {
                        Text("本地离线能力")
                        Spacer()
                        Text("睡眠统计、趋势与小睡均本地计算")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                } header: {
                    Text("隐私与说明")
                } footer: {
                    Text("分析结果仅用于帮助你观察个人睡眠规律与变化趋势，不构成医疗诊断或治疗建议。")
                }
            }
            .onDisappear {
                updateTask?.cancel()
                updateTask = nil
            }
            .scrollContentBackground(.hidden)
            .background(SleepTheme.background.ignoresSafeArea())
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .alert("删除已保存的密钥？", isPresented: $showDeleteKeyAlert) {
                Button("取消", role: .cancel) {}
                Button("删除", role: .destructive) {
                    deleteKey()
                }
            } message: {
                Text("删除后将从系统钥匙串移除该密钥，你仍可随时使用本地睡眠分析。")
            }
            .alert("清除已导入的睡眠数据？", isPresented: $showClearImportedAlert) {
                Button("取消", role: .cancel) {}
                Button("清除", role: .destructive) {
                    store.clearImportedData()
                }
            } message: {
                Text("仅删除眠记本机保存的导入记录，不会改动 Apple 健康中的原始数据。")
            }
            .sheet(isPresented: $showImportSheet) {
                SleepImportSheet()
                    .presentationDragIndicator(.visible)
                    .presentationCornerRadius(28)
                    .presentationBackground(SleepTheme.background)
            }
        }
    }

    private var sourceStatusText: String {
        if store.isDemo {
            return "模拟数据"
        }
        if store.connected {
            return "Apple 健康（只读）"
        }
        if let archive = store.importedArchive, !archive.records.isEmpty {
            return "本地导入（\(archive.sourceName)）"
        }
        return "未连接"
    }

    private func saveKey() {
        let trimmed = keyInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        defer { keyInput = "" }
        do {
            try store.advisor.saveKey(trimmed)
            keyFeedback = KeyFeedback(message: "密钥已保存至系统钥匙串。", isError: false)
        } catch {
            keyFeedback = KeyFeedback(message: "保存失败：\(error.localizedDescription)", isError: true)
        }
    }

    private func deleteKey() {
        do {
            try store.advisor.deleteKey()
            keyInput = ""
            keyFeedback = KeyFeedback(message: "已从系统钥匙串删除密钥。", isError: false)
        } catch {
            keyFeedback = KeyFeedback(message: "删除失败：\(error.localizedDescription)", isError: true)
        }
    }
}

// The supported Settings URL opens our app page. Sleep access can also be
// managed from the user's profile in Health if iOS omits it from that page.
private struct HealthPermissionLinks: View {
    let compact: Bool
    @Environment(SleepStore.self) private var store
    @State private var showManualSteps = false

    static let instructions = "在「健康」中点「摘要」右上角头像，在「隐私」下点「App」→「眠记」，打开「睡眠」。"
    static let missingApp = "请先在眠记点「连接健康」。如果一直没有授权弹窗，重签后的应用可能缺少 HealthKit 权限，系统设置无法补上这项能力。"

    var body: some View {
        if !store.isDemo {
            VStack(alignment: .leading, spacing: 0) {
                if compact {
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 12) { actions }.fixedSize(horizontal: true, vertical: false)
                        VStack(alignment: .leading, spacing: 4) { actions }
                    }
                    .font(.subheadline.weight(.medium))
                } else {
                    actions
                }
            }
            .tint(SleepTheme.accent)
            .disabled(store.isLoading)
            .alert("无法打开页面", isPresented: $showManualSteps) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(Self.instructions)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Button {
            open("x-apple-health://")
        } label: {
            Label("打开健康", systemImage: "heart.fill")
                .padding(.horizontal, compact ? 12 : 0)
                .frame(maxWidth: compact ? nil : .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .background(compact ? SleepTheme.accent.opacity(0.14) : Color.clear, in: Capsule())
                .foregroundStyle(SleepTheme.accent)
        }
        .buttonStyle(.borderless)
        .accessibilityHint(Self.instructions)
        if !compact { Divider() }
        Button {
            open(UIApplication.openSettingsURLString)
        } label: {
            Label("打开系统设置", systemImage: "gearshape")
                .padding(.horizontal, compact ? 12 : 0)
                .frame(maxWidth: compact ? nil : .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
                .background(compact ? SleepTheme.accent.opacity(0.08) : Color.clear, in: Capsule())
        }
        .buttonStyle(.borderless)
        .accessibilityHint("前往眠记的系统设置页")
    }

    private func open(_ location: String) {
        guard !store.isDemo, !store.isLoading, let url = URL(string: location) else { return }
        Task { @MainActor in
            if await UIApplication.shared.open(url) {
                store.prepareForPermissionReview()
            } else {
                showManualSteps = true
            }
        }
    }
}

// MARK: - 首页紧凑连接引导卡

struct ConnectionView: View {
    @Environment(SleepStore.self) private var store
    @State private var showHelp = false

    private var titleText: String {
        if store.isLoading {
            return "正在读取睡眠记录"
        }
        if store.isDemo {
            return "当前为模拟数据"
        }
        return store.connected ? "Apple 健康" : "连接 Apple 健康"
    }

    private var subtitleText: String {
        if let message = store.message, !message.isEmpty {
            return message
        }
        if store.isDemo {
            return "授权后只读睡眠记录，在设备本地计算。"
        }
        if store.connected {
            return "只读睡眠记录，本地处理不上传。"
        }
        return "首次使用请点「连接健康」，在弹窗中打开「睡眠」并允许读取。"
    }

    private var actionTitle: String {
        if store.isLoading {
            return "读取中"
        }
        if store.isDemo || !store.connected {
            return "连接健康"
        }
        return "重试读取"
    }

    var body: some View {
        @Bindable var store = store

        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: store.connected && !store.isDemo ? "heart.text.square.fill" : "heart.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(store.connected && !store.isDemo ? SleepTheme.accent : SleepTheme.warm)
                    .frame(width: 34, height: 34)
                    .background(
                        (store.connected && !store.isDemo ? SleepTheme.accent : SleepTheme.warm).opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(titleText)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)

                    Text(subtitleText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 6)

                Button {
                    store.connect()
                } label: {
                    HStack(spacing: 5) {
                        if store.isLoading {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(store.connected && !store.isDemo ? SleepTheme.accent : .white)
                        }
                        Text(actionTitle)
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(store.connected && !store.isDemo ? SleepTheme.accent : .white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(
                        store.connected && !store.isDemo
                        ? SleepTheme.accent.opacity(0.12)
                        : SleepTheme.accent,
                        in: Capsule()
                    )
                }
                .buttonStyle(.plain)
                .disabled(store.isLoading)
            }

            if !store.isDemo && !store.isLoading {
                Button {
                    store.sheet = .importSleep
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.down.on.square")
                            .font(.subheadline.weight(.semibold))
                        Text("快捷指令 / 文件导入（免费签名可用）")
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .background(SleepTheme.accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                HealthPermissionLinks(compact: true)
                if store.message != nil {
                    Text(HealthPermissionLinks.instructions)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if !store.connected || store.isDemo || (store.message?.isEmpty == false) {
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showHelp.toggle()
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "questionmark.circle")
                        Text("找不到眠记或睡眠开关？")
                        Spacer(minLength: 0)
                        Image(systemName: showHelp ? "chevron.up" : "chevron.down")
                    }
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)

                if showHelp {
                    Text(HealthPermissionLinks.missingApp + " 没有记录也可能是所选时间内没有睡眠数据。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            SleepTheme.background.opacity(0.75),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                        )
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SleepTheme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }
}

// MARK: - 详情与小睡底部嵌入的调整睡眠分类卡

struct ClassificationView: View {
    @Environment(SleepStore.self) private var store

    var body: some View {
        @Bindable var store = store

        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 8) {
                Label("调整睡眠分类", systemImage: "slider.horizontal.3")
                    .font(.headline)
                    .foregroundStyle(.primary)

                Spacer()

                Text(store.isDemo ? "模拟只读" : "共 \(store.sessions.count) 段")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(store.isDemo ? .secondary : SleepTheme.accent)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        (store.isDemo ? Color.secondary : SleepTheme.accent).opacity(0.12),
                        in: Capsule()
                    )
            }

            Text(
                store.isDemo
                ? "当前为模拟演示数据，已禁用手动纠偏。连接 Apple 健康后可将任意时段改为主睡眠、零星小睡或恢复自动归类。"
                : "遇到夜班、白天长睡或歧义时段时，可手动调整归类并重算当晚统计；零星小睡不计入夜间时长、趋势与评分。"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            if store.sessions.isEmpty {
                Text("当天暂无可调整归类的睡眠记录段。")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        SleepTheme.background.opacity(0.75),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
            } else {
                VStack(spacing: 10) {
                    ForEach(store.sessions) { session in
                        sessionRow(session)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(SleepTheme.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private func sessionRow(_ session: SleepSession) -> some View {
        let effectiveKind = session.override ?? session.kind
        let hasOverride = session.override != nil

        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .center, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(clock(session.start)) – \(clock(session.end))")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .monospacedDigit()

                    Text(duration(session.minutes))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    if hasOverride {
                        Text("已手动修正")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    Text(kindLabel(effectiveKind))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(kindColor(effectiveKind))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(kindColor(effectiveKind).opacity(0.14), in: Capsule())
                }
            }

            HStack(spacing: 8) {
                classifyButton(
                    title: "主睡眠",
                    selected: isKind(effectiveKind, matching: .main),
                    tint: SleepTheme.accent
                ) {
                    guard !store.isDemo else { return }
                    store.classify(session, as: .main)
                }

                classifyButton(
                    title: "零星小睡",
                    selected: isKind(effectiveKind, matching: .nap),
                    tint: SleepTheme.warm
                ) {
                    guard !store.isDemo else { return }
                    store.classify(session, as: .nap)
                }

                Button {
                    guard !store.isDemo else { return }
                    store.classify(session, as: nil)
                } label: {
                    Text("恢复自动")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(hasOverride && !store.isDemo ? .primary : .secondary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            SleepTheme.card,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                        )
                }
                .buttonStyle(.plain)
                .disabled(store.isDemo || !hasOverride)
                .opacity(store.isDemo || !hasOverride ? 0.45 : 1)
            }
        }
        .padding(12)
        .background(
            SleepTheme.background.opacity(0.72),
            in: RoundedRectangle(cornerRadius: 16, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(
                    isKind(effectiveKind, matching: .ambiguous)
                    ? SleepTheme.warm.opacity(0.35)
                    : Color.primary.opacity(0.06),
                    lineWidth: isKind(effectiveKind, matching: .ambiguous) ? 1 : 0.5
                )
        )
    }

    private func classifyButton(
        title: String,
        selected: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(selected ? Color.white : Color.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .background(
                    selected ? tint : SleepTheme.card,
                    in: RoundedRectangle(cornerRadius: 10, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(
                            selected ? tint : Color.primary.opacity(0.1),
                            lineWidth: 0.5
                        )
                )
        }
        .buttonStyle(.plain)
        .disabled(store.isDemo)
        .opacity(store.isDemo ? 0.48 : 1)
    }

    private func kindLabel(_ kind: SleepKind) -> String {
        switch kind {
        case .main:
            return "主睡眠"
        case .nap:
            return "零星小睡"
        case .ambiguous:
            return "待确认"
        }
    }

    private func kindColor(_ kind: SleepKind) -> Color {
        switch kind {
        case .main:
            return SleepTheme.accent
        case .nap:
            return SleepTheme.warm
        case .ambiguous:
            return SleepTheme.warm
        }
    }

    private func isKind(_ lhs: SleepKind, matching rhs: SleepKind) -> Bool {
        switch (lhs, rhs) {
        case (.main, .main), (.nap, .nap), (.ambiguous, .ambiguous):
            return true
        default:
            return false
        }
    }
}
