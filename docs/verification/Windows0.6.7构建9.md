# Windows 0.6.7 / 构建 9：对齐 Mac 构建 36、37 验收记录

- **记录日期**：2026-12-27
- **验证主机**：`LIUXINSHENG`（Windows 11 / `Microsoft Windows NT 10.0.26300.0`，.NET SDK `10.0.400`，主显示器 `2560×1440`，`96 DPI / 100%` 缩放，真实交互桌面）
- **开发分支**：`windows`
- **Windows 基线提交**：`d7954ab`
- **Mac 对齐参考提交**：`5a5877d`（涵盖 `4c78896` 构建 36 与 `5a5877d` 构建 37）
- **正式版本号**：产品版本 `0.6.7+windows-build.9` / 文件版本 `0.6.7.9` / 系统卸载登记 `0.6.7 (Windows 构建 9)`

---

## 一、本轮恢复执行中发现并修复的回归项

1. **`Qingyue.ImageTests` 3 项旧契约断言更新**：
   - **原因**：构建 9 对齐 Mac 构建 36，Mermaid 渲染成功后默认折叠源码段落（失败时自动保留源码，搜索命中源码时由 `RenderedReading.RevealDiagramSource` 按需展开并重建映射），而 `Qingyue.ImageTests` 中 3 处既有测试仍断言渲染成功后始终直接展示源段落。
   - **修复文件**：
     - `开发空间/Windows/tests/Qingyue.ImageTests/Program.cs`（`DiagramSource`：验证成功渲染默认折叠、`RevealDiagramSource` 展开后精确命中、解析失败保留源码、分屏不额外展开）
     - `开发空间/Windows/tests/Qingyue.ImageTests/ResizeTests.cs`（`RichContentResize`：验证初始折叠，按需展开后多次宽窄缩放不重建文档与图片且映射完整）
     - `开发空间/Windows/tests/Qingyue.ImageTests/PresentationTests.cs`（`ReadingPresentation`：验证富阅读初始折叠，按需展开后字号/宽度呈现切换不破坏查找映射）
   - **附带文档同步**：`开发空间/Windows/README.md` 安装器示例文件名由构建 5 更新为构建 9。
2. **宽屏 Markdown / CSV 多列表格自适应铺满与防挤压列宽优化**：
   - **问题**：2560px 等大屏使用默认 `720px` 栏宽阅读 5～7 列宽表格时，左右留白过大、列内容过度折行，且首列序号（如 `10`、`11`）被挤拆成两行。
   - **修复**：`ReadingRenderer.cs` 新增 `DesiredTableWidth` 附加属性与 `EffectiveReadingWidth`，遇到 5 列及以上（或大屏 ≥ 1200px 下的 4 列宽表）时自动按表格理想宽度放宽版心至左右各留 `32px` 边距（普通 2～3 列短表与纯文章保持默认 720px 居中版心）；`MarkdownPreview.cs` 对 5 列以上宽表采用紧凑水平内边距（`10px`）并提升最小列权重下限。
   - **回归测试**：`Qingyue.ImageTests/TableLayoutTests.cs` 新增 `WideMultiColumnTableExpands`（34/34 通过），验证 2200px 视口下 7 列表格扩展至 `2136px` 且序号 `10` 单行显示不折行。

---

## 二、全量自动化测试结果（19/19 套全部退出 0）

执行命令：`pwsh -NoProfile -File 开发空间/Windows/scripts/test.ps1 -Configuration Release`  
编译结果：`Qingyue.Windows.slnx`（21 个项目）Release 生成 **0 警告、0 错误**；版本检查通过（产品 `0.6.7` · Windows 构建 `9` · 文件 `0.6.7.9`）。  
总计：**1,276 条 PASS，0 条 FAIL，退出码 0**。

