# 健康系统 · SleepHealth

本目录是项目根目录。项目目标是开发一款分析个人睡眠健康状况的 iPhone 应用，帮助用户了解自己的睡眠规律和变化趋势。

## 开发约定

- 只做 iOS 手机版，设计和验收以用户的 iPhone 16 Pro 竖屏（402 × 874 pt）为基准。睡眠以薰衣草紫和深夜紫为主色，清醒与小睡保留暖色标识。单列布局和底部标签栏，避开系统安全区。电脑仅等比预览手机画面，不设计桌面导航、宽屏或双栏版。
- 使用原生 Swift，最低部署版本为 iOS 26.0。界面优先使用 SwiftUI 和系统组件，默认使用简体中文。
- 在 `SleepHealth.xcodeproj` 中维护工程，应用源码放在 `SleepHealth/`。将睡眠数据读取、分析逻辑与界面分开。
- 后续接入 Apple 健康时使用 HealthKit，仅在用户使用相应功能时请求必需的权限。没有可用记录时展示空状态，不能将缺失记录视为零睡眠。
- 分析结果应说明依据和数据局限，区分实际记录、估算和示例，不作医学诊断。分析逻辑应覆盖跨午夜、时区变化、重叠记录和数据缺失等场景。

## 隐私与版本管理

- 默认在设备本地处理健康数据。不得将真实健康记录、含个人信息的截图、日志、密钥或签名证书提交到 Git。开发和测试使用合成数据。
- 主仓库 `kiyomi114514/SleepHealth` 的 main 分支按用户要求公开源码及历史，采用 GNU AGPLv3（AGPL-3.0-only）。提交消息统一加 `[skip ci]`。
- 使用 GitHub Actions 的手动触发流程编译 iPhone IPA 并执行离线检查。常规推送不触发编译。不得把个人证书、描述文件和密钥放入构建或发布物。
- 独立公开下载仓库 `kiyomi114514/SleepHealth-Releases` 只用于说明和获准发布的安装包。发布时指向精确构建提交的完整源码、许可证和构建说明。交付注明实测范围。

## 协作与优先级

- 用户优先要一眼看懂睡眠。首页直接显示主睡眠时长、入睡与醒来时间。下午小睡按醒来日单列「零星小睡」，逐次显示时段和时长，不计入夜间时长、趋势或评分。图表、评分解释与长报告按需查看。
- 首轮交付单文件离线 HTML，使用合成数据与模拟解读。外观遵循苹果极简风、跟随系统明暗。用户已确认 c796a97 版紫色竖屏交互稿。后续按 docs/开发计划.md 先还原 SwiftUI，再接入 HealthKit。
- 反重力 Gemini Neon High 主导页面及交互。Codex 负责数据、算法、集成和 Git。每个任务点完成后双方复核本次改动，修复后复查。在 docs/复核记录.md 记录结论和未验证项，不将模型审阅当作实测。
- 先查可参考的开源实现与协议。后续由 Swift 在端上完成统计，可选直连 DeepSeek Flash。用户逐次确认发送的最少摘要，密钥只放 Keychain。原型不请求健康权限、不接收真实密钥、不联网。

## 构建与验证步骤及前置依赖

### 前置依赖

- **本地开发机（Windows / macOS）**：Git、Node.js（运行原型构建与数据校验）、GitHub CLI（`gh`，需登录且具备 `repo` 与 `workflow` 权限以触发和下载云编译产物）；可选 Python 3 + Playwright + Chrome（用于 `tests/preview.py` 离线网页交互验证）。
- **云编译与离线 Swift 自测**：GitHub Actions（`.github/workflows/ios.yml`），默认使用 `macos-26-intel`（可选 `macos-26` 或 `macos-15` + Xcode 26.3）与 Xcode 26（Swift 6.0、iPhoneOS SDK 26+）。
- **真机安装与验收**：iOS 26.0+ iPhone（基准为 iPhone 16 Pro 竖屏），通过 SideStore（配合 Wi-Fi 与对应 VPN）或 Mac 上 Xcode 26 自动签名（勾选 HealthKit 能力）安装。

### 标准构建与下载流程

1. **本地原型、数据与图标自测**：
   - 修改原型后执行 `node prototype/build.mjs` 生成单文件 `SleepHealth-交互设计稿-V1.html`。
   - 执行 `node tests/data.mjs` 验证 90 天合成数据与口径。
   - 执行 `node tests/icon.mjs` 校验 `SleepHealth/Assets.xcassets`（默认不透明 RGB、深色透明 RGBA、色调不透明灰度 1024×1024 图标、`AccentColor` 及 `project.pbxproj` 配置）。
2. **提交与推送源码**：
   - 更新 `SleepHealth.xcodeproj/project.pbxproj` 中的 `MARKETING_VERSION` 与 `CURRENT_PROJECT_VERSION`（如需发新版本）。
   - 提交消息末尾附 `[skip ci]`，推送到 `origin/main`（不自动触发编译）。
3. **手动触发云编译并下载 IPA**：
   - 触发工作流：`gh workflow run ios.yml -R kiyomi114514/SleepHealth -f runner=macos-26-intel`（或在 GitHub Actions 页面手动运行 `Build SleepHealth IPA`）。
   - 查看状态与日志：`gh run list -R kiyomi114514/SleepHealth --limit 5`、`gh run view <run-id> -R kiyomi114514/SleepHealth --log`。工作流会自动编译 `Release` `arm64` 真机包、编译 `Assets.xcassets` 为 `Assets.car`、提取 `Metadata.appintents`、运行 8 项离线检查（`data.mjs`、`icon.mjs`、`main.swift`、`AdvisorChecks.swift`、`SummaryChecks.swift`、`UpdateChecks.swift`、`PermissionChecks.swift`、`ImportChecks.swift`）、校验 `Assets.car` 与 `CFBundleIconName == AppIcon`、校验无 `embedded.mobileprovision`、保留 `sleephealth` URL Scheme 且临时签名含 `com.apple.developer.healthkit`，并输出 `SleepHealth.ipa` 的 SHA-256。
   - 免费侧载兼容说明：免费 Apple ID 通过 Sideloadly / SideStore 重签会剥离 `com.apple.developer.healthkit`；0.1.2 起内置「快捷指令 / 文件导入」（`AppIntents` + `sleephealth://import` + `export.xml`），无需健康签名权限即可本地同步睡眠数据。
   - 下载产物：`gh run download <run-id> -R kiyomi114514/SleepHealth -n SleepHealth-IPA -D <目标目录>`，并核对本地 SHA-256、版本号（`CFBundleShortVersionString` / `CFBundleVersion`）及权限字段与构建日志一致。
4. **文档与发布边界**：
   - 将构建链接、SHA-256、已验证项与未验证项记入 `docs/复核记录.md`。
   - 仅在用户明确批准公开发布时，才向独立仓库 `kiyomi114514/SleepHealth-Releases` 创建对应标签（如 `v0.1.1`）并上传干净的 `SleepHealth.ipa`。
