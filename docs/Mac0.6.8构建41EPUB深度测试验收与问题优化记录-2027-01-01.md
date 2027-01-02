# 轻阅 Mac 0.6.8 / 构建 41 EPUB 深度测试验收与问题优化完整报告

- **验收日期**：2027-01-01（UTC+8）
- **版本范围**：旗舰版 `0.6.8` / Mac 构建 `41`（工作区基于 `mac` 分支 `e5158ce` 之上的未提交 EPUB 接入实现）
- **测试环境**：macOS `13.7.8`（Build `22H730`），Intel `x86_64`，Apple Swift `5.8.1`（`swiftlang-5.8.0.124.5`）
- **样例出版物**：`“错误”的行为 — 理查德・泰勒.epub`（2,717,643 bytes）
- **交付与安装对象**：`交付产品/轻阅-macOS-0.6.8/轻阅.app`、`交付产品/轻阅-macOS-0.6.8-交付.zip`、`/Applications/轻阅.app`
- **操作原则**：仅审查、测试、实证与归档记录，**未修改任何业务源码、既有测试、脚本、配置或交付产物**。

---

## 一、验收结论总览

| 维度 | 结果 | 说明 |
| --- | --- | --- |
| 默认自动化回归（`test.sh`） | **通过（57/57 套，exit 0）** | 明确报告 **14,800 checks**（另有 `FileCoreTests` 40 groups），编译无错误 |
| 实际书 EPUB 专项（`--book`） | **通过（754 checks，exit 0）** | 覆盖《“错误”的行为》全部 60 个 spine 页、43 个图片附件、中段与长图位置恢复 |
| 交付包与安装版一致性（`check-artifact.sh`） | **通过（exit 0）** | universal（`x86_64` + `arm64`）、ad-hoc 签名、SHA-256 及 ZIP 解包核验通过 |
| 深度边缘与真实兼容性复验 | **不通过（建议修复 P1 后放行）** | 共实测确认 **12 项产品问题（3 项 P1 阻断、6 项 P2 功能/集成、3 项 P3 体验/边界）**，另梳理 **4 大类 16 项可优化项** |

> **核心结论**：当前实现已较好跑通单本特定样例书（UTF-8 无 HTML 命名实体、无字体混淆、无重复章名）的只读解析、图文展示、书内链接及基础位置恢复主链路；但面对真实世界的通用 EPUB 出版物（重名章节、HTML 命名实体、`META-INF/encryption.xml` 字体混淆、单文件多章 TOC）、异常存储保护态以及与轻阅主应用（Finder 关联、文件库、工作区、阅读主题与设置）的融合仍存在多处高风险缺陷，**不建议未经 P1 修复直接作为通用稳定版发布**。

---

## 二、被验收代码范围与真实样例结构分析

### 2.1 本轮 EPUB 接入变更清单

- **新增核心源码（3 个）**：
  - `开发空间/Sources/EPUBBook.swift`（630 行）：本地只读 EPUB 2/3 容器解析、动态加载系统 `libarchive`、安全路径与 XML 实体防护、OPF/NAV/NCX 解析与回退章名生成。
  - `开发空间/Sources/EPUBReadingStore.swift`（343 行）：`EpubReading.json` 同步持久化、指纹防旧回调写回、损坏文件隔离与不可读文件保护态。
  - `开发空间/Sources/EPUBReaderWindow.swift`（622 行）：原生只读 `NSTextView` 阅读窗口、XML 章节渲染、图片缩略图解码、书内链接与锚点跳转、滚动位置与长图比例恢复。
- **修改既有源码与配置（7 个）**：
  - `开发空间/Sources/ReadingHomeCoordinator.swift`（+215/-19）：EPUB 窗口协调、书房/文件库/快速打开集成、退出与移除/重定位链路。
  - `开发空间/Sources/ReaderWindow.swift`（+40/-4）：EPUB 前台全局菜单白名单与保存/关闭/打开路由。
  - `开发空间/Sources/ReadingHomeWindow.swift`（+14/-5）：书房出版物标题与“第几节”位置展示。
  - `开发空间/Sources/ReaderWindow+DiagramsAndExport.swift`（+3/-2）：`quickOpen` 路由兼容。
  - `开发空间/Sources/main.swift`（+11/-4）：冷启动 `presentInitialWindowIfNeeded()` 与异步退出 `prepareToQuit`。
  - `开发空间/Resources/Info.plist`：仅将 `CFBundleVersion` 从 `40` 升级至 `41`（**未添加 `.epub` 文档类型声明**）。
  - `开发空间/scripts/test.sh`：接入 4 套 EPUB 测试。
- **新增测试文件（4 个）**：
  - `EPUBBookTests.swift`、`EPUBReadingStoreTests.swift`、`EPUBReaderWorkflowTests.swift`、`EPUBIntegrationWorkflowTests.swift`。

### 2.2 样例书内部结构剖析（为什么既有测试未能暴露诸多真实问题）

对 `“错误”的行为 — 理查德・泰勒.epub` 做只读静态解包分析：