| 序号 | 测试套件 | 退出码 | 结果摘要 |
|---:|---|---:|---|
| 1 | `Qingyue.FileTests` | `0` | 30/30 passed（含 Big5 / Shift-JIS / CP1252、50 MiB 尾部只读与 300 MiB 拒绝） |
| 2 | `Qingyue.TextTests` | `0` | 48/48 passed（含 TXT 上下文选区整理、续号性能与范围替换） |
| 3 | `Qingyue.UITests` | `0` | 511 项通过（追加 `$env:QINGYUE_TEST_PDF="1"` 专项复测 **512/512 通过**，退出码 `0`） |
| 4 | `Qingyue.EditingTests` | `0` | 145 passed, 0 failed（含选区保留、行操作、空白符、选区替换） |
| 5 | `Qingyue.MarkdownTests` | `0` | 53/53 passed（含多级引用、列表悬挂缩进、围栏代码高亮、CSV 表格模型） |
| 6 | `Qingyue.SequenceTests` | `0` | 29/29 passed（含流程图 `subgraph`/链式连线、时序图 `alt/else/opt/loop` 与激活条） |
| 7 | `Qingyue.MermaidViewTests` | `0` | 16 passed, 0 failed |
| 8 | `Qingyue.ReadingTests` | `0` | 80 passed（含搜索高亮与窗口缩放） |
| 9 | `Qingyue.ImageTests` | `0` | 34/34 passed（含 Mermaid 折叠/按需展开、7 列宽表大屏自适应与缩放/呈现映射） |
| 10 | `Qingyue.ClipboardTests` | `0` | 61/61 passed（含图文复制与 HTML 内嵌导出） |
| 11 | `Qingyue.InstanceTests` | `0` | 15/15 passed |
| 12 | `Qingyue.ExternalChangesTests` | `0` | 96 passed, 0 failed |
| 13 | `Qingyue.NavigationTests` | `0` | 58 passed |
| 14 | `Qingyue.RecoveryTests` | `0` | 20 passed, 0 failed（隔离夹具） |
| 15 | `Qingyue.ReaderExperienceTests` | `0` | 19/19 passed |
| 16 | `Qingyue.AnnotationTests` | `0` | 17 项全部通过 |
| 17 | `Qingyue.ReadingOutcomeTests` | `0` | 55 项全部通过（含 4 套主题与 Mac 36 色板逐令牌一致校验、旧主题迁移、批注筛选） |
| 18 | `TextPositionTests` | `0` | 5/5 passed |
| 19 | `WpfAudit` | `0` | 0 failures |

### 附加专项测试

| 专项验证 | 退出码 | 结果摘要 |
|---|---:|---|
| 实际发布 EXE 生命周期测试（`test-resume-lifecycle.ps1 -CaptureScreenshots`） | `0` | **43/43 项通过**：含 4 份隔离样例、二进程拉起、正常关闭与三次重启续读、原文件字节未变 |
| 本机 Edge PDF 导出验证（`$env:QINGYUE_TEST_PDF="1"`） | `0` | 原文保护校验通过，中文样本导出 3 页 A4（第 1–125 行分页规整、矢量文字可提取） |
| 安装器静态契约检查（`test-installer-contract.ps1`） | `0` | **14/14 项通过** |
| 安装器目录选择检查（`test-installer-directory.ps1`） | `0` | **10/10 项通过** |
| 安装器主题与进度页检查（`test-installer-theme.ps1`） | `0` | **19/19 项通过，0 失败**（私密桌面，无桌面切换） |
| 安装器集成检查（`test-installer.ps1`，隔离 `QingyueInstallerTest`） | `0` | **25/25 项通过**（覆盖安装、防降级、文件占用拦截、卸载保留数据、真实用户数据零变化） |

---

## 三、真实桌面实机验证与 Mac 对照

全部实机打开均通过 `QINGYUE_SUPPORT_DIRECTORY` 指向隔离临时配置目录运行，并逐字节核对数据零污染：

