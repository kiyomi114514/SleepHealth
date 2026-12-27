# 眠记 · SleepHealth

用于了解个人睡眠的 iOS 26 项目。眠记是交互稿与应用显示暂用名。

[iPhone 首次安装与更新](docs/安装与更新.md) · [公开下载页](https://github.com/kiyomi114514/SleepHealth-Releases/releases)

在原生版「设置 → 应用更新」点「检查更新」，有可用的新版本时可跳转 SideStore 确认安装。点击更新只查询正式发布。项目采用 [GNU AGPLv3](LICENSE)（SPDX `AGPL-3.0-only`），各版本的下载页提供对应源码。

## 体验 iPhone 16 Pro 竖屏稿

从仓库下载 [SleepHealth-交互设计稿-V1.html](./SleepHealth-交互设计稿-V1.html)，在 Windows 双击文件即可离线打开。电脑大窗口等比展示 iPhone 16 Pro 竖屏，界面按 402 × 874 点、顶部 62 点和底部 34 点安全区设计。手机浏览器直接展示内容，按系统安全区适配。外观跟随系统明暗。GitHub 文件预览只显示源码。

- 首页展示 12 月 27 日的合成示例。23:42 至 07:46 间清醒 22 分钟，实际睡眠 7 小时 42 分。下午的两次零星小睡单列，共 38 分钟。
- 在时长卡上左右滑动切换日期，点开详情后拖动时间轴查看阶段和心率。点分数查看计算依据，下拉顶部标题区关闭。
- 用日期切换示例。12 月 25 日晚睡，24 日多次清醒，23 日只有小睡记录。
- 趋势可选最近 7、30、90 天。点任一日查看当晚详情。设置可调夜间目标。
- AI 顾问是本地规则模拟。切换日期或保存目标会重置对话，刷新恢复默认设置。不输入密钥，不请求健康权限。

## 原生实现范围（P6–P8）

原生源码位于 `SleepHealth/`，使用 Swift 6 与 SwiftUI，最低部署版本为 iOS 26.0，仅支持 iPhone 竖屏。编译与离线检查结果见 [GitHub Actions](https://github.com/kiyomi114514/SleepHealth/actions/workflows/ios.yml)，签名和健康数据访问另需真机验收。

- **界面与交互（P6）** 还原首页、趋势、AI 顾问三标签和薰衣草紫与深夜紫主题，清醒和小睡保留暖色标识。支持左右滑动与日历换日、拖动阶段时间轴（原生版不含心率曲线）、按需展开评分构成与睡眠报告，以及 7、30、90 天趋势联动。
- **数据与分类（P7）** 通过 HealthKit 只读最近 121 天睡眠样本并展示近 90 天，忽略仅卧床记录，在端上完成去重、主睡眠与零星小睡识别、待确认时段手动修正和近 7 晚个人均值计算。本地 SwiftData 仅保存目标时长、连接标记和分类修正，且关闭云同步。
- **可选 DeepSeek 解读（P8）** 默认关闭，离线时保留本机统计解读。开启后密钥仅存本机钥匙串，直连 `deepseek-flash`，每次发送前弹窗完整预览问题与最少统计摘要，取消不发请求，不发送原始样本、设备标识和精确时间线。

## 分类口径与隐私局限

- 每日记录按醒来日归属，重叠样本先去重再合并，跨记录空洞不补造睡眠、清醒或阶段，缺测日不视为零睡眠。
- 12 点至 19 点前开始、同日结束且非清醒时长不超过 120 分钟的睡眠自动归为零星小睡，单列展示，不计入夜间时长、趋势和评分。19 点及以后或 7 点前开始且不少于 90 分钟的归为主睡眠，其余标为待确认，可在详情或小睡页手动改类或恢复自动。
- 系统隐私机制不会向应用透露是否拒绝健康读取，无可读数据时仅展示空态与系统设置排查提示，不回填演示样例。真实模式暂不输出固定权重评分和演示效率，所有分析仅供作息参考，不作医学诊断。

## 开发、预览与 P9 验收

原型源码在 `prototype/` 目录。执行 `node prototype/build.mjs` 重新生成单文件，执行 `node tests/data.mjs` 检查数据口径。安装 Python Playwright 和 Chrome 的开发机还可运行 `python tests/preview.py` 验证离线交互。

在 Actions → Build SleepHealth IPA → Run workflow 手动触发构建。普通推送不会编译。工作流使用 macOS 和 Xcode 26 编译 arm64 真机 Release，执行离线检查并打包。构建产物保留 HealthKit 权限申请，安装前由 SideStore 重新签名。可按[工作流](.github/workflows/ios.yml)复现，或在本地按以下步骤验证。

1. **算法自测** 在 macOS 或 Linux 执行以下测试命令核对分析与演示数据逻辑。
   ```bash
   swiftc SleepHealth/SleepAnalysis.swift SleepHealth/DemoData.swift tests/main.swift -o /tmp/sleepcheck && /tmp/sleepcheck
   ```
2. **Xcode 预览** 用 Xcode 26 打开 `SleepHealth.xcodeproj`，在 `SleepHealth/SleepHealthApp.swift` 查看「12 月 27 日 · 合成记录」预览，无需健康权限即可核对浅深色主题和合成样例。
3. **P9 真机验收** 在虚拟机签名安装至 iPhone 16 Pro 竖屏，依次检查健康只读授权与空态重试、对照系统健康核对单晚数据、浅深色与放大字体、底部安全区、换日与时间轴手势、键盘收起，以及完整阶段、仅总时长、多次小睡、手动改类和缺测日表现。同时核对断网本地可用、钥匙串密钥增删、发送前预览取消不联网、重启和刷新后状态一致。验收期间不保存或提交真实健康数据与个人截图。

[计划](docs/开发计划.md) · [数据与算法](docs/数据接口.md) · [复核记录](docs/复核记录.md) · [协作约定](AGENTS.md)

顾问离线测试可在 macOS 14 及以上使用 Swift 6 执行。测试使用合成摘要、内存密钥和模拟网络响应。

```bash
swiftc -swift-version 6 SleepHealth/Advisor.swift tests/AdvisorChecks.swift -o /tmp/advisorcheck && /tmp/advisorcheck
```

更新逻辑的离线测试使用合成发布信息，检查版本比较、无正式版、限流、异常包和 SideStore 链接。

```bash
swiftc -swift-version 6 SleepHealth/AppUpdates.swift tests/UpdateChecks.swift -o /tmp/updatecheck && /tmp/updatecheck
```