| 结构指标 | 实际值 | 对验收覆盖盲区的影响 |
| --- | --- | --- |
| ZIP 条目总数 | 111（59 `.html`、1 `.xhtml`、43 `.jpg`、2 `.css`、1 `.opf`、1 `.ncx`、1 `.xml`） | 体积仅 2.7 MB，未能放大多次全包扫描的 $O(N^2)$ 性能问题 |
| 加密/混淆文件 | **无 `META-INF/encryption.xml`** | 未覆盖出版界极其常见的无 DRM 字体混淆 EPUB |
| HTML 命名实体 | **0 处**（全文直接为 UTF-8 字符） | 完全未触发 Foundation `XMLParser` 吞实体/解析失败问题 |
| 章节标题重复 | **0 处重复** | 完全未触发 `NSPopUpButton.addItems(withTitles:)` 自动去重错位 |
| `spine` 与 `toc.ncx` | 60 个 spine 文件 / 48 个两层 NCX 条目（11 个未命名分拆页回退为 `内容 N`） | 未覆盖单文件多章 `#fragment` 目录结构 |
| 语义标签分布 | `p`(1369)、`span`(665)、`a`(327)、`blockquote`(208)、`sup`(117)、`small`(117)、`br`(77)、`img`(42)、`svg`/`image`(1) | 无 `<h1>`–`<h6>`、无 `<table>`、无 `<pre>`/`<code>`、无 `<ul>`/`<ol>`，且 208 处 `blockquote` 渲染与正文无样式区别 |
| 书内链接完整性 | 327 处 `<a>` 链接，0 处断链 | 未覆盖现实 EPUB 中常见个别坏链或外链目录项 |

---

## 三、已通过的基线自动化与产物核验

### 3.1 独立 EPUB 专项测试结果

```text
EPUBBookTests: 71 checks passed
EPUBReadingStoreTests: 5 groups, 27 checks passed
Synthetic EPUB: cover, text, links, boundaries, restoration, resize and rapid changes passed
Actual EPUB: 60 spine pages, 43 native image attachments, middle-chapter save/reopen passed
EPUBReaderWorkflowTests: 754 checks passed
EPUBIntegrationWorkflowTests: 60 checks passed
```

### 3.2 全量回归测试（`bash 开发空间/scripts/test.sh`）

全量 **57/57 套** 全部退出 `0`（总计明确报告 **14,800 checks**，另有 `FileCoreTests` 40 groups），耗时约 19m19s：

| 类别 | 包含套数 | 代表性测试与通过项 |
| --- | --- | --- |
| EPUB 专项 | 4 套 | `EPUBBookTests` (71)、`EPUBReadingStoreTests` (5 groups / 27)、`EPUBReaderWorkflowTests` (合成版 112)、`EPUBIntegrationWorkflowTests` (60) |
| 文件与核心文本 | 16 套 | `FileCoreTests` (40 groups)、`LineIndexTests` (6147)、`TextEditingTests` (1086)、`TextSearchTests` (1050)、`ReadingDocumentTests` (985)、`ThemeTests` (351)、`FormattingParityTests` (291) 等 |
| Markdown / 图表 / 媒体 | 10 套 | `MarkdownTableEditingTests` (207)、`MarkdownListEditingTests` (150)、`RichReadingTests` (111)、`InlineSVGTests` (76)、`MermaidSequenceTests` (75)、`MermaidFlowchartTests` (65) 等 |
| UI / 书房 / 菜单 / 布局工作流 | 22 套 | `PageLayoutWorkflowTests` (645)、`ReadingHomeWindowTests` (534)、`ReaderPresentationWorkflowTests` (389)、`AppearanceParityTests` (316)、`ReadingHomeStateTests` (273)、`LayoutParityTests` (166)、`CloseSafetyWorkflowTests` (160)、`ReaderMenusTests` (104)、`UIWorkflowTests` (98) 等 |
| 历史构建专项回归 | 5 套 | `Build36` (16)、`Build37` (65)、`Build38` (51)、`Build39` (56)、`Build40` (96) |

### 3.3 交付产物与文件完整性校验

执行 `bash 开发空间/scripts/check-artifact.sh` 退出 `0`：
- 架构校验：`x86_64` + `arm64`（universal）通过
- 签名校验：`codesign --verify --deep --strict`（ad-hoc）通过
- ZIP 解包及内部清单/版本/图标资源校验通过

关键文件 SHA-256 核对（验收前后完全一致）：

| 文件 | SHA-256 |
| --- | --- |
| 交付版 `LightReader` 二进制 | `c0e7fa9048d1c3c6a5969036696841444d4aeeff16d204df248fcbee92d6fd6e` |
| 本机 `/Applications/轻阅.app` 二进制 | `c0e7fa9048d1c3c6a5969036696841444d4aeeff16d204df248fcbee92d6fd6e` |
| 交付压缩包 `轻阅-macOS-0.6.8-交付.zip` | `483749b47e9c4bba349c2d2076dd06a3f9a39eaead88614ad1b695bc5b2a3432` |
| 样例书 `“错误”的行为 — 理查德・泰勒.epub` | `0749dc261aec6cb001cd20bc6997cedc9712e03cacec01ff633fb30aa0518534` |

### 3.4 专项正向通过项（排除静态误判）

