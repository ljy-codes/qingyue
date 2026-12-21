# Windows 0.6.7 / 构建 6：界面视觉与交互对齐 Mac 构建 35

记录时间：2026-12-21。本轮对照 `mac` 分支（0.6.7 / 构建 35）的 `ReadingHomeWindow.swift`、`PreferencesWindow.swift`、`Appearance.swift` 及实机观感，重点消除 Windows 端与 Mac 端最直观的界面形态差异。

## 核心改动

1. **现代深/浅色圆角控件模板（`Theme.xaml`、`ReaderTheme.cs`）**：
   - 新增圆角细窄半透明 `ScrollBar` 与圆角 `ProgressBar` 样式，消除深色主题下原生浅灰 Win7 滚动条的割裂感。
   - 在 `ReaderTheme.cs` 补齐 7 套主题与 Mac `Appearance.swift` 一致的副标题描述（`Detail`）及 5 色色卡数组（`Swatches`）。
2. **书房双栏续读与摘录卡（`MainWindow.Home.cs`）**：
   - 对齐 Mac `ReadingHomeWindow`，续读卡改为左右双栏（48% / 52%）：左侧展示标题、路径、细圆角进度条、状态及主按钮，右侧新增 `HomePreview` 正文摘录卡片（“上次读到这里” + 最多 4 行真实正文片段 + 行号）；窄窗（`< 560 DIP`）自动折叠右侧卡片，保持紧凑高度（`100–250 DIP`）。
   - 顶栏补充“打开文件”入口，最近阅读列表收敛进圆角卡片容器。
3. **设置页三栏结构与卡片化交互（`ReadingAppearanceDialog.cs`）**：
   - 对齐 Mac `PreferencesWindow`，重构为左栏三分类导航（阅读排版 / 主题外观 / 应用图标）+ 中栏分组参数 + 右栏单一“阅读 / JSON”预览。
   - 主题外观替换为 2 列 7 套 5 色条圆角主题卡片网格（同步保留 `AppearanceTheme` 绑定以兼容键盘及既有自动化契约）；应用图标改为 2×2 的 56×56 圆角大图卡片（基于 `RadioButton` 自定义模板）；阅读排版补齐“编辑模式显示行号”“编辑模式自动换行”；底栏补齐“恢复默认”。
4. **回归用例补强（`ShellLayoutChecks.cs`）**：
   - 新增书房宽窗右侧正文摘录卡断言、设置页分类切换与主题色卡点击实时同步断言，并导出对应实机渲染截图。

## 验证结果

- **编译**：`Qingyue.Windows.slnx`（21 个项目）Release 编译通过，**0 警告、0 错误**；文件版本 `0.6.7.6`（`0.6.7+windows-build.6`）。
- **全量自动化测试（19/19 全部退出码 0）**：
  - 核心与功能套件 18/18 通过（`Qingyue.FileTests` 29/29、`Qingyue.TextTests` 48/48、`Qingyue.EditingTests` 132/132、`Qingyue.MarkdownTests` 49/49、`Qingyue.SequenceTests` 29/29、`Qingyue.MermaidViewTests` 15/15、`Qingyue.ReadingTests` 80/80、`Qingyue.ImageTests` 33/33、`Qingyue.ClipboardTests` 61/61、`Qingyue.InstanceTests` 15/15、`Qingyue.ExternalChangesTests` 96/96、`Qingyue.NavigationTests` 58/58、`Qingyue.RecoveryTests` 20/20、`Qingyue.ReaderExperienceTests` 19/19、`Qingyue.AnnotationTests` 17/17、`Qingyue.ReadingOutcomeTests` 52/52、`TextPositionTests` 5/5、`WpfAudit` 0 failures）。
  - 桌面 UI 回归 `Qingyue.UITests`：**594 项全部通过**（退出码 0，含 7 套明暗主题 14 组悬停对比度、书房/文件/阅读/设置多分辨率布局、色卡同步与 Mermaid 回归）。
- **未实测项（NOT_RUN）**：安装包代码签名（`NotSigned`）、物理多显示器跨屏迁移、100%/125%/150% 动态缩放切换。

## 本地正式安装切换与产物校验

- **正式安装目录**：`D:\专用工具\轻阅\应用`（静默安装退出码 `0`）。
- **版本与载荷核验**：`Qingyue.exe` 文件版本 `0.6.7.6`（SHA256：`FDC63A3BDE30A6A6624172FFCA8EC5FDC5A51BB50E5D7A76845E4EF5B6A49068`）；自包含载荷 **265/265 个文件逐字节 SHA256 一致**（0 失配）；系统卸载登记 `0.6.7 (Windows 构建 6)`。
- **用户数据与样本保护**：`%LOCALAPPDATA%\Qingyue`（11 个文件）与 `D:\专用工具\轻阅\cf.md`（SHA256：`0178D5E5E4F7AC97747137C11F15AA04571A42D35A12D36E4AB86EF7F20BB3D4`）安装前后逐字节一致。
- **安装后冒烟**：使用隔离数据目录运行 `D:\专用工具\轻阅\应用\Qingyue.exe` 打开 `cf.md`，窗口标题 `cf.md · 轻阅`，正常关闭退出码 `0`。
- **本地保留安装包**：`D:\专用工具\轻阅\轻阅-0.6.7-Windows构建6-x64-setup.exe`（`44,994,350` 字节，SHA256：`04013DA3D0051147161259535EA07A187B35D61925AC24DA12ADCE253DC273C4`），旧构建 5 安装包已移除。

## 实机截图

![书房双栏续读与摘录卡](Windows0.6.7-build6-images/home-dark-dual-column.png)

![阅读视图深色圆角细滚动条](Windows0.6.7-build6-images/reader-dark-modern-scrollbar.png)

![设置页三栏与七套五色条主题卡](Windows0.6.7-build6-images/settings-theme-cards.png)

![设置页四款大图标卡片](Windows0.6.7-build6-images/settings-icon-cards.png)

![设置页阅读排版与行号换行选项](Windows0.6.7-build6-images/settings-reading-layout.png)
