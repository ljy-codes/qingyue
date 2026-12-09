# Mac 0.6.6 构建 27：旗舰版正式发布

**结论：0.6.6 正式定为 Mac 旗舰版（版本 0.6.6 / Mac 构建 27，universal），功能与构建 26 一致，仅增加旗舰版标识与产物标记核验。发布后 GitHub 上将保留两个 Mac 旗舰版版本号：`v0.6.4-macos` 与 `v0.6.6-macos`。**

- 执行环境：Intel Mac / macOS 13.7.8，Swift 5.8.1 / SDK 13.3。
- 架构：universal（x86_64 + arm64），最低 macOS 13.0。

## 变更

- 应用显示名 `CFBundleDisplayName` = 轻阅旗舰版；新增 `QingyueEdition` = 旗舰版；版权串更新为“轻阅旗舰版 · 本机文本阅读与编辑”。
- 首页品牌区、阅读窗口标题与关于窗口统一标注“旗舰版”。
- `check-artifact.sh` 新增显示名与旗舰版标记一致性检查（应用包与 ZIP 内各校验一次）。
- 功能层面与构建 26 相同（关闭二次确认、首页状态、短文档显示、配置编辑、内嵌 SVG 等）。

## 验证

| 项目 | 结果 |
| --- | --- |
| 全量回归 `bash 开发空间/scripts/test.sh` | 41 套、11,282 项检查，`TEST_EXIT=0` |
| 产物核验 `bash 开发空间/scripts/check-artifact.sh` | 通过（版本 0.6.6 / 构建 27，架构 x86_64 arm64） |
| 应用 Info.plist | 显示名 轻阅旗舰版、QingyueEdition 旗舰版、版本 0.6.6、构建 27 |
| 图标资源 | 4 套，1024×1024，核验通过 |

证据：[全量回归](../../../verification/Mac0.6.6-build27-full-2026-12-06.txt) · [产物核验](../../../verification/Mac0.6.6-build27-artifact-2026-12-06.txt)

## 产物

- 交付目录：`交付产品/轻阅-macOS-0.6.6/`
- ZIP：`交付产品/轻阅-macOS-0.6.6-交付.zip`
- 可执行 SHA256：`4dbb462d2ec252bfa77bbfb5da591a618b0b193d6595d205c111498ffac7cb84`

本机安装、Developer ID、公证与 Apple Silicon 实机运行不在本次自动回归通过范围。