在隔离探针 `EPUBFormatAudit` 与 `EPUBAuditProbe` 中，以下边界场景已**实测通过**：
1. **流式 ZIP Data Descriptor（bit 3 = `0x0008`，Local Header 长度字段为 0）**：包含手构造存储包与 `/usr/bin/zip -r -` 标准输出流式 Deflate 包，均正常打开并完整读出章节字节（106 bytes）。
2. **中文与空格路径（OPF 含 percent-encoded `href`）**：`OEBPS/my book.opf` + `%E7%AC%AC%E4%B8%80%20%E7%AB%A0.xhtml` → 正常打开并还原为 `OEBPS/第一 章.xhtml`。
3. **ZIP 显式目录条目**：包内含 `META-INF/`、`OPS/` 零字节目录条目时正常打开。
4. **书房无 `EpubReading` 记录时的预览防乱码**：当 `ReadingList.json` 存在某 `.epub` 而 `EpubReading.json` 无记录时，书房后台回退调用 `TextFile.open(url)` 被二进制检测安全拦截，界面显示“暂无可预览的正文。”，未输出 ZIP 二进制乱码。

---

## 四、已确认缺陷详细档案（共 12 项：3 P1 / 6 P2 / 3 P3）

> **分级定义**：
> - **P1（阻断级）**：核心阅读内容丢失/损毁、目录导航严重错乱、界面或退出死锁。
> - **P2（重要级）**：明确可复现的功能缺失、系统集成不符、渲染/布局行为错误。
> - **P3（一般级）**：边界交互瑕疵、视觉细节或文案遗漏。

---

### [E-01 / P1] 同名章节标题导致目录下拉菜单错位、选中空白与末章不可达

- **定位**：
  - `开发空间/Sources/EPUBReaderWindow.swift:160-162`
  - `开发空间/Sources/EPUBReaderWindow.swift:245-247`
- **根因代码**：
  ```swift
  chapterPopup.removeAllItems()
  chapterPopup.addItems(withTitles: book.spine.map { $0.title })
  chapterPopup.selectItem(at: chapterIndex)
  ```
  AppKit 的 `NSPopUpButton.addItems(withTitles:)` 底层调用 `addItem(withTitle:)`，若菜单中已存在同名标题项，**会先删除旧项再追加新项**，导致菜单项数量小于 `book.spine.count`，且所有后续项的索引发生前移错位。
- **最小复现**：构造 4 章 EPUB，标题依次为 `["插图", "正文", "插图", "尾声"]`（现实出版物中常见多个“序言”“插图”“注释”“附录”“后记”或同名分卷页）。
- **实测原始输出**（`EPUBDupTitleCrashProbe`）：
  ```text
  Initial ch0: popup.items=["正文", "插图", "尾声"], selectedIndex=0, selectedTitle=正文
  After goToChapter(3) ('尾声'): popup.selectedIndex=-1, selectedTitle=nil, body=尾声\nD
  After user picks '尾声' from popup (index 2): actual body=插图\nC, expected='尾声\nD'
  After user picks '正文' from popup (index 0): actual body=插图\nA, expected='正文\nB'
  ```
- **影响**：目录与正文完全错位；读到后段章节时顶部目录显示为空白；末章无法通过下拉目录选择。
- **修复建议**：
  不使用 `addItems(withTitles:)`，改为清空 `chapterPopup.menu?.removeAllItems()` 后循环构造 `NSMenuItem(title: chapter.title, action: nil, keyEquivalent: "")`，设置 `item.tag = index` 并通过 `chapterPopup.menu?.addItem(item)` 添加；`chapterChanged(_:)` 中读取 `sender.selectedItem?.tag ?? sender.indexOfSelectedItem`。

---

### [E-02 / P1] HTML 命名实体（`&nbsp;`、`&mdash;`、`&ldquo;`、`&copy;` 等）导致丢字、整章图文全毁或整书无法打开

- **定位**：
  - `开发空间/Sources/EPUBBook.swift:257-273`（`EPUBXML.parse`）
  - `开发空间/Sources/EPUBReaderWindow.swift:448-473`（`EPUBChapterRenderer.render`）
- **根因分析**：
  为防御 XXE，解析器关闭了外部实体解析（`shouldResolveExternalEntities = false`、`externalEntityResolvingPolicy = .never`）。但 Foundation `XMLParser` 仅内置 XML 5 个预定义实体（`&amp;`、`&lt;`、`&gt;`、`&quot;`、`&apos;`）。而绝大多数真实 EPUB 2（XHTML 1.1）与部分 EPUB 3 书籍广泛使用 HTML 命名字符实体（`&nbsp;`、`&mdash;`、`&ndash;`、`&ldquo;`、`&rdquo;`、`&lsquo;`、`&rsquo;`、`&hellip;`、`&copy;`、`&middot;`、拉丁重音字母等）。
