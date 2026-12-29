# 轻阅旗舰版 0.6.8（Mac 构建 40）修复与功能升级图集

记录日期：2026-12-29。适用版本：**旗舰版 0.6.8 / Mac 构建 40**（分支 `mac`，universal：`x86_64` + `arm64`，macOS 13+）。

本轮基于 [构建 39 严格验收记录](Mac0.6.7构建39严格验收-2026-12-28.md) 完成了**全部 11 项验收缺陷修复**，并落地 **5 项核心功能升级**与 **4 项交互边界强化**，以下 9 张 2x Retina 实机截图均由 [capture-build40-screenshots.swift](../开发空间/scripts/capture-build40-screenshots.swift) 经原生 AppKit 渲染生成，供验收核对与 Windows 端对齐参考。

---

## 一、核心升级与修复清单

### 1. 构建 39 严格验收 11 项缺陷全部修复
- **R-06（P1）PDF 正向导出**：修正 `NSGraphicsContext(cgContext:flipped:true)` 与翻转 CTM 坐标系配对，正文、标题、彩色文字、页眉页码与 Mermaid 图表全部正向输出。
- **S-01（P1）异步渲染缓存一致性**：`ReaderTab` 增加 `contentRevision` 写入 `renderKey`，切回编辑及正文修改均递增 `presentationGeneration`，杜绝旧后台任务回写污染阅读缓存与 HTML 导出。
- **R-01（P2）打印混排纸宽约束**：混合本地图片与宽 SVG/Mermaid 时统一执行 `contentWidth - 16` 纸宽缩放。
- **R-02 / R-04 / R-05（P2/P3）Mermaid 逐行围栏状态机**：隔离外层四反引号示例代码内的字面 Mermaid、支持更长闭围栏、严格匹配 `mermaid` 语言标记（不误识别 `mermaid-example`）。
- **R-03（P2）分屏滚动代码浮层**：分屏右侧滚动与双向同步滚动时实时刷新代码块语言标签与「复制」浮层。
- **S-02 / S-03（P2）写作统计**：超大文档删除落回 30 万阈值内先建立基线不虚增今日字数；Markdown 阅读态选区字数改为按可见正文计算。
- **S-04（P2）UTF-16 尾部只读**：支持文件头 BOM 探测及显式/自动 UTF-16 LE/BE 偶字节与换行对齐，不再误报二进制。
- **S-05（P2）混合换行保存历史**：统一普通保存与混合换行（LF / CRLF）保存收尾路径，同步行边变更基线并记录手动历史快照。

### 2. 五项新功能与四项交互强化
1. **Markdown 选区常用色（无光谱）与加粗**：支持 `⌘⌥B` / 右键 / Markdown 编辑菜单切换 `**...**` 加粗，以及紧凑常用色板确认写入 `<span style="color:#RRGGBB">...</span>`，在阅读预览、编辑高亮、HTML 与 PDF 导出中完整保留；TXT 保持纯文本不被注入标记，并移除编辑区右键中无效的 macOS 系统「字体」子菜单。
2. **多引擎与自定义/AI 网页搜索**：移除系统自动注入的默认百度右键搜索；内置 **谷歌（默认）、维基百科、百度、夸克** 4 个引擎，可在「设置 → 网页搜索」自设默认引擎与新增/编辑/删除自定义搜索或 AI 入口。
3. **分屏右侧搜索、表格内选区右键与 AI 原样复制强化**：
   - 分屏右侧预览选中文字右键时精确绑定右侧选区（不再依赖 `displayedTextView` 错用左侧选区）；
   - Markdown 表格单元格内选中文字后右键保留选区，搜索、加粗与表格子菜单同时可用；
   - 无 `{query}` 占位符的自定义 AI 入口自动复制时原样保留多行、空行段落、缩进与完整代码长度（不做换行合并或 240 字符截断）。
4. **TXT 自动标题化视觉增强与开关**：开启时显著强化编号大纲、章节与中文结构短标题的字号、字重与段前距；关闭时仅取消正文放大与着色，侧边栏文档目录继续保留。
5. **输入光标（竖线）展示开关**：在「设置 → 阅读排版」与「视图」菜单中支持随时隐藏/显示编辑区闪烁竖线光标并持久化。

---

## 二、细致功能点截图

### 1. Markdown 选区常用字体颜色与加粗阅读呈现（经典·深色）