- **真实用户数据保护**：`%LOCALAPPDATA%\Qingyue`（10 个文件）实机前后逐文件 SHA256 完全一致。
- **真实用户样例验证**：
  - `D:\专用工具\轻阅\cf.md`（SHA256：`0178D5E5E4F7AC97747137C11F15AA04571A42D35A12D36E4AB86EF7F20BB3D4`）：正式发布 `Qingyue.exe` 打开、目录层级与列表渲染正常，正常 `WM_CLOSE` 退出码 `0`，原文件字节零变化。
  - `D:\专用工具\轻阅\错误样例\cf.md`（SHA256：`B4F88A4B08D4EA34967163E33D55918A334C2EDA72F5D20C2D7FAA9DBC2525FF`）：异步排版进度条与取消入口正常显示，正常关闭退出码 `0`，原文件字节零变化。
- **Mac 构建 36 / 37 视觉与功能对照结果**：
  - **4 套精选主题（经典/暖纸书页/竹影柔绿/素墨极简）**：`ReaderTheme.cs` 8 组明暗色板 HEX 与 Mac 构建 36 定稿表完全一致，设置页 2×2 卡片网格与实时预览正常。
  - **Markdown / 深色 SVG / Mermaid / CSV**：实机确认 `>>` 多级双竖线引用、深色模式下内嵌 SVG 自动映射柔和暗底画布与高对比前景、Mermaid 成功渲染后折叠源码、CSV 原生表格数值列右对齐及自动列目录。
  - **书房、文件库与批注面板**：双栏续读卡（含上次读到这里摘录与精确行号）、统一文件页与五色批注筛选面板布局与对比度均符合参考图集。
  - **超大文件尾部只读保护**：窄窗口下顶栏“复制为可编辑副本”主按钮、底栏只读尾部 8 MiB 状态及编辑/替换禁用均已实机核对。

### 实机截图证据

![书房首页 · 经典深色（发布版 EXE 三次重启后）](Windows0.6.7-build9-images/home-classic-dark.png)

![书房首页 · 竹影柔绿浅色](Windows0.6.7-build9-images/home-celadon-light.png)

![设置页 4 套精选主题 2×2 卡片 · 暖纸书页浅色](Windows0.6.7-build9-images/settings-4themes-coffee-light.png)

![Markdown 深色自适应内嵌 SVG、多级引用与 Mermaid 折叠源码](Windows0.6.7-build9-images/reader-svg-mermaid-dark.png)

![CSV 原生表格预览与数值列右对齐 · 素墨极简浅色](Windows0.6.7-build9-images/reader-csv-paper-light.png)

![批注五色与关键词筛选面板](Windows0.6.7-build9-images/annotation-filter-dark.png)

![超大日志尾部 8 MiB 只读保护与可编辑副本按钮（窄窗）](Windows0.6.7-build9-images/readonly-tail-narrow.png)

![真实文档 cf.md 发布版 EXE 实机阅读](Windows0.6.7-build9-images/cf-real-dark.png)

![本机正式切换后 D:\专用工具\轻阅\应用\Qingyue.exe 实机冒烟](Windows0.6.7-build9-images/installed-exe-smoke.png)

![2200px 宽屏 7 列 Markdown 表格自适应铺满实机渲染](Windows0.6.7-build9-images/wide-7col-table-dark.png)

---

## 四、正式产物清单、本机切换与校验信息

