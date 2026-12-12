# 轻阅 Windows 开发与交付

当前 **0.6.7 / Windows 构建 2**，.NET 10 + WPF。Mac 参考版本为 0.6.7 / 构建 31。Core 不依赖第三方 NuGet 包。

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
- `轻阅-0.6.7-Windows构建2-x64.zip`：便携包。
- `轻阅-0.6.7-Windows构建2-x64-setup.exe`：安装器。

本次部署到 `D:\专用工具\轻阅\应用`，根目录保留上述安装器。构建脚本生成产物，不自动安装或签名；安装器第三方许可见 [installer/UPSTREAM.md](installer/UPSTREAM.md)。

## 本轮实现

`ReadingModel.cs` 在代码围栏之外把完整 SVG 及可选 div 包装合并为一个块，保留空行与子元素缩进。`SvgDiagram.cs` 解析本地受限 SVG，绘制文字、形状、路径和静态箭头；图像按阅读宽度缩放，冻结 PNG 可进入既有复制/HTML 导出管线。`cf.md` 的逐字节副本作为专项夹具，覆盖完整预览与导出。

`ReaderTheme.cs`、`MainWindow.Home.cs` 和 `ReadingAppearanceDialog.cs` 更新经典中性深灰、首页主题色及实时预览。四套图标资源与 Mac 1024px 原图核对；EXE、安装器和资源管理器使用默认天空蓝，窗口图标可按偏好切换。

`ReadingListStore.cs` 分离明确选择时间与位置更新；Windows 文件身份由卷序列号、文件索引和创建时间组成。位置保存串行执行，记录保存修订号；自身原子保存更新身份，同路径重建使旧位置失效。恢复优先采用阅读清单中已经提交的位置，避免旧会话文件重新带回失效锚点。

TXT 使用字面阅读模型、编辑器等宽字体和同字号，不清理原文。预览中的格式化命令不改写文档。普通 Tab 输入两个空格，选区按整行缩进，Shift+Tab 回退；Markdown 列表/表格仍先由结构编辑器处理。**已有字面 Tab 的视觉宽度仍为 Windows 原生制表位，与 Mac 两列显示有差异。**

## 测试与证据

GUI/WPF 测试须在真实 Windows 登录桌面执行；SSH 的 Session 0 不能替代桌面验收。所有样本、草稿与设置使用隔离目录，禁止读取或更改用户真实数据。

`scripts/test.ps1` 运行全量回归；本轮专项覆盖实际 `cf.md` 的形状/文字/箭头/配色、宽窄窗口布局、源码保留及 HTML 导出，7 套主题的明暗切换与设置预览，打包图标资源，以及 TXT、Tab、续读和文件身份。安装器另执行 `scripts/test-installer.ps1` 及适用的主题、目录和界面检查。

本轮验收仍在执行，最终报告应记录源码版本、测试退出码、Windows 桌面证据和产物 SHA256；未执行项保留未核验状态。历史测试数量或通过结论不代表本轮通过。测试产物写入 `artifacts`，不纳入 Git。

应用默认数据目录为 `%LOCALAPPDATA%\Qingyue`，可通过 `QINGYUE_SUPPORT_DIRECTORY` 指定隔离测试目录。用户操作、SVG/Mermaid 范围及保存规则见 [Windows 使用说明](../../操作指导/Windows使用说明.md)。
