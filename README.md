# 健康系统 · SleepHealth

一款面向 iOS 26 的原生 Swift / SwiftUI 应用，用于了解个人睡眠状况和长期变化。

当前版本提供应用入口和睡眠概览空状态。尚未接入 HealthKit，也没有读取数据或计算睡眠评分。

## 在 Mac 上运行

1. 使用装有 iOS 26 SDK 的 Xcode 打开 `SleepHealth.xcodeproj`。
2. 选择 `SleepHealth` 和一台 iOS 26 或更高版本的 iPhone 模拟器。
3. 按 ⌘R 运行。首次启动应显示“睡眠概览”和“暂无睡眠记录”。

真机调试前，在 Signing & Capabilities 中选择自己的开发团队，并确认 Bundle Identifier 可用。

开发约定见 [AGENTS.md](AGENTS.md)。请勿向仓库提交个人健康数据。
