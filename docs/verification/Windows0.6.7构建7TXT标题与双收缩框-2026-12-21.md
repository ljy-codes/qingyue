# Windows 0.6.7 / 构建 7：TXT 多级数字标题与左侧双收缩框对齐 Mac 构建 35

记录时间：2026-12-21。本轮补齐此前对比 Mac 构建 35 排查出的两项缺失能力：TXT 多级数字标题（`1` / `1.1` / `1.2`）视觉层级与编辑续号能力，以及左侧“页面导航栏 + 文档侧栏”双收缩框。

## 核心改动

1. **TXT 多级数字标题（`1` / `1.1` / `1.2`）完整对齐**：
   - **修复续号死代码与边界 Bug**（`MarkdownEditor.cs`、`PlainHeading.cs`、`MainWindow.xaml.cs`）：修复原 `tab.Kind == TextKind.Plain && CanEdit`（因 `CanEdit` 要求 `Markdown`）导致 TXT 回车续号/Tab 升降级永远不触发的缺陷；接通 `settings.FormattingContinueNumbers` 开关；补齐空一级标题 `2  ` 回车退出续号及首个标题回车后直接按 `Tab` 降级为 `  1.1  ` 的父标题回退查找。
   - **阅读预览视觉层级**（`ReadingRenderer.cs`）：对命中 `PlainHeading.Scan` 的 TXT 文档在同段落内无缝拆分着色 `Run`（1 级 `+5pt` Bold 强调色、2 级 `+3pt` SemiBold、3 级 `+1pt` SemiBold、4+ 级 SemiBold），并支持字号动态缩放；无数字标题 TXT 保持单 `Run` 兼容既有契约。
   - **编辑区标题高亮**（`JsonSyntaxLayer.cs`）：`DocumentSyntaxCache` 接入 `TextKind.Plain`，当存在 `PlainHeading` 时输出加粗高亮令牌（无标题纯文本仍返回 `false` 保持零误染）。
   - **文档目录编号保留**（`ReadingModel.cs`）：TXT 目录项保留完整编号（`1  标题`、`1.1  标题`、`1.2.1  标题`），并同时兼容同文档中英文章节。
2. **左侧双收缩框对齐 Mac**（`MainWindow.xaml`、`MainWindow.Shell.cs`、`MainWindow.Home.cs`、`ReaderSettings.cs`、`Theme.xaml`）：
   - 新增持久化配置 `NavigationVisible`（默认 `true`），最左侧页面导航栏顶部增加 `×` 收起按钮，书房/文件/阅读/编辑顶栏最左侧均增加独立“页面导航收缩”图标按钮，支持完全收起至 `0` 宽并随时恢复。
   - 阅读与编辑顶栏左上角并排呈现“页面导航收缩”与“文档侧栏收缩”两个收缩框，文档侧栏顶部选择器右侧补充 `×` 收起按钮；同步收紧顶栏留白确保 `860×620` / `860×520` 窄窗全部操作按钮不溢出、不重叠。
3. **回归用例补强**（`ShellLayoutChecks.cs`）：新增双收缩框独立收起/恢复断言，以及 TXT 多级数字标题编辑高亮、回车续号、Tab 降级、目录编号与阅读渲染断言。

## 验证结果

- **编译**：`Qingyue.Windows.slnx`（21 个项目）Release 编译通过，**0 警告、0 错误**；文件版本 `0.6.7.7`（`0.6.7+windows-build.7`）。
- **全量自动化测试（19/19 全部退出码 0）**：
  - 核心与功能套件 18/18 通过（含 `Qingyue.TextTests` 48/48、`Qingyue.ReadingTests` 80/80、`Qingyue.EditingTests` 132/132 等）。
  - 桌面 UI 回归 `Qingyue.UITests`：**605 项全部通过**（退出码 0）。
- **未实测项（NOT_RUN）**：安装包代码签名（`NotSigned`）、物理多显示器跨屏迁移、100%/125%/150% 动态缩放切换。

## 本地正式安装切换与产物校验

- **正式安装目录**：`D:\专用工具\轻阅\应用`（静默安装退出码 `0`）。
- **版本与载荷核验**：`Qingyue.exe` 文件版本 `0.6.7.7`（SHA256：`BD28953DADCD25F3E9F27B9C202AA111BC6CB381755688FD50AFE5C6303E7536`）；自包含载荷 **265/265 个文件逐字节 SHA256 一致**；系统卸载登记 `0.6.7 (Windows 构建 7)`。
- **用户数据与样本保护**：`%LOCALAPPDATA%\Qingyue`（10 个文件）与 `D:\专用工具\轻阅\cf.md` 安装前后逐字节无变化。
- **安装后冒烟**：隔离配置运行 `D:\专用工具\轻阅\应用\Qingyue.exe` 打开 `cf.md`，正常显示 `cf.md · 轻阅` 并正常关闭（退出码 `0`）。
- **本地保留安装包**：`D:\专用工具\轻阅\轻阅-0.6.7-Windows构建7-x64-setup.exe`（`44,999,916` 字节，SHA256：`09F113A0AB9FE731DEEC07F833E999F8FA7DE2C211096DF9F5939E51DEA35E83`），旧构建 6 安装包已移除。

## 实机截图

![TXT 多级数字标题阅读层级、目录编号与左侧双收缩框](Windows0.6.7-build7-images/txt-headings-reading.png)

![书房页左侧导航栏收缩按钮](Windows0.6.7-build7-images/home-navigation-toggle.png)
