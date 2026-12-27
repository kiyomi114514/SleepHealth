import Foundation

enum HealthReadFailure: Error {
    case unavailable
    case signing
    case authorization(Int)
    case query(Int)

    var message: String {
        switch self {
        case .unavailable:
            "此设备暂不支持 Apple 健康。"
        case .signing:
            "系统报告 HealthKit 签名权限异常。设置中无法补开，请用启用 HealthKit 的签名重装，或点下方「快捷指令 / 文件导入」同步睡眠。"
        case .authorization(let code):
            "系统未能完成授权请求（错误 \(code)）。若「健康」里没有眠记，请检查重签时是否保留了 HealthKit。"
        case .query(let code):
            "睡眠读取失败（错误 \(code)）。请解锁后重试，或打开「健康」检查权限。"
        }
    }

    // Do not expose raw error descriptions or treat missing samples as a denial.
    static func classify(_ error: Error, requesting: Bool) -> Self {
        let ns = error as NSError
        let detail = [ns.localizedDescription, ns.localizedFailureReason,
                      ns.userInfo[NSDebugDescriptionErrorKey] as? String]
            .compactMap { $0 }.joined(separator: " ").lowercased()
        if detail.contains("com.apple.developer.healthkit") ||
            (detail.contains("entitlement") && detail.contains("healthkit")) {
            return .signing
        }
        return requesting ? .authorization(ns.code) : .query(ns.code)
    }
}
