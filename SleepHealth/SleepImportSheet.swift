import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct SleepImportSheet: View {
    @Environment(SleepStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var showFileImporter = false
    @State private var showClearAlert = false
    @State private var feedback: ImportFeedback?
    @State private var copiedGuide = false

    private struct ImportFeedback {
        let message: String
        let isError: Bool
    }

    private static let allowedTypes: [UTType] = [
        .plainText,
        .commaSeparatedText,
        .json,
        .xml,
        .zip
    ]

    private static let guideClipboardText = """
    眠记 · iPhone「快捷指令」同步睡眠步骤（免费签名可用）
    1. 打开「快捷指令」→ 新建快捷指令，添加「查找健康样本」：
       - 类型选「睡眠」
       - 筛选条件：「开始日期」在最近「95 天」内（日常定时同步可改为 3 天）
    2. 添加「重复每一项」（连接上一步的健康样本），在循环内添加「文本」：
       重复项目(开始日期 · 格式选 ISO 8601)|重复项目(结束日期 · 格式选 ISO 8601)|重复项目(值)
       （用竖线 | 分隔；日期用默认中文格式也可识别）
    3. 循环外添加「合并文本」，分隔符选「换行」，合并「重复结果」。
    4. 传给眠记（二选一）：
       - 方式 A（推荐，可后台定时运行）：添加眠记动作「导入睡眠数据到眠记」，传入「合并后的文本」。
       - 方式 B（备用）：添加「拷贝至剪贴板」→ 添加「打开 URL」填入 sleephealth://import?source=clipboard
    5. 定时自动同步：在快捷指令「自动化」→ 新建个人自动化 → 选「睡眠（起床时）」「特定时间」或「App（打开眠记时）」→ 勾选「立即运行」→ 运行此快捷指令。
       提示：首次手动运行点「始终允许」读取睡眠；在「设置 → App → 快捷指令 → 高级」开启「允许共享大量数据」。
    """

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    statusCard
                    quickActionsCard

                    if let feedback {
                        feedbackBanner(feedback)
                    } else if let error = store.importError {
                        feedbackBanner(ImportFeedback(message: error, isError: true))
                    } else if let banner = store.importBanner {
                        feedbackBanner(ImportFeedback(message: banner, isError: false))
                    }

                    shortcutGuideCard
                    automationTipCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .background(SleepTheme.background.ignoresSafeArea())
            .navigationTitle("快捷指令与文件导入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: Self.allowedTypes,
                allowsMultipleSelection: false
            ) { result in
                handlePickedFile(result)
            }
            .alert("清除已导入的睡眠数据？", isPresented: $showClearAlert) {
                Button("取消", role: .cancel) {}
                Button("清除", role: .destructive) {
                    store.clearImportedData()
                    feedback = ImportFeedback(message: "已清除本机保存的导入记录。", isError: false)
                }
            } message: {
                Text("仅删除眠记本机缓存的导入数据，不会改动 Apple 健康中的原始记录。")
            }
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: store.hasImportedData ? "checkmark.circle.fill" : "square.and.arrow.down.on.square")
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(store.hasImportedData ? SleepTheme.accent : SleepTheme.warm)
                    .frame(width: 36, height: 36)
                    .background(
                        (store.hasImportedData ? SleepTheme.accent : SleepTheme.warm).opacity(0.13),
                        in: RoundedRectangle(cornerRadius: 11, style: .continuous)
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text(store.hasImportedData ? "已启用本地导入数据" : "无需健康签名权限即可同步")
                        .font(.headline)
                        .foregroundStyle(SleepTheme.ink)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(SleepTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if store.hasImportedData {
                HStack {
                    Spacer()
                    Button(role: .destructive) {
                        showClearAlert = true
                    } label: {
                        Label("清除已导入记录", systemImage: "trash")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sleepCardSurface(cornerRadius: 20)
    }

    private var statusSubtitle: String {
        if let archive = store.importedArchive, !archive.records.isEmpty {
            return "最近同步：\(formatSyncTime(archive.updatedAt))（\(archive.sourceName) · 共 \(archive.records.count) 段，仅存本机不上传）。"
        }
        return "使用 Sideloadly / SideStore 免费签名时，可通过 iPhone 自带「快捷指令」或苹果健康导出文件同步最近 90 天真实睡眠。"
    }

    private var quickActionsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("立即导入")
                .font(.headline)
                .foregroundStyle(SleepTheme.ink)

            Button {
                showFileImporter = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.badge.plus")
                        .font(.subheadline.weight(.semibold))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("选择文件导入")
                            .font(.subheadline.weight(.semibold))
                        Text("支持苹果健康 export.xml、CSV、JSON 或文本")
                            .font(.caption2)
                            .opacity(0.85)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(SleepTheme.accent, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)
            .disabled(store.isDemo)

            HStack(spacing: 10) {
                PasteButton(payloadType: String.self) { items in
                    guard let text = items.first else {
                        feedback = ImportFeedback(message: "剪贴板里没有文本内容。", isError: true)
                        return
                    }
                    runTextImport(text, sourceName: "剪贴板")
                }
                .buttonBorderShape(.roundedRectangle(radius: 12))
                .tint(SleepTheme.accent)
                .disabled(store.isDemo)

                Button {
                    openShortcutsApp()
                } label: {
                    Label("打开快捷指令", systemImage: "square.stack.3d.up.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(SleepTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sleepCardSurface(cornerRadius: 20)
    }

    private func feedbackBanner(_ item: ImportFeedback) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: item.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(item.isError ? SleepTheme.warm : SleepTheme.accent)
                .padding(.top, 1)
            Text(item.message)
                .font(.footnote)
                .foregroundStyle(SleepTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            (item.isError ? SleepTheme.warm : SleepTheme.accent).opacity(0.12),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
    }

    private var shortcutGuideCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("配置 4 步快捷指令（一次配好）", systemImage: "bolt.fill")
                    .font(.headline)
                    .foregroundStyle(SleepTheme.ink)
                Spacer()
                Button {
                    UIPasteboard.general.string = Self.guideClipboardText
                    copiedGuide = true
                } label: {
                    Text(copiedGuide ? "已复制" : "复制步骤")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(SleepTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(SleepTheme.accent.opacity(0.12), in: Capsule())
                }
                .buttonStyle(.plain)
            }

            guideStep("1", "添加「查找健康样本」", "类型选「睡眠」，筛选「开始日期 → 在最近 → 95 天内」（日常定时同步可改成 3 天，导入会自动合并去重）。")
            guideStep("2", "添加「重复每一项」+「文本」", "循环内放「文本」，依次插入三个变量并用竖线 | 隔开：重复项目(开始日期)|重复项目(结束日期)|重复项目(值)。日期格式推荐选 ISO 8601（默认中文格式也能识别）。")
            guideStep("3", "循环外添加「合并文本」", "将「重复结果」按「换行」合并。")
            guideStep("4", "传入眠记（任选一种）", "方式 A（推荐）：直接添加眠记动作「导入睡眠数据到眠记」，传入「合并后的文本」。\n方式 B（备用）：添加「拷贝至剪贴板」→ 添加「打开 URL」填 sleephealth://import?source=clipboard。")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sleepCardSurface(cornerRadius: 20)
    }

    private var automationTipCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("如何实现每天定时 / 自动同步", systemImage: "clock.arrow.circlepath")
                .font(.headline)
                .foregroundStyle(SleepTheme.ink)

            Text("• 首次请手动运行一次快捷指令，在系统弹窗里点「始终允许」访问睡眠数据；同时到「设置 → App → 快捷指令 → 高级」开启「允许共享大量数据」。")
                .font(.caption)
                .foregroundStyle(SleepTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            Text("• 在快捷指令底部点「自动化 → ＋」，可按「睡眠 → 起床时」「闹钟 → 停止起床闹钟时」或「App → 打开眠记时」触发，并勾选「立即运行」。")
                .font(.caption)
                .foregroundStyle(SleepTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            Text("• 注意：iPhone 锁屏时苹果会加密健康数据库，纯定时触发若遇锁屏可能读不到数据，推荐优先用「停止起床闹钟时」或「打开眠记时」触发。")
                .font(.caption)
                .foregroundStyle(SleepTheme.warm)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sleepCardSurface(cornerRadius: 20)
    }

    private func guideStep(_ num: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(num)
                .font(.caption.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(SleepTheme.accent, in: Circle())
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(SleepTheme.ink)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(SleepTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func handlePickedFile(_ result: Result<[URL], Error>) {
        switch result {
        case .failure:
            feedback = ImportFeedback(message: "未选择文件或读取被取消。", isError: true)
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }
            let outcome = store.importFile(at: url, sourceName: "文件导入")
            apply(outcome)
        }
    }

    private func runTextImport(_ text: String, sourceName: String) {
        let outcome = store.importText(text, sourceName: sourceName)
        apply(outcome)
    }

    private func apply(_ result: Result<SleepImportOutcome, SleepImportError>) {
        switch result {
        case .success(let outcome):
            feedback = ImportFeedback(message: outcome.summaryText, isError: false)
        case .failure(let error):
            feedback = ImportFeedback(message: error.localizedDescription, isError: true)
        }
    }

    private func openShortcutsApp() {
        guard let url = URL(string: "shortcuts://") else { return }
        UIApplication.shared.open(url)
    }

    private func formatSyncTime(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "M月d日 HH:mm"
        return formatter.string(from: date)
    }
}
