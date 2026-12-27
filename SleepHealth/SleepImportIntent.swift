import AppIntents
import Foundation

struct ImportSleepRecordsIntent: AppIntent {
    static let title: LocalizedStringResource = "导入睡眠数据到眠记"
    static let description = IntentDescription("将从 Apple 健康读取的睡眠记录导入眠记本地分析，仅保存在本机。")
    static let openAppWhenRun: Bool = false

    @Parameter(
        title: "睡眠记录文本",
        description: "每行一条「开始时间|结束时间|睡眠阶段」，也支持 CSV、JSON 或苹果健康 XML。"
    )
    var text: String

    func perform() async throws -> some IntentResult & ProvidesDialog {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current
        let (_, outcome) = try ImportedSleepStore.importText(
            text,
            sourceName: "快捷指令",
            now: Date(),
            calendar: calendar
        )
        await MainActor.run {
            NotificationCenter.default.post(name: .sleepHealthDidImport, object: nil)
        }
        return .result(dialog: IntentDialog(stringLiteral: outcome.summaryText))
    }
}