- **最小复现与实测原始输出**（Probe 2a、Probe 2b、FormatAudit #6）：
  1. **EPUB 2（含 XHTML 1.1 DOCTYPE）章节**（输入 `<h1 id="top">第一章&mdash;标题</h1><p>第一段内容&nbsp;&ldquo;引号测试&rdquo;&hellip; 版权&copy;2026。</p>`）：
     ```text
     rendered text: "第一章标题\n第一段内容引号测试 版权2026。\n第二段内容，带有一张图片：\n￼\n跳到底部\n底部锚点\n"
     attachments=1 (expected 1), links=1 (expected 1), newlines=6 (expected >=4)
     ```
     **结果**：所有破折号、引号、省略号、版权符、不间断空格被 **静默吞噬丢字**。
  2. **EPUB 3（`<!DOCTYPE html>` 无外部 DTD）章节**（同内容含 1 图、1 链接、多段落）：
     ```text
     rendered text: "第一章&mdash;标题 第一段内容 &ldquo;引号测试&rdquo;&hellip; 版权&copy;2026。 第二段内容，带有一张图片： 跳到底部 底部锚点"
     attachments=0 (expected 1), links=0 (expected 1), newlines=0 (expected >=4)
     ```
     **结果**：`XMLParser` 解析报错（error 111）跌入正则去标签降级路径，**整章所有图片、所有书内链接、所有锚点、所有段落换行全部丢失**，且 `&mdash;` / `&ldquo;` / `&copy;` 原样裸露。
  3. **`nav.xhtml`（或 `opf`/`ncx`）含 `&nbsp;`**（FormatAudit #6）：
     ```text
     [FAILED/REJECTED] EPUB 内容结构无效：XML 解析失败：The operation couldn’t be completed. (NSXMLParserErrorDomain error 111.)
     ```
     **结果**：**整本书直接无法打开**。
- **修复建议**：
  在送入 `XMLParser` 之前，对文档中的非 XML-5 命名实体做静态白名单映射替换（仅在非 `CDATA` 区域把标准 HTML4/XHTML 命名实体如 `&nbsp;`→`&#160;`、`&mdash;`→`&#8212;`、`&ldquo;`→`&#8220;` 等转为十进制数字字符引用），**全程不启用外部 DTD/实体加载**，既彻底解决实体兼容问题，又保持零 XXE 风险。

---

### [E-03 / P1] `EpubReading.json` 处于只读/不可读保护态时，打开 EPUB 后关窗、回书房、切文件库与退出应用全部死锁

- **定位**：
  - `开发空间/Sources/EPUBReadingStore.swift:79, 162-164`
  - `开发空间/Sources/EPUBReaderWindow.swift:327-330`（`windowShouldClose`）
  - `开发空间/Sources/ReadingHomeCoordinator.swift:93-99, 178-196, 338-350`
- **根因分析**：
  当 `EpubReading.json` 因权限或 I/O 故障启动时无法读取，`EPUBReadingStore` 正确地置位 `unreadableStorageReason` 以防覆盖原文件，之后所有 `store.save()` 必抛 `.protectedStorage`。但 UI 协调层把 `save()` 失败当作可重试的未保存编辑阻断：
  - `windowShouldClose` 捕获异常后返回 `false`，且每次触发 `epub.onError` 弹出阻塞式 `NSAlert(error:).runModal()`；
  - `showHome()` / `showLibrary()` 经由 `saveEPUBBeforeLeaving` 失败时直接中止，不调用 `completion()`；
  - `prepareToQuit` 失败直接回调 `false`，阻止 `⌘Q` 退出。
- **实测原始输出**（Probe 6，`chmod 0000 EpubReading.json` 后打开 EPUB）：
  ```text
  epubVisible=true, windowShouldClose=false, showHome->homeVisible=false, showLibrary->libVisible=false, prepareToQuit=Optional(false), errors=1
  ```
- **影响**：用户被困在 EPUB 窗口内，无法关闭窗口、无法回书房、无法正常退出应用，只能 Force Quit。
- **修复建议**：
  1. 在 `EPUBReadingStore` 暴露 `isStorageProtected: Bool`（或 `unreadableStorageReason != nil`）；
  2. 只读 EPUB 的阅读位置记忆属于辅助元数据（不会丢失用户创作文本），在 `protectedStorage` 状态下：允许正常返回书房、切换文件库、关闭窗口与退出应用，仅在底部状态栏/书房横幅持久提示“阅读记忆处于只读保护态，本次阅读进度未写入”；
  3. 即使普通写入失败，关窗/退出也应提供“放弃保存本次阅读位置并关闭/退出”选项，而非无限阻断。

---

### [E-04 / P2] `Info.plist` 未注册 `.epub` 文档类型，Finder 无法关联打开

- **定位**：
  - `开发空间/Resources/Info.plist:36-85`
  - `操作指导/使用说明.md:36`（声明“通过书房‘打开文件’、`⌘O` 或 Finder 打开本机 `.epub`”）
- **实测结果**：
  `plutil -p` 核验源码与 `/Applications/轻阅.app/Contents/Info.plist`，`CFBundleDocumentTypes` 仅声明了 `文本文件`（`txt/md/json/yaml/...`），**完全缺少 `epub` 扩展名与 `org.idpf.epub-container` UTI**。
