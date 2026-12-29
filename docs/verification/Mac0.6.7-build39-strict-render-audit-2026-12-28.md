# Mac 0.6.7 build39 渲染专项严格验收

日期：2026-12-28。源码：`7142a2759683a033408c0b28822d76196844ce6a`。范围：build36–39 Markdown/TXT、任务列表/脚注/代码复制、Mermaid、SVG、宽表及导出。按用户要求只检查、记录，没有修复产品代码、修改既有测试或重建既有发布产物。

本专项发现 6 项可复现问题，均不涉及源文件被改写；其中 PDF 正文字形及图表上下翻转已通过安装版原生菜单导出文件栅格化确认。建议本轮渲染验收判为“有问题，未通过”。全量自动化结果由主验收报告汇总；各问题的原生窗口端到端边界在下文明确标注。

## 1. P2：混合本地图片时，打印输入跳过图形纸宽约束（宽 SVG 已复现）

位置：`开发空间/Sources/ReaderWindow+DiagramsAndExport.swift:302`、`:320`、`:325`、`:413`。

已复现输入：Markdown 同时包含宽 SVG（例如1000×100）和一张已经加载完成的本地图片，进入 PDF/打印共用的打印输入构造方法。Mermaid 也经过同一附件缩放分支，但本次未单独做宽 Mermaid 探针。

已证实：调用原样摘取的 `buildPrintableAttributedString`，A4 正文宽507.28pt，期望附件最大491.28pt。同一1000px SVG，不带已载入本地图片时返回491.28pt；带一个已载入本地图片时返回680pt。函数在复制本地图片后 `return mutable`，因此没有执行其后的统一附件缩放。PDF 绘制实现的裁剪区宽度为正文宽加8pt（515.28pt），小于该附件的680pt bounds；本次只确认打印输入对象超宽，尚未端到端验证这份混合文稿的实际 PDF 裁剪或打印机输出。探针使用真实 ReadingDocument、SVG渲染器和 ReadingImageAttachment；与问题6已完成的普通文稿 PDF 端到端验证分开计证据。

证据：日志 `PRINT without-loaded-local-image: graphicWidths=[491.28]` 对比 `PRINT with-loaded-local-image: graphicWidths=[680.0]`。示例：

~~~~text
<svg width="1000" height="100"><rect width="1000" height="100" fill="red"/></svg>

![photo](photo.png)
~~~~

## 2. P2：嵌套在示例代码围栏内的 Mermaid 被错误渲染，示例源码在阅读视图消失

位置：`开发空间/Sources/ReaderWindow+DiagramsAndExport.swift:29`、`:45`、`:89`。

复现：打开以下 Markdown 的阅读视图。外层四个反引号明确表示一段 Markdown 示例代码，内层 Mermaid 应作为字面文本展示。

~~~~~markdown
````markdown
```mermaid
flowchart LR
A --> B
```
````
~~~~~

实际：基础 Markdown 渲染正确保留了内层围栏和源码；后置 Mermaid 阶段仍扫描原始全文，产生1个图表附件、0条提示，将这段示例源码替换为图。控制组中的普通 Mermaid 同样产生1个图表附件。该错误会传入阅读与导出使用的相同图表处理函数。

证据：日志 `CASE nested-literal: attachments=1 notices=0`；BASE 含 `` ```mermaid\nflowchart LR\nA --> B\n``` ``，RESULT 仅含附件字符。

## 3. P2：编辑与预览分屏滚动后，后续代码块没有语言/复制浮层

位置：`开发空间/Sources/ReaderWindow.swift:1488`、`:1490`；`开发空间/Sources/ReaderPresentation.swift:178`。

复现路径：长 Markdown 含多个相隔超过一屏的代码块；进入编辑与预览分屏，向下滚动到初始可视区之外的代码块。代码浮层按当前可视范围按需创建，但 `scrolled` 只有在 `reading == true` 时刷新浮层；分屏处于编辑态，跳过该刷新。

安装版原生窗口端到端已确认：

1. 在 `/Applications/轻阅.app` 打开验收样本 `strict.md`，点击“编辑原文”，再点击“分屏编辑”。
2. 读取实际 AX 控件树：右侧为描述“阅读区”的文本区，其滚动条值为0。
3. 通过 System Events 将右侧滚动条值设为1，读取回值为1。末尾 Python 代码 `print("END-BLOCK-验收")` 出现在右侧可视区，但没有语言标签和“复制”按钮。
4. 对照：点击“返回预览”，将阅读区滚动条设为1。同一个末尾代码块出现 `PYTHON` 和“复制”浮层。