| 产物 | 路径 | 大小（字节） | 文件/载荷说明 | SHA256 |
|---|---|---:|---|---|
| 正式安装器 | `轻阅-0.6.7-Windows构建9-x64-setup.exe` | `45,017,955` | NSIS 3 Solid32 压缩（未代码签名），含 `265` 个载荷文件 | `49EB0129894647B8956F1CEC6A512809E416E937166E7ADBBCE50716BF3BE49A` |
| 主程序 | `交付产品/轻阅-Windows-x64/Qingyue.exe` | `237,056` | 文件版本 `0.6.7.9`，载荷共 `265` 个文件（`140,887,003` 字节） | `E02EBE16712602E7EAF018DC6D7E76B5A6372217E1782050B03661026D19061F` |
| 主程序集 | `交付产品/轻阅-Windows-x64/Qingyue.dll` | `2,362,880` | .NET 10 WPF 主逻辑 | `B99805F9D169CFF64E967E564E15175ADC4F731CECA261E81BA1B7AEDADE6656` |
| 便携压缩包 | `交付产品/轻阅-0.6.7-Windows构建9-x64.zip` | `63,981,163` | 自包含 win-x64 便携包（保留 `zh-Hans` 与中性资源） | `88A0FF9C4ADE7A6E66AFEE32CEFF7BFB694960BAA814429B1C0FAECCB58D60A6` |

### 本机正式安装切换核验

- **安装目录与退出码**：静默升级至 `D:\专用工具\轻阅\应用`（`/S /D=D:\专用工具\轻阅\应用`），退出码 `0`。
- **载荷逐字节校验**：`D:\专用工具\轻阅\应用` 与发布目录 **265/265 个文件 SHA256 逐一匹配（0 失配）**；`Qingyue.exe` 文件版本 `0.6.7.9`（SHA256：`E02EBE16712602E7EAF018DC6D7E76B5A6372217E1782050B03661026D19061F`）。
- **系统卸载登记**：`HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\Qingyue` 已更新为 `DisplayVersion = 0.6.7 (Windows 构建 9)`、`InstallLocation = D:\专用工具\轻阅\应用`。
- **根目录安装包替换**：已保留 `D:\专用工具\轻阅\轻阅-0.6.7-Windows构建9-x64-setup.exe`（SHA256 一致），移除旧版 `轻阅-0.6.7-Windows构建8-x64-setup.exe`。
- **安装后冒烟与用户数据保护**：直接运行 `D:\专用工具\轻阅\应用\Qingyue.exe`（隔离配置）打开 `D:\专用工具\轻阅\cf.md`，正文与目录渲染正常，正常 `WM_CLOSE` 退出码 `0`；`%LOCALAPPDATA%\Qingyue`（10 个文件）与 `D:\专用工具\轻阅\cf.md` 切换前后逐字节 SHA256 零改动。

---

## 五、未执行项（NOT_RUN）

1. **系统打印对话框实际纸张/虚拟打印机出纸（`NOT_RUN`）**：已验证本机 Edge A4 PDF 导出与 `PrintOrExport` 编译路径，未在实机触发物理/虚拟打印机输出。
2. **安装器 GUI 卸载彻底清理选项（`NOT_RUN`）**：`test-installer.ps1` 覆盖静默安装与保留数据卸载（25 项），GUI 勾选彻底清理用户数据选项未实机点击（已由静态契约与 `safety.cpp` 单测覆盖）。
3. **非 100% DPI 缩放（125%/150%/200%）与第二物理显示器跨屏迁移（`NOT_RUN`）**：本次实机为单屏 `2560×1440`、`100%` 缩放。
4. **代码签名（`NOT_RUN`）**：当前无代码签名证书，安装包状态为 `NotSigned`。

---

## 六、兼容性与已知差异提示

- **快捷键变更**：`Ctrl+K` 调整为“快速打开 / 命令面板 / 章节跳转”；Markdown 插入链接调整为 `Ctrl+Alt+K`。
- **PDF 导出依赖**：直接导出 A4 PDF 使用本机已安装的 Microsoft Edge（headless 隔离配置），无 Edge 时提示改用系统打印导出。
- **字面 Tab 宽度差异**：TXT 编辑输入 `Tab` 插入两空格，原有字面 Tab 字符的可视宽度仍沿用 Windows 原生制表位（与 Mac 两列制表位存在平台差异，原文件字节完整保留）。
