# 轻阅 Windows 开发与交付

当前版本 **0.6.8 / Windows 构建 11**，.NET 10 + WPF。Mac 参考版本为 0.6.8 / 构建 40。Core 不依赖第三方 NuGet 包。

## 构建

在仓库根目录用 PowerShell 7 执行：

```powershell
pwsh -File 开发空间/Windows/scripts/build.ps1
pwsh -File 开发空间/Windows/scripts/test.ps1
pwsh -File 开发空间/Windows/scripts/publish.ps1
pwsh -File 开发空间/Windows/scripts/build-installer.ps1 -SkipPublish
```

需要 .NET 10 SDK 与 Windows Desktop targeting pack；首次自包含发布需要对应的 win-x64 运行时包。安装器另需 NSIS、MSVC x86 Build Tools 和 Windows SDK，可用 `-NsisPath` 指定 NSIS。

构建输出位于 `交付产品`：

- `轻阅-Windows-x64/`：完整自包含应用目录。
- `轻阅-0.6.8-Windows构建11-x64-setup.exe`：安装器（需本机具备 NSIS 3、MSVC x86 C++ Build Tools 与 Windows SDK）。

构建 5 曾部署到 `D:\专用工具\轻阅\应用`，根目录仅保留当前安装器及用户样本。自包含目录和便携 ZIP 是可重建的中间产物，不另作当前下载入口。[Windows 0.6.7 / 构建 5 Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-windows-build5) 只提供 `qingyue-windows-0.6.7-build5-x64-setup.exe`，与远端根目录安装器逐字节相同。构建脚本生成产物，不自动安装或签名；安装器第三方许可见 [installer/UPSTREAM.md](installer/UPSTREAM.md)。

## 构建 11

全量脚本包含 Build11Checks。设置 QINGYUE_TEST_PDF=1 同时运行 Markdown 彩色表格与中文分页 PDF 测试。合成样例截图保存在 artifacts/build11/screens。安装器集成测试只校验隔离样本，不读取真实用户目录。

## 构建 10

使用合成文档运行 `Qingyue.UITests/Build10Checks.cs`，在 `artifacts/build10/screens` 生成 11 张界面图。设置 `QINGYUE_TEST_PDF=1` 可在全量回归中加入 Edge PDF 实测。发布后的进程回归使用 `scripts/test-resume-lifecycle.ps1 -ExePath <Qingyue.exe> -CaptureScreenshots`，通过 UI Automation 操作指定进程。

## 早期实现

`ReadingModel.cs` 在代码围栏之外把完整 SVG 及可选 div 包装合并为一个块，保留空行与子元素缩进。`SvgDiagram.cs` 解析本地受限 SVG，绘制文字、形状、路径和静态箭头；图像按阅读宽度缩放，冻结 PNG 可进入既有复制/HTML 导出管线。`cf.md` 的逐字节副本作为专项夹具，覆盖完整预览与导出。

`ReaderTheme.cs`、`MainWindow.Home.cs` 和 `ReadingAppearanceDialog.cs` 更新经典中性深灰、首页主题色及实时预览。四套图标资源与 Mac 1024px 原图核对；EXE、安装器和资源管理器使用默认天空蓝，窗口图标可按偏好切换。

`ReadingListStore.cs` 分离明确选择时间与位置更新；Windows 文件身份由卷序列号、文件索引和创建时间组成。位置保存串行执行，记录保存修订号；自身原子保存更新身份，同路径重建使旧位置失效。恢复优先采用阅读清单中已经提交的位置，避免旧会话文件重新带回失效锚点。

TXT 使用字面阅读模型、编辑器等宽字体和同字号，不清理原文。预览中的格式化命令不改写文档。普通 Tab 输入两个空格，选区按整行缩进，Shift+Tab 回退；Markdown 列表/表格仍先由结构编辑器处理。**已有字面 Tab 的视觉宽度仍为 Windows 原生制表位，与 Mac 两列显示有差异。**

## 测试与证据

GUI/WPF 测试须在真实 Windows 登录桌面执行；SSH 的 Session 0 不能替代桌面验收。所有样本、草稿与设置使用隔离目录，禁止读取或更改用户真实数据。

`scripts/test.ps1` 运行全量回归。设置 `$env:QINGYUE_TEST_PDF="1"` 可额外验证本机 Edge 导出；本轮专项覆盖实际 `cf.md` 的形状/文字/箭头/配色、宽窄窗口布局、源码保留及 HTML 导出，4 套主题的明暗切换与设置预览，打包图标资源，以及 TXT、Tab、续读和文件身份。安装器另执行 `scripts/test-installer.ps1` 及适用的主题、目录和界面检查。

构建 4 最终源码与实际发布程序集各 19 个测试程序全部退出 0；589 项 WPF 界面检查、实际程序 43 项操作和三次重启续读通过。安装退出 0，265 个载荷文件逐个一致。实机为 200% 缩放；其他系统缩放和第二物理显示器保留 NOT_RUN。完整记录见[构建 4 页面重构验收](../../docs/verification/Windows0.6.7构建4页面重构-2026-12-13.md)。测试产物写入 `artifacts`，不纳入 Git；发布整理保留必要摘要与截图，不保留旧构建缓存。

应用默认数据目录为 `%LOCALAPPDATA%\Qingyue`，可通过 `QINGYUE_SUPPORT_DIRECTORY` 指定隔离测试目录。用户操作、SVG/Mermaid 范围及保存规则见 [Windows 使用说明](../../操作指导/Windows使用说明.md)。
