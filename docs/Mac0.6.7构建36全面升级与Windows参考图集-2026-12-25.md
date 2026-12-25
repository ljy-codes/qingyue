# 轻阅 Mac 0.6.7 构建 36：全面升级说明与 Windows 端参考效果图集

> **日期**：2026-12-25  
> **版本基线**：旗舰版 `0.6.7` / Mac 构建 `36`（分支 `mac`）  
> **用途**：记录 Mac 构建 36 的完整功能升级、架构拆分与回归验证结果，并提供 **12 张原生 Retina 实机渲染效果图** 与交互/色板契约，供 Windows 客户端后续对照参考实现。

---

## 一、构建 36 升级总览

| 模块领域 | 构建 36 落地能力 | 关键实现文件 |
|---|---|---|
| **1. 4 套精选阅读主题闭环** | 「经典」浅/深令牌完全冻结；其余精简为「暖纸书页（`coffee`）」「竹影柔绿（`celadon`）」「素墨极简（`paper`）」共 4 套 × 浅/深 8 组；设置页 2×2 动态网格自适应，旧主题偏好无感迁移 | `Appearance.swift`、`PreferencesWindow.swift` |
| **2. 更新检测与传统编码/大日志** | `UpdateService` 支持识别 `vX.Y.Z-macos-buildN` 同版本更高构建标签；`TextCodec` 新增 `Big5`、`Shift-JIS`、`CP1252`（Windows-1252）；超过 50 MB 大文件支持 **只读打开尾部 8 MB**（禁原地覆盖截断原文件，仅允许另存导出） | `UpdateService.swift`、`TextFile.swift`、`Info.plist` |
| **3. Markdown、深色 SVG 与 Mermaid** | 内嵌 SVG 在深色主题下自动采用柔和暗底画布与高对比前景；Mermaid 流程图新增 `subgraph ... end`、单行链式连线 `A --> B --> C` 与分号多语句；时序图新增 `alt / else / opt / loop` 分组框与 `activate / deactivate`（含 `+/-`）激活条；阅读态成功渲染后自动折叠围栏源码（右键与 HTML 导出仍完整保留源码） | `TextFeatures.swift`、`MermaidFlowchart.swift`、`MermaidSequence.swift`、`ReadingShare.swift` |
| **4. 全语言词法高亮与 CSV 表格预览** | 列表支持悬挂缩进、多级引用支持 `>>` 叠加竖线；补齐 Python、JS/TS、Go、Rust、SQL、Shell、Java、C#、HTML、CSS、TOML、CSV 等 14+ 种语言及 Markdown 围栏代码块的轻量词法着色；`.csv / .tsv` 默认以原生对齐表格预览（数值列右对齐、自动生成列目录） | `TextFeatures.swift`、`ReadingDocument.swift` |
| **5. 工作流、`⌘K`、批注与同步分屏** | `⌘K` 整合已打开标签、最近文件与**当前工作区未打开文件**，输入 `>` 过滤执行命令（含一键切主题），输入 `#` 检索跳转当前文档章节；批注创建直选五色，正文叠加柔和半透明底色高亮与悬停备注提示，批注面板适配主题并支持关键词/标签搜索与颜色筛选；Markdown 分屏支持左右双向同步滚动；底栏实时展示字数与预计阅读分钟数 | `QuickOpenController.swift`、`AnnotationPanelWindow.swift`、`ReaderWindow+SearchAndAnnotations.swift` |
| **6. 选区格式化、矢量 PDF 与模块拆分** | 编辑态支持 `⌘⇧⌥F` 仅格式化当前选区（含在 Markdown 中选中 JSON 片段单独整理）并一次 `⌘Z` 撤销；新增不依赖打印机的原生 A4 多页矢量 **导出 PDF…** 与 **打印…（`⌘P`）**；将 3,290 行的 `ReaderWindow.swift` 按职责拆分为 5 个清晰模块文件 | `ReaderWindow.swift` 及 4 个 `+*.swift` 扩展文件 |

---

## 二、Mac 原生实机渲染效果图集（供 Windows 端对照参考）

所有效果图均由构建 36 原生 AppKit 窗口直接渲染生成，存放于 [`docs/screenshots/0.6.7-build36/`](screenshots/0.6.7-build36/)。

### 1. 书房首页（经典·深色 & 暖纸书页·浅色）

- **Windows 对照要点**：
  - 左侧共享应用导航（`148pt`，窄窗 `< 1100pt` 自动折叠为 `60pt` 图标列，支持右上角 `×` 收起与标题栏恢复按钮）；
  - 顶部续读主卡采用左信息区（48%）+ 右上次阅读片段预览卡（52%）双栏排布，展示细线进度条（`6pt` 高）与精确行号；
  - 下方“最近阅读”紧凑展示最近 5 份文档，右侧带“全部文件 →”进入统一文件库。

![书房首页 · 经典深色](screenshots/0.6.7-build36/01-home-classic-dark.png)