- **影响**：Finder 中右键 `.epub` 的“打开方式”不会推荐轻阅、无法设为默认 EPUB 应用、无法直接拖到 Dock 图标由系统派发给应用。
- **修复建议**：
  在 `CFBundleDocumentTypes` 中新增独立条目：`CFBundleTypeName = "EPUB 电子书"`、`CFBundleTypeRole = "Viewer"`、`LSHandlerRank = "Alternate"`、`LSItemContentTypes = ["org.idpf.epub-container"]`、`CFBundleTypeExtensions = ["epub"]`。

---

### [E-05 / P2] 文件库将 `.epub` 误归类为“代码 / 配置”且不显示书名；工作区扫描忽略 `.epub`

- **定位**：
  - `开发空间/Sources/ReadingLibraryWindow.swift:147, 211-220, 247`
  - `开发空间/Sources/WorkspaceScanner.swift:31`
- **实测原始输出**（Probe 7）：
  ```text
  WorkspaceScanner found: ["note.md"]
  Library filter='code' visiblePaths: [".../ws/ws-book.epub"]
  Library row 0 displayed title: ws-book.epub (expected publication title 'Audit Book')
  ```
- **根因分析**：
  1. `ReadingLibraryWindow` 类型下拉框只有 `all / markdown / data / text / code`，且 `code` 分支用排除法 `!["md", "markdown", "json", "jsonc", "yaml", "yml", "txt", "log", "csv"].contains(ext)`，导致 `.epub` 落入“代码 / 配置”；
  2. 列表名称列直接使用 `URL(fileURLWithPath: value.path).lastPathComponent`，未使用 `snapshot.documents[value.path]?.title`；
  3. `WorkspaceScanner.defaultExtensions` 未包含 `"epub"`。
- **修复建议**：
  1. 文件库类型筛选新增 `("EPUB", "epub")`，并从 `code` 排除列表中排除 `"epub"`；
  2. 名称列优先展示 `snapshot.documents[value.path]?.title`，搜索词同时匹配书名与路径；
  3. 评估在 `WorkspaceScanner.defaultExtensions` 加入 `"epub"`（注意配合 `GlobalSearchEngine` 跳过二进制 `.epub` 或避免将其当作纯文本全文替换）。

---

### [E-06 / P2] 正文或 CDATA 含字面 `"<!ENTITY"` 导致整章被误判拒绝渲染

- **定位**：
  - `开发空间/Sources/EPUBBook.swift:262`
  - `开发空间/Sources/EPUBReaderWindow.swift:450`
- **实测原始输出**（Probe 5，正文含 `<![CDATA[<!ENTITY test '1'>]]>`）：
  ```text
  rendered text: "此页的编码或实体声明不受支持。"
  ```
- **根因分析**：代码用粗暴的全文本子串匹配 `!decoded.uppercased().contains("<!ENTITY")` 代替结构化 DTD 检查，导致介绍 XML、HTML 或安全知识的技术类书籍整章无法阅读。
- **修复建议**：
  仅在 `<!DOCTYPE ... [...]>` 声明区间内拒绝 `<!ENTITY`，或完全交由 `XMLParserDelegate` 的 `foundInternalEntityDeclarationWithName` / `foundExternalEntityDeclarationWithName`（在 `shouldResolveExternalEntities = false`、`externalEntityResolvingPolicy = .never` 下安全拦截，实测可防 XXE 与十亿笑声攻击）。

---

### [E-07 / P2] `EPUBReadingStyle` 样式未完整落地，且 EPUB 窗口与全局阅读外观/设置完全割裂

- **定位**：
  - `开发空间/Sources/EPUBReaderWindow.swift:314-320, 441-445`
  - `开发空间/Sources/ReaderWindow.swift:878-889`
- **实测原始输出**（Probe 9 + 实机截图 `final-reading.png`）：
  ```text
  Requested fontFamily='Songti SC', actual rendered font='.PingFangSC-Semibold' size=34.8
  Requested theme=.paper, window.appearance=nil, bg=Optional(<CGColor ... ( 0.196078 0.196078 0.196078 1 )>)
  ```
- **具体表现**：
  1. `EPUBChapterRenderer` 仅调用 `NSFont.systemFont(ofSize:)`，完全忽略 `style.fontFamily`；
  2. `applyStyle` 对 `.paper` 与 `.light` 仅把 `window?.appearance = nil`，未设置暖纸/浅色背景与前景色，导致在 macOS 深色模式下默认 `.paper` 主题实际显示为深灰底；
  3. EPUB 窗口无任何字号/行距/主题/版心控件；全局菜单的 `增大字号`、`减小字号`、`切换明暗主题`、`阅读正文宽度` 在 EPUB 前台时全部被 `validateMenuItem` 禁用；在偏好设置面板中修改主题或字号亦不会同步至 EPUB 窗口。
- **修复建议**：
  将 `EPUBReaderWindow` 接入主应用的 `ReaderTheme` / 字体 / 字号 / 行距 / 版心偏好（或支持窗口内独立调节并正确渲染 `fontFamily` 与背景/前景色），同时在 `validateMenuItem` 放行字号、明暗主题与正文宽度命令并路由至 `EPUBReaderWindow`。

---

### [E-08 / P2] 长图（如封面页）阅读中部缩放窗口时跳回图片顶部

