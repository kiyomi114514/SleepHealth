import SwiftUI

@MainActor
struct UpdateSection: View {
    let isDemo: Bool

    @Environment(\.openURL) private var openURL
    @State private var phase: CheckPhase = .idle
    @State private var handoff: HandoffState = .idle
    @Binding var checkTask: Task<Void, Never>?

    var body: some View {
        Section {
            LabeledContent("当前版本") {
                Text(AppUpdates.installed)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            Button(action: startCheck) {
                HStack {
                    Label(checkButtonTitle, systemImage: "arrow.triangle.2.circlepath")
                    Spacer()
                    if isChecking {
                        ProgressView()
                            .controlSize(.small)
                    }
                }
            }
            .disabled(isDemo || isChecking)

            if !isDemo { statusRows }
        } header: {
            Text("应用更新")
        } footer: {
            Text(isDemo ? "模拟模式下已禁用网络检查。" : "仅在点按时查询 GitHub，不发送健康数据。在 SideStore 中确认签名安装。")
        }
        .tint(SleepTheme.accent)
    }

    @ViewBuilder
    private var statusRows: some View {
        switch phase {
        case .idle:
            EmptyView()

        case .result(.current):
            Label("暂未发现更高的正式版本", systemImage: "checkmark.circle")
                .font(.footnote)
                .foregroundStyle(.secondary)

        case .result(.limited):
            VStack(alignment: .leading, spacing: 6) {
                Text("GitHub 暂时限制了访问，请稍后重试。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                releasesLink
            }
            .padding(.vertical, 2)

        case .result(.unavailable):
            VStack(alignment: .leading, spacing: 6) {
                Text("暂无可读取的正式版本，稍后可以重新检查。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                releasesLink
            }
            .padding(.vertical, 2)

        case .result(.missingPackage(let version)):
            VStack(alignment: .leading, spacing: 6) {
                Text("检测到 \(version)，但暂未找到对应安装包，请前往发布页查看。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                releasesLink
            }
            .padding(.vertical, 2)

        case .result(.newVersion(let version, let installURL)):
            LabeledContent("发现新版本") {
                Text(version)
                    .fontWeight(.medium)
                    .monospacedDigit()
                    .foregroundStyle(SleepTheme.accent)
            }

            Button {
                openInSideStore(installURL)
            } label: {
                Label("用 SideStore 更新", systemImage: "arrow.up.forward.app")
            }

            switch handoff {
            case .idle:
                EmptyView()
            case .opened:
                Text("已交由 SideStore 打开，请在该应用内查看并确认更新。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            case .failed:
                VStack(alignment: .leading, spacing: 6) {
                    Text("无法打开 SideStore，请确认已安装后重试，或通过发布页手动获取。")
                        .font(.footnote)
                        .foregroundStyle(SleepTheme.warm)
                }
                .padding(.vertical, 2)
            }
            releasesLink

        case .failed(let message):
            VStack(alignment: .leading, spacing: 6) {
                Text("无法检查更新。\(message)")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                releasesLink
            }
            .padding(.vertical, 2)
        }
    }

    private var releasesLink: some View {
        Link(destination: AppUpdates.releases) {
            Label("在浏览器打开发布页", systemImage: "safari")
                .font(.footnote)
        }
    }

    private var isChecking: Bool {
        checkTask != nil
    }

    private var checkButtonTitle: String {
        if isChecking { return "正在检查…" }
        if case .idle = phase { return "检查更新" }
        return "重新检查"
    }

    private func startCheck() {
        guard !isDemo, !isChecking else { return }
        phase = .idle
        handoff = .idle
        checkTask = Task { @MainActor in
            do {
                let result = try await AppUpdates.check()
                guard !Task.isCancelled else { return }
                phase = .result(result)
            } catch {
                guard !Task.isCancelled else { return }
                if let urlError = error as? URLError, urlError.code == .notConnectedToInternet {
                    phase = .failed("请连接网络后重试。")
                } else {
                    phase = .failed("请稍后重试，或直接查看发布页。")
                }
            }
            checkTask = nil
        }
    }

    private func openInSideStore(_ url: URL) {
        guard !isDemo else { return }
        openURL(url) { accepted in
            Task { @MainActor in
                guard case .result(.newVersion(_, let active)) = phase, active == url else { return }
                handoff = accepted ? .opened : .failed
            }
        }
    }
}

private extension UpdateSection {
    enum CheckPhase {
        case idle
        case result(UpdateResult)
        case failed(String)
    }

    enum HandoffState {
        case idle
        case opened
        case failed
    }
}