![书房首页 · 暖纸书页浅色](screenshots/0.6.7-build36/02-home-coffee-light.png)

---

### 2. 统一文件库（竹影柔绿·浅色）

- **Windows 对照要点**：
  - 统一承载“全部 / 最近打开 / 已固定 / 工作区”四个范围切换与实时文件名/路径搜索、文档类型过滤；
  - 竹影柔绿（`celadon`）采用低饱和纸感灰绿（`window #ECF1EC` / `panel #E4EBE4` / `editor #F5F8F4` / `accent #2E6D53`），避免高饱和刺眼感。

![统一文件库 · 竹影柔绿浅色](screenshots/0.6.7-build36/03-library-celadon-light.png)

---

### 3. Markdown 阅读：原生表格、深色自适应 SVG 与隐藏源码后的 Mermaid 子图（经典·深色）

- **Windows 对照要点**：
  - 内嵌 `<svg>` 在深色模式下使用柔和深灰蓝卡片底色而非纯白底块；
  - `mermaid` 围栏渲染成功后在阅读视图中**自动隐藏下方源码围栏**（右键菜单支持“复制当前代码 / 图表源码”，HTML 导出自动还原代码块）；
  - 正文批注同时呈现彩色下划线与低透明度（深色 `19%` / 浅色 `14%`）柔和底色高亮，鼠标悬停可预览批注内容；
  - 底栏右侧显示 `阅读 · X% · N 字 · 约 M 分钟`。

![Markdown 阅读与图表 · 经典深色](screenshots/0.6.7-build36/04-reader-markdown-diagrams-classic-dark.png)

---

### 4. Markdown 阅读：Mermaid 时序图（`alt / loop` 与激活条）、悬挂列表与代码块高亮（素墨极简·深色）

- **Windows 对照要点**：
  - 时序图支持 `autonumber`、`activate/deactivate` 与 `->>+` / `-->>-` 生命线激活条、`alt / else / opt / loop` 边框分组与条件标签；
  - 列表项折行采用悬挂缩进（续行对齐正文起始列），多级引用 `>>` 叠加多根引用竖线 `▎ ▎ `；
  - 围栏代码块按声明语言（如 `python`、`json`、`sql`）对关键字、字符串、注释、数字进行词法着色。

![Mermaid 时序图与代码着色 · 素墨极简深色](screenshots/0.6.7-build36/05-reader-sequence-code-paper-dark.png)

---

### 5. Markdown 分屏双向同步滚动与源码表格像素级对齐（暖纸书页·浅色）

- **Windows 对照要点**：
  - 左侧源码编辑区中，Markdown 管道表格在不改动源字符的前提下保持列竖线像素级对齐；编辑工具栏突出显示 `格式化文档 ⌘⌥F ▾`（下拉含“格式化选区”、“预览更改…”、“格式化选项…”）；
  - 滚动左侧编辑区或右侧阅读预览区时，另一侧按源码块锚点平滑双向联动，不抢夺当前输入焦点。

![Markdown 分屏同步编辑 · 暖纸书页浅色](screenshots/0.6.7-build36/06-reader-split-sync-coffee-light.png)

---

### 6. CSV / TSV 原生表格阅读视图（素墨极简·浅色）

- **Windows 对照要点**：
  - 打开 `.csv / .tsv` 默认进入只读原生表格阅读模式（支持双引号转义逗号与换行）；
  - 表头加粗带淡强调底色，纯数值列自动等宽右对齐，左侧文档目录自动提取各列名称；点击顶部“编辑原文”可随时切回词法着色的源码编辑。

![CSV 原生表格预览 · 素墨极简浅色](screenshots/0.6.7-build36/07-reader-csv-table-paper-light.png)

---

### 7. 多语言轻量词法高亮编辑器（竹影柔绿·深色）

- **Windows 对照要点**：
  - 覆盖 JSON/JSONC、YAML、INI、TOML、XML、HTML、CSS、Python、JS/TS、Go、Rust、Java、C#、SQL、Shell、PowerShell、CSV 等全部已识别类型；源码编辑态下左侧文档目录自动提取类、结构体、函数与配置节符号（同时支持 `⌘K` 输入 `#` 快速跳转）；
  - 底栏在编辑态展示 `行 X，列 Y · N 字`（有选区时前置 `已选 K · `）以及语言、保存编码（含新增 `Big5` / `Shift-JIS` / `CP1252`，保持 `104pt` 紧凑宽度）与换行符选择器。

![多语言代码高亮编辑 · 竹影柔绿深色](screenshots/0.6.7-build36/08-editor-python-highlight-celadon-dark.png)

---

### 8. 升级版 `⌘K` 快速打开与命令面板（经典·深色）

- **Windows 对照要点**：
  - 默认列表合并：**已打开标签**（优先置顶）→ **最近打开文件** → **当前工作区未打开文件**（右侧明确区分 `已打开 / 最近 / 工作区 / 命令 / 章节` 徽标）；
  - 输入 `>` 仅过滤应用命令（含一键切换 4 套主题、深浅模式、分屏、格式化、导出 PDF 等）；输入 `#` 仅过滤并跳转当前文档的目录章节。