- **定位**：`开发空间/Sources/EPUBReaderWindow.swift:205-213`
- **根因代码**：
  ```swift
  func windowDidResize(_ notification: Notification) {
      guard currentBook != nil, !isLayingOut else { return }
      let offset = visibleTextOffset()
      isLayingOut = true
      layoutDocument()
      scrollToTextOffset(offset)
      isLayingOut = false
      updateProgress()
  }
  ```
  构建 41 已在“关闭后重开”路径（`restoreAnchor`）中修复了长图中部共用同一附件字符锚点的问题，但遗漏了 `windowDidResize` 路径。
- **实测原始输出**（Probe 10，600×1400 长图，宽 800→820）：
  ```text
  Tall image scroll before resize: y=622.1999999999999 (maxY=1037.0), after resize: y=30.0
  ```
- **修复建议**：在 `windowDidResize` 中同步记录 `fraction`（当前滚动比例）与 `offset`，重排后调用 `restoreAnchor(at: offset, fraction: fraction)`。

---

### [E-09 / P2] 章节末尾空锚点跳转反回章首

- **定位**：`开发空间/Sources/EPUBReaderWindow.swift:283-290`
- **根因代码**：
  ```swift
  private func scrollToTextOffset(_ offset: Int) {
      guard let container = textView.textContainer, let manager = textView.layoutManager,
            offset >= 0, offset < (textView.string as NSString).length else { restoreFraction(0); return }
  ```
  当锚点位于文档尾部空元素（如 `<div id="end-marker"></div>`、`<a id="bottom"/>`）时，`anchors[id]` 等于 `text.length`，导致 `offset < length` 为假而错误回退至 `restoreFraction(0)`（章首）。
- **实测原始输出**（Probe 11）：
  ```text
  After clicking #end-marker (empty trailing div): y=0.0, docHeight=3538.0
  ```
- **修复建议**：当 `length > 0 && offset >= length` 时应回退至 `restoreFraction(1)`（或夹紧至 `length - 1`），而非 `restoreFraction(0)`。

---

### [E-10 / P3] 冷启动书房状态栏重复百分比且丢失节号；快速打开（`⌘K`）对已开 EPUB 显示文件名且 `isOpen = false`

- **定位**：
  - `开发空间/Sources/ReadingHomeCoordinator.swift:145, 305`
  - `开发空间/Sources/ReadingHomeWindow.swift:331-334`
- **实测原始输出**（Probe 16 & Probe 17）：
  ```text
  Cold-start Home status fields: ["整本进度 100% · 章节位置已保存 · 100%", "章节位置已保存 · 100%"]
  reader.recent contains epub: true
  homeQuickItems for active EPUB: ["title=filename_only_123.epub, isOpen=false, id=path:.../filename_only_123.epub"]
  ```
- **原因与建议**：
  1. 在 `EPUBReadingLocation` 中增加持久化字段 `chapterIndex`、`chapterCount`、`chapterTitle`，使冷启动书房可直接展示 `第 X / Y 节 · 章节名`，避免与 `整本进度 N%` 重复拼接百分比；
  2. 在 `ReadingHomeCoordinator.quickOpen()` 中对 `.epub` 路径去重时优先使用 `epubStore.records`（带书名与真实 `isOpen` 状态），过滤掉 `reader.homeQuickItems` 中的重复 `.epub` 文件名条目。

---

### [E-11 / P3] EPUB 底部状态栏布局无内边距且居中贴边；`关于轻阅` 与书房空态文案漏列 EPUB

- **定位**：
  - `开发空间/Sources/EPUBReaderWindow.swift:117-123`
  - `开发空间/Sources/main.swift:83`
  - `开发空间/Sources/ReadingHomeWindow.swift:328`
- **实测结果**（核验构建 41 实机截图 `final-reading.png`、`final-cover.png`、`final-about.png`）：
  1. `statusField` 直接作为垂直 `NSStackView` 子视图加入（默认水平居中且无 inset/顶部分隔线），视觉上居中紧贴窗口底边并与正文末行几乎重叠；
  2. `关于轻阅` 弹窗仍显示 `TXT · JSON · YAML · Markdown · 配置文件`；书房空态仍显示 `本机文档 · TXT / Markdown / JSON / 配置文件`。
- **修复建议**：
  用带顶部分隔线和 `NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)` 的容器视图包裹 `statusField` 并左对齐（右侧可放字号/主题快捷控件）；同步补齐 `关于轻阅` 与书房空态中的 `EPUB` 字样。

---

### [E-12 / P3] 单文件多章 EPUB 目录下拉框仅 1 项；`<pre>` 代码块换行与缩进丢失

- **定位**：
  - `开发空间/Sources/EPUBReaderWindow.swift:160-161`
  - `开发空间/Sources/EPUBReaderWindow.swift:513-519`
- **实测原始输出**（Probe 12 & Probe 14）：
  ```text
  book.navigation.count=3, book.spine.count=1, popup.numberOfItems=1
  Rendered <pre>: func demo() { print("line 1") print("line 2") }
  <pre> preserves line breaks: false
  ```