- 展示 5 种常用高对比色（砖红加粗嵌套、琥珀橙、森绿、靛蓝、绛紫）、原生横线表格与自动对比度保护。

![Markdown 选区常用色与加粗阅读效果](screenshots/0.6.8-build40/01-markdown-inline-color-bold-reading.png)

---

### 2. 紧凑常用字体颜色选择面板（无光谱，确定即生效）

- 提供 7 种精选常用色（砖红、琥珀橙、森绿、靛蓝、绛紫、青灰、深棕）与「恢复默认」，实时预览选中文本着色效果，点击「确定」写入安全 `<span style="color:#HEX">`。

![紧凑常用字体颜色选择面板](screenshots/0.6.8-build40/02-markdown-color-picker-panel.png)

---

### 3. Markdown 分屏编辑：左右同步 + 右侧滚动代码块 `SWIFT 复制` 浮层（R-03 修复验证）

- 左侧编辑源码高亮表格、Mermaid 与 Swift 代码块；右侧预览滚至文末时正常展示离线 Mermaid 流程图及代码块右上角 `SWIFT 复制` 浮层。

![Markdown 分屏与右侧滚动代码复制浮层](screenshots/0.6.8-build40/03-markdown-split-color-table-overlay.png)

---

### 4. 设置 → 网页搜索：4 套内置引擎（默认谷歌）+ 自定义 AI 入口

- 内置谷歌、维基百科、百度、夸克，默认引擎设为谷歌；支持勾选启停、切换默认项及添加带 `{query}` 或自动原样复制直达的自定义/AI 搜索链接。

![设置窗口网页搜索配置页](screenshots/0.6.8-build40/04-preferences-web-search-engines.png)

---

### 5. 设置 → 阅读排版：TXT 自动标题化开关 + 输入光标（竖线）开关

- 在「TXT 写作与编辑显示」分组中新增「TXT 自动标题化显示（放大与着色）」与「显示输入光标（竖线）」配置项，并同步提供「视图」菜单快捷勾选。

![设置窗口阅读排版新增标题化与光标开关](screenshots/0.6.8-build40/05-preferences-reading-heading-cursor.png)

---

### 6. TXT 自动标题化对比：开启（暖纸书页·浅色）

- 开启后，`第一章`、`1`、`1.1`、`1.2`、`一、` 等章节与结构短标题明显放大加粗着色并增加段前留白，层次清晰。

![TXT 自动标题化开启效果](screenshots/0.6.8-build40/06-txt-auto-heading-on.png)

---

### 7. TXT 自动标题化对比：关闭（仅取消放大与变色，保留左侧目录）

- 关闭后，正文恢复统一字号与普通前景色，左侧「文档目录」结构提取完整保留。

![TXT 自动标题化关闭且保留目录效果](screenshots/0.6.8-build40/07-txt-auto-heading-off-keep-outline.png)

---

### 8. 导出 A4 矢量 PDF 第 1 页正向渲染（R-06 修复验证）

- 页眉文件名、大标题、加粗、5 种常用色文字、表格与页脚页码均正向清晰输出。

![导出 PDF 第 1 页正向渲染](screenshots/0.6.8-build40/08-pdf-export-upright-page1.png)

---

### 9. 导出 A4 矢量 PDF 第 2 页：Mermaid 流程图与代码块正向渲染

- 离线绘制的 Mermaid 流程图与下方代码块均正向居中呈现，无上下翻转或裁剪。

![导出 PDF 第 2 页 Mermaid 图表正向渲染](screenshots/0.6.8-build40/09-pdf-export-upright-page2-mermaid.png)

---

## 三、自动化验证基线

- **新增专项回归**：[Build40FixesAndFeaturesTests.swift](../开发空间/Tests/Build40FixesAndFeaturesTests.swift)（**96 checks passed**），完整覆盖构建 39 的 11 项缺陷、5 项新功能以及分屏右侧搜索、表格内选区右键保留、无占位符自定义 AI 原样复制与系统无效字体菜单清理。
- **全量回归**：默认入口 `bash 开发空间/scripts/test.sh` **53/53 套**全通过，另独立 opt-in `ModalSafetyTests`（23 checks）通过，合计 **54/54 套**零警告、零错误通过。
- **交付产物**：`轻阅 0.6.8（Mac 构建 40）`（`universal`：`x86_64` + `arm64`），签名校验与 `SHA256SUMS.txt` 一致性核验全部通过。