原生操作由主验收代理完成，本专项只读核查脚本、AX 返回和截图，未抢占 UI。分屏缺失与阅读模式正常的对照截图分别为[分屏末尾](Mac0.6.7-build39-strict-render-evidence-2026-12-28/split-scroll-end.png)、[阅读模式末尾](Mac0.6.7-build39-strict-render-evidence-2026-12-28/reading-scroll-end.png)。[源文样本](Mac0.6.7-build39-strict-render-evidence-2026-12-28/strict-native-source.md)中 Python 语言标记存在，因此不是缺少语言标记导致。

原生操作和原始返回已归档在 `Mac0.6.7-build39-strict-render-evidence-2026-12-28/`：`ui-edit-split.js`、`ui-split-inspect.js`、`ui-split-scroll.js`、`ui-reading-end.js` 及各自的 `*-result.json`。脚本记录本次实际进程 PID，留作证据；复跑需重新观察并选择当前应用进程。

另有控件层独立证据：用原样 ReadingTextView 和 NSScrollView、20个代码块构造无窗口探针，初始可视区浮层1个；滚动1800pt且遵循分屏的“不调用刷新”分支后，可视浮层0个；显式调用刷新后立即恢复1个。该控件探针未创建 NSWindow。

现有 `Build39VisualAndReadingTests.swift:291` 只检查初始位置的一个代码块并点击复制，没有滚动或分屏场景，不能捕获该问题。

## 4. P3：合法的更长 Markdown 闭围栏使 Mermaid 静默降级为源码

位置：`开发空间/Sources/ReaderWindow+DiagramsAndExport.swift:29`。主 Markdown 围栏逻辑支持“闭围栏长度大于或等于开围栏”，但图表正则用反向引用要求二者完全相等。

复现：

~~~~~markdown
```mermaid
flowchart LR
A --> B
````
~~~~~

实际：0个图表附件、0条提示，仅显示 `flowchart LR` 和 `A --> B`；将闭围栏改为三个反引号即可产生1个附件。基础 Markdown 渲染已经把四反引号识别为有效闭围栏。

## 5. P3：名称以 mermaid 开头的其他代码语言被错误当成图表

位置：`开发空间/Sources/ReaderWindow+DiagramsAndExport.swift:29`。

复现：

~~~~markdown
```mermaid-example
flowchart LR
A --> B
```
~~~~

实际：1个图表附件、0条提示；应为语言标记 `mermaid-example` 的字面代码。正则在 `mermaid` 后接受任意非换行内容，没有核对完整代码语言标记。与问题2、4属于同一识别入口的不同失败输入。

## 6. P1：导出 PDF 的正文字形、标题、页眉页脚及图表上下翻转

位置：`开发空间/Sources/ReaderWindow+DiagramsAndExport.swift:394`、`:403`、`:404`、`:407`、`:410`、`:432`。实际菜单导出于 `:461` 调用同一 `exportPDFData()`。

安装版端到端复现：主验收代理在 `/Applications/轻阅.app` 打开 `本机验收/0.6.7-Mac构建39-strict/fixtures/strict.md`，通过实际文件菜单和存储对话框导出 `strict-native-export.pdf`。本专项只读渲染该 PDF 的前两页：第一页的中英文正文、标题、代码、表格、页眉页脚全部上下翻转；第二页 Mermaid 整图也上下颠倒，参与者位于底部。PDF 共14页、A4，导出命令本身没有报错。

另有独立数据路径复现：使用真实 ReaderWindow 产品方法导出普通 Markdown，标题 `# MODIFIED`，正文重复 `正文内容。`。安全专项的隔离探针直接执行 `let pdfData = try reader.exportPDFData()` 并写入 PDF，没有修改产品方法，没有设置 NSGraphicsContext、CGContext、CTM 或翻转选项。

实际：导出成功，可被 PDFKit 解析为 216 页，但 Poppler 对第一页和第二页栅格化后，标题、中文正文、文件名页眉、页码字形均上下翻转。每行的空间位置仍从上到下排列，字形本身为竖直镜像；这是可见导出损坏，不是只有提取顺序异常。PDFKit 同时将 `MODIFIED` 提取为 `DEIFIDOM`，将 `正文内容。` 提取为 `。容内文正`。

对应实现先构造 `NSGraphicsContext(cgContext: cgContext, flipped: false)`，然后对 CG 上下文执行 Y 轴负缩放，再使用 NSString 和 TextKit 绘制文字。这里只记录相关实现和结果，未修复或更改绘图方式。