- **修复建议**：
  1. 在渲染器中维护 `preDepth` 计数，当 `preDepth > 0` 时保留原始 `\n` 与空格并使用等宽字体；
  2. 目录交互优先基于 `book.navigation` 展开层级条目（支持带 `#fragment` 跳转），同时保留 `spine` 线性上下节翻页。

---

## 五、核验排除项与文档口径观察

以下记录避免误报，并供文档整理参考（不计入 12 项产品缺陷）：

| 项目 | 核验结论 |
| --- | --- |
| 静态怀疑：书房预览缺失 `EpubReading` 记录时会输出 ZIP 乱码 | **已实测排除**（Probe 8）：`TextFile.open(url)` 内置二进制拦截，显示“暂无可预览的正文。”，仅属于无谓读盘的可优化点。 |
| 静态怀疑：同名章节导致 `selectItem(at:)` 直接崩溃 | **已实测修正**（`EPUBDupTitleCrashProbe`）：macOS 13 AppKit 未抛异常退出，而是静默返回 `indexOfSelectedItem = -1`（空白）并造成菜单项全面错位与末章不可达（准确记为 E-01 / P1）。 |
| 文档口径差异：`docs/Mac0.6.8构建41EPUB严格验收-2026-12-31.md` | 该文档记默认 `test.sh` 为“56 套”，本次实跑确认 `test.sh` 实际包含 **57 套**唯一测试（`EPUBBookTests` 等 4 套 + 原 53 套），合计 14,800 checks + FileCore 40 groups。 |

---

## 六、可优化项全景与分阶段路线图

### 阶段 A：兼容性补强（高优先，决定通用 EPUB 打开率）

1. **区分 `META-INF/encryption.xml` 字体混淆与内容 DRM**（Probe 3 实证）
   - 现状：存在 `encryption.xml` 即整书拒开。
   - 方案：解析 `encryption.xml` 中的每个 `<EncryptedData>`；若其 `<EncryptionMethod Algorithm>` 为 IDPF 混淆（`http://www.idpf.org/2008/embedding`）或 Adobe 混淆（`http://ns.adobe.com/pdf/enc#RC`），或者所有 `<CipherReference URI>` 均非 `spine` 章节与图片资源，则允许正常打开并在状态栏提示“已跳过混淆嵌入字体”。
2. **非关键结构瑕疵宽容降级**（Probe 4、FormatAudit #3/#4/#9 实证）
   - `manifest` 中的远程 URL 资源（如外部字体/音视频）若不在阅读链路中，记录跳过而不整书拒开；
   - `nav.xhtml` / `toc.ncx` 存在个别坏链或外链时，过滤失效条目并保留其余有效目录；
   - `spine` 中 `linear="no"` 的非 XHTML 项（如 SVG 封面页）应先判断 `linear` 再检查 `media-type`；对线性 `image/svg+xml` 章节可提取内嵌 `<image>` 或走已有 SVG 渲染管线；
   - `container.xml` 的 `full-path` 直查缺失时尝试百分号解码回退。

### 阶段 B：阅读排版与视觉体验升级（高优先）

3. **主题与排版参数体系打通**：支持暖纸/浅色/护眼/深色主题、字号（`⌘+`/`⌘-`）、行距、版心宽度与自定义字体（`Songti SC` / `PingFang SC` 等）实时切换并持久化，并与 `PreferencesWindow` 联动。
4. **语义标签渲染增强**（Probe 12 与《“错误”的行为》实证）：
   - `<blockquote>`：增加首行/整体左缩进（如 `headIndent = 24, firstLineHeadIndent = 24`）及柔和前景色（样例书有 208 处）；
   - `<em>` / `<i>`：启用斜体 trait 或中文字体强调；
   - `<code>` / `<pre>`：等宽字体 + 浅底色 + 保留 `<pre>` 换行与缩进；
   - `<ul>` / `<ol>` / `<li>`：自动补前缀 `• ` 或 `1. ` 与悬挂缩进；
   - `<h3>`–`<h6>`：区分字号梯度（如 `1.15× / 1.08×`）并增加 `paragraphSpacingBefore`；
   - `<hr>`：渲染水平分隔线；
   - **Calibre 类无 `<h*>` 标题增强**：样例书第 1 章、第 2 章以 `<p class="calibre_4"><span>第1章</span>...</p>` 排版，渲染字号与正文完全一致；可对首段与当前章标题匹配（或匹配 `第N章/节` 模式）的段落做适度加粗/放大。
5. **层级目录侧栏**：基于 `book.navigation` 打造可收起的左侧目录树，保留多级缩进与 `#fragment` 跳转，减少样例书中 11 个“内容 N”占位页对浏览目录的干扰。

### 阶段 C：阅读交互与功能补齐（中优先）