![快速打开与命令面板 · 经典深色](screenshots/0.6.7-build36/09-quick-open-workspace-commands-dark.png)

---

### 9. 主题化批注管理与多维筛选面板（暖纸书页·深色）

- **Windows 对照要点**：
  - 面板完整接入当前 `ReaderTheme` 令牌；
  - 顶部提供实时搜索框（匹配摘录原文、备注、标签与文件路径）与五色筛选下拉框；列表项前置五色圆点标识并预览备注摘要。

![主题化批注与筛选面板 · 暖纸书页深色](screenshots/0.6.7-build36/10-annotations-filter-coffee-dark.png)

---

### 10. 设置窗口：精简后的 4 套精选主题 2×2 网格与实时双模预览（深色 & 浅色）

- **Windows 对照要点**：
  - 主题外观卡片固定为 2×2 紧凑排布（**经典**、**暖纸书页**、**竹影柔绿**、**素墨极简**），每张卡片动态展示当前深/浅模式下的 5 色令牌条；
  - 右侧单一预览卡片支持切换“阅读 / JSON”，修改参数即时刷新预览，点击“应用”才落盘生效，“取消”完整回退。

![设置窗口 4 套主题 · 经典深色](screenshots/0.6.7-build36/11-preferences-4themes-dark.png)

![设置窗口 4 套主题 · 暖纸书页浅色](screenshots/0.6.7-build36/12-preferences-4themes-coffee-light.png)

---

## 三、4 套主题精确色板速查（Windows 对齐基线）

完整对比度证明见 [阅读主题精简定稿方案](阅读主题精简推荐方案-2026-12-21.md)，核心表面与强调色 HEX 如下：

| 主题（持久化 ID） | 模式 | `window` | `panel` | `editor` | `border` | `text` | `muted` | `accent` | `accentFg` | `selection` |
|---|---|---|---|---|---|---|---|---|---|---|
| **经典**（`classic`，冻结） | 浅色 | `#F6F4EF` | `#EFEAE2` | `#F8FAFC` | `#D8D1C5` | `#262A2F` | `#6B6A66` | `#2F6FDB` | `#FFFFFF` | `#D7E5FA` |
| **经典**（`classic`，冻结） | 深色 | `#2B2D31` | `#34363B` | `#3C3C3C` | `#4B4D52` | `#E8E2D8` | `#BEB8AE` | `#4F86F7` | `#11141A` | `#355A91` |
| **暖纸书页**（`coffee`） | 浅色 | `#F2EDE3` | `#EAE4D7` | `#FAF7F0` | `#D2CBBD` | `#2E2925` | `#665E55` | `#A3522D` | `#FFFFFF` | `#EAE0CE` |
| **暖纸书页**（`coffee`） | 深色 | `#22201E` | `#2A2724` | `#2F2C28` | `#443F39` | `#E6DFD3` | `#A49B8F` | `#D68C60` | `#1F1C19` | `#524438` |
| **竹影柔绿**（`celadon`） | 浅色 | `#ECF1EC` | `#E4EBE4` | `#F5F8F4` | `#C8D3C8` | `#243028` | `#57675C` | `#2E6D53` | `#FFFFFF` | `#D8E7DC` |
| **竹影柔绿**（`celadon`） | 深色 | `#1E2320` | `#252C28` | `#2B332E` | `#3D4841` | `#DDE5DF` | `#98A89D` | `#76B597` | `#1A201D` | `#394E43` |
| **素墨极简**（`paper`） | 浅色 | `#F4F4F5` | `#ECECEE` | `#FFFFFF` | `#D1D1D5` | `#222428` | `#61656D` | `#2E5C9A` | `#FFFFFF` | `#E3ECF7` |
| **素墨极简**（`paper`） | 深色 | `#1B1C1E` | `#222427` | `#26282B` | `#36393E` | `#E2E4E8` | `#9499A3` | `#7BA4D9` | `#181A1D` | `#324359` |

---

## 四、构建与回归验证

```bash
bash 开发空间/scripts/test.sh
bash 开发空间/scripts/build.sh
bash 开发空间/scripts/check-artifact.sh
```

- **自动化回归**：全量 **50 套**测试套件（新增 `Build36EnhancementsTests` 专项覆盖 Mermaid 源码折叠、多页矢量 PDF 分页导出、分屏同步滚动、选区格式化及一次撤销、CSV 原生表格预览、`⌘K` 工作区与主题命令、超大日志尾部只读保护）全部通过。
- **产物校验**：`轻阅.app`（`0.6.7` / 构建 `36`）为 `x86_64 + arm64` universal 应用包，最低支持 `macOS 13.0`，签名校验、图标分辨率与交付 ZIP `SHA256SUMS.txt` 全部核验通过。