证据：

- 安装版菜单导出的[实际 PDF](Mac0.6.7-build39-strict-render-evidence-2026-12-28/strict-native-export.pdf)，SHA-256 `5adb3957f3e38e8619f394b322c410826180431e7ede6cfb0a8f08849565248a`；[对应源文](Mac0.6.7-build39-strict-render-evidence-2026-12-28/strict-native-source.md)。
- 安装版 PDF 独立渲染：[第1页](Mac0.6.7-build39-strict-render-evidence-2026-12-28/native-export-01.png)、[第2页](Mac0.6.7-build39-strict-render-evidence-2026-12-28/native-export-02.png)。`pdftoppm` 退出码0，无错误输出。
- 原始实际导出文件：[race-export.pdf](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/race-export.pdf)，SHA-256 `1342e40c47f2b0891db65689e8979ea61c9e6bf211a6635e554c6b34a704d733`。
- 独立 Poppler 渲染：[第1页](Mac0.6.7-build39-strict-render-evidence-2026-12-28/race-export-001.png)、[第2页](Mac0.6.7-build39-strict-render-evidence-2026-12-28/race-export-002.png)。命令为 `pdftoppm -f 1 -l 2 -r 110 -png <PDF> <前缀>`，退出码0，无错误输出。
- 产品调用探针、PDFKit 提取和复现脚本均保存在 `Mac0.6.7-build39-strict-safety-evidence-2026-12-28/`；PNG 校验清单在 `Mac0.6.7-build39-strict-render-evidence-2026-12-28/manifest.json`。
- 本项同时覆盖真实产品数据路径和安装版原生菜单/保存面板端到端输出；原生 UI 操作由主验收代理完成，本专项未抢占 UI。

## 证据及方法

- [运行日志](Mac0.6.7-build39-strict-render-probe-2026-12-28.txt)。
- [小型探针源码、4份结果JSON及重跑说明](Mac0.6.7-build39-strict-render-evidence-2026-12-28/probe/README.md)已归档，未包含二进制或 ModuleCache。
- 探针目录：`开发空间/build/strict-probes/render-audit/`，含 `run.sh`、源码输入/结果JSON、二进制和 `manifest.json` 源文件SHA256。
- 重跑：`zsh 开发空间/build/strict-probes/render-audit/run.sh`。
- 最初的渲染/打印/浮层摘取探针中，`NSApplication` 设为 `.prohibited`，未创建任何 NSWindow、未操作应用菜单、未改偏好和用户文档。问题3和6随后补充的安装版原生 UI 证据由主验收代理提供，操作范围及样本如各项所述。
- 产品 core 文件原样编译；`renderDiagramsInto`、`buildPrintableAttributedString` 和 ReadingTextView 原样摘取到探针容器以避免创建完整应用。打印探针用最小 ReaderTab 容器及纸色主题palette；真实 Markdown/SVG/图像附件类型和打印分支保持原实现。打印及分屏的端到端边界在各问题中明确标注。

## 重要覆盖缺口

1. Mermaid 后置识别与 Markdown 围栏上下文的一致性：外层围栏、语言全名、更长闭围栏、多个相邻图、超限降级。
2. 超过24k字符异步Markdown的“退出阅读后编辑、旧结果重新进入缓存”竞争已由[安全专项 S-01](Mac0.6.7-build39-strict-safety-audit-2026-12-28.md)动态确认，不在本专项重复计数；快速切页、改变字号/主题等其他竞争路径仍需扩大覆盖。
3. 分屏滚动后代码复制浮层缺失已确认；同步滚动的其他位置、缩放窗口后的浮层位置、复制含CRLF及尾换行的代码源串仍需扩大覆盖。
4. 本地图片+宽SVG/Mermaid+宽表的混合PDF/打印；现有PDF专项主要断言文件签名、可解析、多页，不能证明页边无裁剪，也未捕获本次已确认的正文字形翻转。
5. 脚注多定义顺序、重复/未引用定义、续行、围栏与SVG上下文、鼠标点击目标、导出HTML后的脚注跳转语义。现有build39测试只覆盖一个正常脚注的属性/tooltip，未验证实际点击和HTML锚点。
6. 已阅读 InlineSVGTests 与 RichReadingTests：SVG允许列表/拒绝路径、预算、字面代码隔离、宽表/本地图/自包含分享有专项基础覆盖。本次没有在上述普通路径另行确认新缺陷；不能据此断言所有视觉场景通过。
