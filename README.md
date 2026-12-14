# 智健档案 · Personal Health Intel

记录每天的感受、症状和用药，整理检查单，按日期回看穿戴数据。第一次打开就可以记录，不用注册或填写完整档案。

[iPhone 扫码导入](#从-iphone-导入-apple-健康) · [AI 分析](#ai-健康分析) · [Android 构建](#android-构建与安装) · [iOS 构建](#ios-构建与测试) · [本地测试](#本地测试) · [非商业许可](#许可证)

<img src="docs/screens/new-today.png" alt="Android 今日记录" width="190"> <img src="docs/screens/new-apple.png" alt="从 iPhone 接收数据" width="190"> <img src="docs/screens/new-analysis.png" alt="选择与预览发给 OpenAI 的摘要" width="190"> <img src="docs/screens/verified-entry.png" alt="点选症状" width="190">

截图来自 Android 15 模拟器，使用合成数据。首次安装从空白档案开始。

本仓库以非商业许可公开源码，提供 Android 和 iOS 源码、构建脚本和测试。安装包请从源码构建，发布密钥由构建者自行保管。

## 功能与数据边界

| 操作 | Android 1.2.0 | iOS 源码 |
| --- | --- | --- |
| 记录与建档 | 当天感受、症状强度、用药、体征、目标、过敏原与病史，支持历史复用 | 体征分段选择，生活习惯、症状、用药与病史标签，沿用原 SQLite 结构 |
| 病历 | 支持单次就诊多选上传最多 8 份图片或 PDF（门诊病历、检验单、体检报告、影像、处方归入同一档案，单份上限 16 MB）。支持逐份标注、查看缩放、多模态 API 自动 OCR 识别并回填日期/诊断/处方/检验指标，以及筛选与同单位对比 | 相机、照片、PDF、涂抹遮挡、可选 AI 识别与人工核对。PDF 原始文件留在本机，打码、预览和识别限前 4 页 |
| 穿戴 | 从 iPhone 扫码接收或在本机选择 Apple 健康 ZIP，也支持 UTF-8 CSV / JSON。7 / 14 / 30 / 90 天图表 | Apple 健康 export.xml、CSV、JSON、单日补录及只读示例预览 |
| 汇总 | 离线生成就诊摘要。可选用自己的 OpenAI API Key 结合穿戴指标、症状、病历与处方及检验值综合分析身体情况 | 可离线汇总，另可配置 HTTPS 模型服务用于问答、分析与图片识别 |
| 存储 | Android Keystore 生成密钥。AES-GCM 分别加密日记和附件，使用应用私有目录，关闭自动备份 | 私有目录保存 SQLite 和附件，Keychain 存放模型配置。在线功能会向所选服务发送相关健康信息 |

两端独立存储，不自动同步。Android 删除某条原始记录时，先前保存的摘要和分析仍独立存在，可在「我的 → 摘要与分析」中删除。iOS 的文本脱敏只在发送前尝试过滤，无法保证识别全部身份信息，聊天原文仍在本机。切换模型服务域名后需为新服务填写对应密钥。旧版已经保存的示例和真实数据可能无法分辨，升级不会自动移除，请按原始资料核对。

应用只用于整理记录和辅助就诊沟通，不能作为医疗诊断或用药依据。数值、单位、剂量和原单标记请按实际资料核对。

### 从 iPhone 导入 Apple 健康

1. 在 iPhone 上打开「健康 → 摘要 → 头像 → 导出所有健康数据」，选择「存储到文件」。保留 ZIP 原包，无需解压。见 [Apple 导出指南](https://support.apple.com/en-cn/guide/iphone/iph5ede58c3d/ios)。
2. 两台手机连上同一可信的私人 Wi-Fi。安卓进入「今天 → 从 iPhone 或手环导入 → 生成接收二维码」。用 iPhone 相机扫描，允许浏览器访问本地网络，选择刚保存的 ZIP 并发送。保持两台手机的页面在前台。
3. 安卓自动解析，核对日期和每日数值后，可选择全部、近 30 天、90 天或一年，点「确认导入」。同日同项覆盖，睡眠总时长和分期一起替换。取消预览不写入档案。

二维码仅用于一次传输，5 分钟内开始，传输中空闲 90 秒或总计 30 分钟超时。ZIP 上限 1 GiB，解压总量上限 4 GiB。浏览器使用二维码中的一次性密钥分块加密，接收端验证 AES-GCM 并临时缓存密文。二维码不要转发。**局域网传输页通过 HTTP 打开，主动攻击者可能篡改页面。只在可信网络使用。** 不方便联网、网络隔离或扫码失败时，可先将 ZIP 复制到安卓，再点「选择本机健康 ZIP」。导入和 AI 分析是两个独立操作。

Apple 的指南说明导出内容为 XML。解析器根据 ZIP 内 XML 的 `HealthData` 根节点识别数据，兼容 `export.xml` 和 `导出.xml`，忽略 CDA、路线和其他附件。支持步数、运动分钟、活动热量、静息心率、HRV（SDNN）、平均血氧、睡眠总时长与核心、深睡、快速眼动分期。标识符参考 [HealthKit 数量类型](https://developer.apple.com/documentation/healthkit/hkquantitytypeidentifier) 和 [睡眠类型](https://developer.apple.com/documentation/healthkit/hkcategoryvaluesleepanalysis)。

每个指标每天选取一个来源，手表优先，避免将手表和手机重复相加。步数、运动和热量累计，心率、HRV 和血氧按样本取平均。睡眠片段合并重叠区间，晚间片段与次晨归入同一晚，午睡或轮班作息可能归到下一天。结果可能与「健康」的多来源合并显示有差异。未支持的字段、无效数值与未来日期不会写入。

### AI 健康分析

「今天 → AI 健康分析 → 设置密钥」使用个人 OpenAI API Key。选择时间和内容，核对预览，再确认发送。支持勾选身体指标、感受分布、症状、病历与处方、检验值、用药与基础体征。综合分析只发送预览文字和分析指令，不发送原始压缩包或原件；单据 OCR 识别仅在你于病历页显式确认后将所选原件按每批 4 页自动分批渲染发送并合并提取结果。自填项目仍可能含有身份信息，请先检查。分析结果可自行选择保存。

安卓使用 [GPT-6.3 Astra](https://developers.openai.com/api/docs/models/gpt-6.3-astra) 和 [Responses API](https://developers.openai.com/api/reference/resources/responses/methods/create)，模型为 `gpt-6.3-astra`，推理强度为 `medium`。向 OpenAI 发送预览文字和固定分析指令，设定 `store: false`。API 单独计费，项目需拥有模型访问权限。服务商仍可能保留安全日志，详见 [OpenAI 数据政策](https://developers.openai.com/api/docs/guides/your-data)。

密钥只在原生对话框输入，默认只在本次运行时保留，可选本机加密保存，也可以移除。移动端密钥存在被提取风险。个人使用建议配置权限受限的专用项目密钥，不要把密钥写进源码、安装包或分享给他人。面向多人部署时请改用受控后端，参见 [API Key 安全建议](https://help.openai.com/en/articles/5112595-best-practices-for-api-key-safety)。

### 导入表格

在安卓「我的 → 导入健康数据」可保存空白 CSV 模板。每行或每个 JSON 对象对应一天，文件上限 4 MB。日期使用 `YYYY-MM-DD`，睡眠和运动的 `_mins` 列用分钟。至少提供一个测量字段。只有 Android 会在导入前展示可用数据预览。

```csv
date,steps,sleep_total_mins,resting_hr,hrv_ms,spo2_avg
```

Android 支持中文列名，也支持 JSON 数组或包在 `data`、`records`、`metrics` 中的数组。文件内同一天的步数、活动热量和运动时长相加，其他指标保留最后一个有效值。导入前请去除重复的全天合计行。相同文件再次导入按日期更新，缺失字段不覆盖已存值。无效字段和日期可能被跳过，请在预览里核对。趋势图按自然日显示，均值只计算有对应测量值的日期。

## 工程与验证

- `android/app/src/main/java/com/health/personalintel/` 内的 `MainActivity` 处理本地页面、系统文件选择和返回键，`Vault` 负责加密与原子写入，`Preview` 负责图片和 PDF 查看。
- `ImportController` 协调本机文件与 `TransferServer` 的单次传输，`HealthArchive` 和 `AppleHealth` 流式处理 ZIP 与 XML。`AnalysisController` 和 `OpenAiAnalysis` 管理密钥、发送确认与 API 连接。`android/web/` 提供在 iPhone 浏览器中运行的上传页。
- `android/app/src/main/assets/` 内的 `journal.mjs` 提供数据规则与摘要，`wearable.mjs` 负责导入，`app.mjs` 负责交互，`views.mjs`、`sheets.mjs` 与 `ui.mjs` 分开维护页面和控件。界面随 APK 分发，无需运行服务器。
- `PersonalHealthIntel/Core/Database/` 保留原模型和 SQLite。`HealthStore` 协调加载，按记录、评估和聊天拆分扩展。`Features/` 负责 SwiftUI 界面。`HealthDay` 统一日期键和统计周期。

### Android 构建与安装

应用包名为 `com.health.personalintel`，最低 Android 9，目标 Android 15。系统 WebView 需支持现代 JavaScript 与 CSS。模拟器验证环境为 Android 15 和 WebView 124。

在 Windows 上准备 PowerShell、Node.js 24 及以上版本、npm、JDK 17、Android SDK Platform 35 和 Build Tools 35.0.0。将 `JAVA_HOME` 和 `ANDROID_HOME` 分别指向 JDK 和 SDK 根目录，或使用脚本的 `-JavaHome` 和 `-Sdk` 参数。在仓库根目录执行以下命令。

```powershell
# 首次构建，为自己的应用创建签名
.\android\build.ps1 -InitSigningKey

# 后续构建复用已有签名
.\android\build.ps1
```

首次构建会根据 `android/web/package-lock.json` 安装依赖。脚本直接调用 Android SDK 编译、对齐和签名。构建完成后，可在 `release/` 找到 `PersonalHealthIntel-Android-1.2.0.apk` 和对应的 SHA-256 校验文件。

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
New-Item -ItemType Directory -Force android/build/tests
$src = 'android/app/src/main/java/com/health/personalintel'
javac -encoding UTF-8 --release 8 -d android/build/tests "$src/AppleHealth.java" "$src/HealthArchive.java" "$src/TransferServer.java" android/test/AppleHealthTest.java android/test/HealthArchiveTest.java
java -cp android/build/tests com.health.personalintel.AppleHealthTest
java -cp android/build/tests com.health.personalintel.HealthArchiveTest
# 可选的界面测试
npm ci --prefix android/web --ignore-scripts
node android/web/build.mjs android/build/web-assets
npm install --no-save --package-lock=false playwright-core
node android/test/ui-smoke.cjs
node android/test/transfer-smoke.cjs
```

## 参与贡献

欢迎提交 Issue 或 Pull Request。请说明操作系统版本、复现步骤和预期结果。重现问题时使用合成数据，避免在公开讨论、截图、日志和测试中放入真实健康资料、个人身份信息或 API 密钥。

## 许可证

Required Notice: Copyright © 2026 YIQIULiam

自 Android 1.1.0 对应的源码版本起，本仓库的自有代码采用 [PolyForm Noncommercial 1.0.0](LICENSE)。允许在许可范围内非商业使用、修改和分发。分发时须提供许可条款或其链接，并保留上方声明。许可对教育机构、公共研究机构等有专门规定。商业用途请事先取得权利人的单独授权。此版本公开源码，带有用途限制，不符合 [OSI 开源定义](https://opensource.org/osd)。

[先前的公开版本](https://github.com/YIQIULiam/PersonalHealthIntel/tree/11a30b0ef7137e81e918c7732a75d153e2c0052d) 仍按 [GPL-3.0-only](https://github.com/YIQIULiam/PersonalHealthIntel/blob/11a30b0ef7137e81e918c7732a75d153e2c0052d/LICENSE) 授权。第三方组件保留各自许可。安卓内含的 `qrcode-generator` 与 `@noble/ciphers` 采用 MIT 许可，详见「隐私与存储 → 许可与致谢」。