6. **章内 / 全书查找（`⌘F`）**：支持当前章节关键词高亮与跳转，以及全书按章节检索。
7. **跳转返回历史栈（`⌥←` 返回跳转前位置）**：样例书包含 327 处目录/脚注链接（117 处 `<sup>` 脚注），点击跳转后支持返回原阅读位置。
8. **键盘操控与焦点管理**：打开/切章后自动将第一响应者设到 `textView`（防止按空格误点工具栏按钮）；支持快捷键翻章（如 `⌘[` / `⌘]`）。
9. **窗口记忆与拖放打开**：为 `EPUBReaderWindow` 配置 `setFrameAutosaveName("QingyueEPUBWindow")`；为 EPUB 窗口、书房、文件库支持拖放 `.epub` 打开。
10. **开放只读安全命令**：在 EPUB 前台开放“复制文件路径”“在 Finder 中显示”，后续可规划 EPUB 书签/摘录接入全局批注面板。
11. **书房预览短路优化**：`ReadingHomeWindow.updatePreview` 识别 `.epub` 扩展名后，若 `snapshot.documents` 无记录直接展示静态提示，不再后台调 `TextFile.open(url)` 读盘。

### 阶段 D：性能与存储健壮性（中优先）

12. **消除 ZIP 顺序重扫的 $O(N^2)$ 开销**（Probe 13 实证：60 章读取 94.8ms）：目前 `EPUBArchive.read(_:)` 每次读资源都重建 `libarchive` 从头遍历全包。建议解析 Central Directory 记录各条目本地文件头偏移并直接按偏移解压（或增加轻量 LRU 资源缓存），提升大图集/长篇 EPUB 翻页速度。
13. **异步章节渲染与图片解码**：将 `EPUBChapterRenderer` 的 XML 解析与 ImageIO 缩略图解码移至后台队列，主线程先占位后回填，消除多高清图章节切换卡顿。
14. **存储 500 本上限 LRU 淘汰与清理联动**（Probe 15 实证）：满 500 本时按 `lastOpenedAt` 自动淘汰最久未读记录，避免第 501 本 EPUB 无法打开；另明确“清除最近文件与位置”与 `EpubReading.json` 的清理一致性。

---

## 七、建议补充的自动化回归测试用例清单

修复上述问题后，建议在现有 4 套 EPUB 测试中补充以下必测断言：

1. `EPUBReaderWorkflowTests`：
   - 同名章节（如 `["插图", "正文", "插图", "尾声"]`）校验 `popup.numberOfItems == spine.count`、各章切换 `selectedIndex` 精确一致、选择下拉菜单各项命中正确章节（覆盖 **E-01**）。
   - XHTML 1.1 DTD 章节与 EPUB 3 无 DTD 章节中含 `&nbsp;`、`&mdash;`、`&ldquo;`、`&rdquo;`、`&hellip;`、`&copy;` 时，确认字符正确解码且图片、链接、锚点、换行零丢失（覆盖 **E-02**）。
   - 正文及 CDATA 中出现字面 `<!ENTITY` 时正常渲染，同时仍拦截真实 `<!DOCTYPE ... [<!ENTITY ...>]` 攻击（覆盖 **E-06**）。
   - 设置 `fontFamily` 与 `.paper`/`.light`/`.dark` 主题后校验实际字体与背景/前景色生效（覆盖 **E-07**）。
   - 长图中部调用 `windowDidResize` 后校验滚动比例保持（误差 ≤ 2px），不回弹至图顶（覆盖 **E-08**）。
   - 章末空锚点（`offset == text.length`）跳转后滚动至章末而非 `y = 0`（覆盖 **E-09**）。
   - `<pre>` 多行代码块保留换行与等宽字体（覆盖 **E-12**）。
2. `EPUBBookTests`：
   - `nav.xhtml` / `toc.ncx` 含 `&nbsp;` 等常见 HTML 实体正常解析（覆盖 **E-02**）。
   - 仅含 IDPF/Adobe 字体混淆的 `META-INF/encryption.xml` 正常打开；含正文章节加密的 `encryption.xml` 仍拒绝（覆盖优化项 1）。
   - 含单个坏链 TOC / 未使用远程 manifest 资源 / `linear="no"` SVG 项时宽容打开（覆盖优化项 2）。
3. `EPUBIntegrationWorkflowTests`：
   - `EpubReading.json` 权限为 `0000`（保护态）时打开 EPUB，验证可正常关窗、回书房、进文件库及退出应用且不破坏原文件（覆盖 **E-03**）。
   - `ReadingLibraryWindow` 筛选 `epub` 命中且筛选 `code` 不命中、列表显示出版物书名（覆盖 **E-05**）。
   - 冷启动书房不重复显示百分比、快速打开对在读 EPUB 显示书名且 `isOpen == true`（覆盖 **E-10**）。
   - 校验 `Info.plist` 包含 `epub` 与 `org.idpf.epub-container` 声明（覆盖 **E-04**）。
4. `EPUBReadingStoreTests`：
   - 第 501 本打开时按 `lastOpenedAt` 淘汰最久未读记录，不阻断新书打开（覆盖优化项 14）。

---

## 八、验证边界声明

- 本次实测均在 Intel `x86_64` / macOS `13.7.8` 机器上完成；`arm64` 仅通过 universal 交叉编译与产物检查，未在 Apple Silicon 实机运行。
- 未执行 Developer ID 签名与 Apple 公证流程（当前为 ad-hoc 签名）。
- 独立模态安全测试 `ModalSafetyTests` 本轮未重复执行（沿用构建 41 前序记录 23 checks）。
- 本次验收产生的临时编译脚本均位于隔离临时目录，未污染仓库源码与既有测试。
