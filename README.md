# 智健档案 · Personal Health Intel

记录每天的感受、症状和用药，整理检查单，按日期回看穿戴数据。第一次打开就可以记录，不用注册或填写完整档案。

[Android 构建](#android-构建与安装) · [iOS 构建](#ios-构建与测试) · [本地测试](#本地测试) · [GPL-3.0-only](LICENSE)

<img src="docs/screens/verified-light.png" alt="Android 今日记录" width="190"> <img src="docs/screens/verified-entry.png" alt="点选症状" width="190"> <img src="docs/screens/final-trend.png" alt="按日查看趋势" width="190"> <img src="docs/screens/verified-dark.png" alt="深色主题首页" width="190">

截图来自 Android 15 模拟器，使用合成数据。首次安装从空白档案开始。

本仓库提供 Android 和 iOS 源码、构建脚本和测试。安装包请从源码构建，发布密钥由构建者自行保管。

## 功能与数据边界

| 操作 | Android 1.0.0 | iOS 源码 |
| --- | --- | --- |
| 记录与建档 | 当天感受、症状强度、用药、体征、目标、过敏原与病史，支持历史复用 | 体征分段选择，生活习惯、症状、用药与病史标签，沿用原 SQLite 结构 |
| 病历 | 图片或 PDF 可直接归档，单份最多 16 MB。支持逐页查看、缩放、检验录入、筛选和同单位数值对比 | 相机、照片、PDF、涂抹遮挡、可选 AI 识别与人工核对。PDF 原始文件留在本机，打码、预览和识别限前 4 页 |
| 穿戴 | 从「趋势」导入 UTF-8 CSV / JSON，文件最多 4 MB，可先预览。7 / 14 / 30 / 90 天图表 | Apple 健康 export.xml、CSV、JSON、单日补录及只读示例预览 |
| 汇总 | 本机生成并保存就诊摘要。无网络权限、云端 AI、自动识单或手表直连 | 可离线汇总，另可配置 HTTPS 模型服务用于问答、分析与图片识别 |
| 存储 | Android Keystore 生成密钥。AES-GCM 分别加密日记和附件，使用应用私有目录，关闭自动备份 | 私有目录保存 SQLite 和附件，Keychain 存放模型配置。在线功能会向所选服务发送相关健康信息 |

两端独立存储，不同步。Android 删除某条原始记录时，先前保存的摘要仍独立存在，可在「我的 → 就诊摘要」中删除。iOS 的文本脱敏只在发送前尝试过滤，无法保证识别全部身份信息，聊天原文仍在本机。切换模型服务域名后需为新服务填写对应密钥。旧版已经保存的示例和真实数据可能无法分辨，升级不会自动移除，请按原始资料核对。

应用只用于整理记录和辅助就诊沟通，不能作为医疗诊断或用药依据。数值、单位、剂量和原单标记请按实际资料核对。

### 导入表格

在安卓「我的 → 穿戴数据」可保存空白 CSV 模板。每行或每个 JSON 对象对应一天。日期使用 `YYYY-MM-DD`，睡眠和运动的 `_mins` 列用分钟。至少提供一个测量字段。只有 Android 会在导入前展示可用数据预览。

```csv
date,steps,sleep_total_mins,resting_hr,hrv_ms,spo2_avg
```

Android 支持中文列名，也支持 JSON 数组或包在 `data`、`records`、`metrics` 中的数组。文件内同一天的步数、活动热量和运动时长相加，其他指标保留最后一个有效值。导入前请去除重复的全天合计行。相同文件再次导入按日期更新，缺失字段不覆盖已存值。无效字段和日期可能被跳过，请在预览里核对。趋势图按自然日显示，均值只计算有对应测量值的日期。

## 工程与验证

- `android/app/src/main/java/com/health/personalintel/` 内的 `MainActivity` 处理本地页面、系统文件选择和返回键，`Vault` 负责加密与原子写入，`Preview` 负责图片和 PDF 查看。
- `android/app/src/main/assets/` 内的 `journal.mjs` 提供数据规则与摘要，`wearable.mjs` 负责导入，`app.mjs` 负责交互，`views.mjs`、`sheets.mjs` 与 `ui.mjs` 分开维护页面和控件。界面随 APK 分发，无需运行服务器。
- `PersonalHealthIntel/Core/Database/` 保留原模型和 SQLite。`HealthStore` 协调加载，按记录、评估和聊天拆分扩展。`Features/` 负责 SwiftUI 界面。`HealthDay` 统一日期键和统计周期。

### Android 构建与安装

应用包名为 `com.health.personalintel`，最低 Android 9，目标 Android 15。系统 WebView 需支持现代 JavaScript 与 CSS。模拟器验证环境为 Android 15 和 WebView 124。

在 Windows 上准备 PowerShell、JDK 17、Android SDK Platform 35 和 Build Tools 35.0.0。将 `JAVA_HOME` 和 `ANDROID_HOME` 分别指向 JDK 和 SDK 根目录，或使用脚本的 `-JavaHome` 和 `-Sdk` 参数。在仓库根目录执行以下命令。

```powershell
# 首次构建，为自己的应用创建签名
.\android\build.ps1 -InitSigningKey

# 后续构建复用已有签名
.\android\build.ps1
```

脚本直接调用 Android SDK 编译、对齐和签名。构建完成后，可在 `release/` 找到 `PersonalHealthIntel-Android-1.0.0.apk` 和对应的 SHA-256 校验文件。

1. 通过 USB 文件传输将 APK 复制到手机的 Download 目录。
2. 在手机文件管理器中打开 APK，核对名称「智健档案」后按系统提示安装。无需开启开发者模式。
3. 打开「今天」，点「记录状态」，选择感受并保存。点日期可以回顾或补录。

若已配置 ADB 并授权 USB 调试，也可执行 `.\android\install.ps1`，脚本先核对 SHA-256，再安装到唯一连接的 USB 真机。加上 `-CheckOnly` 只校验文件并列出设备。

**升级前请备份重要原件。** Android 端没有云端恢复或整库迁移功能。卸载或清除数据会导致本地档案丢失。覆盖更新请使用原签名。密钥位于 `%LOCALAPPDATA%\PersonalHealthIntel\signing`，口令由当前 Windows 用户的 DPAPI 保护。备份时同时保留可恢复的口令，仅复制 DPAPI 文件到其他账户不保证可用。请勿提交或分享签名材料。

### iOS 构建与测试

在具有 Xcode 和 XcodeGen 的 macOS 上运行 `xcodegen generate`，打开生成的工程，选择有效开发团队，在目标设备上运行。部署目标为 iOS 17。[iOS 工作流](.github/workflows/build-ios-ipa.yml) 会执行 `tests/HealthCoreChecks.swift` 并检查未签名的 Release 构建。真机安装需要有效的 iOS 签名。

### 本地测试

请使用 Node.js 24 或更新版本。核心测试使用内置的 SQLite。可选的界面测试需要 Chrome 和 `playwright-core`，并使用隔离的模拟存储。

```powershell
node --test android/test/*.test.mjs tests/*.test.mjs
# 可选的界面测试
npm install --no-save --package-lock=false playwright-core
node android/test/ui-smoke.cjs
```

## 参与贡献

欢迎提交 Issue 或 Pull Request。请说明操作系统版本、复现步骤和预期结果。重现问题时使用合成数据，避免在公开讨论、截图、日志和测试中放入真实健康资料、个人身份信息或 API 密钥。

## 许可证

Copyright © 2026 YIQIULiam

项目按 GNU General Public License 第 3 版（`GPL-3.0-only`）发布。完整条款见 [LICENSE](LICENSE)。
