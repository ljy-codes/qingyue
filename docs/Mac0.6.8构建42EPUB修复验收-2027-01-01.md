# 轻阅 Mac 0.6.8 / 构建 42 EPUB 修复验收

记录日期：2027-01-01。状态：**本轮修复、测试与本机切换完成。主回归57/57套、renderer合成185项/实书827项及最终integration104项通过。最终发行包构建与检查均exit0，已于18:42:42安装至本机，安装与交付App哈希一致。目录、排版、设置、文件库及图片缩放已原生验证；最终包真实Finder界面冷打开、硬件章节键、关于版本、关闭回书房保留章节标题、完全退出后冷启动及继续阅读均通过。**

本记录承接[构建 41 EPUB 深度测试验收与问题优化完整报告](Mac0.6.8构建41EPUB深度测试验收与问题优化记录-2027-01-01.md)，逐项跟踪 E-01～E-12，并记录实际测试追加发现的保存时序、退出取消恢复、章节快捷键及关闭后章节标题问题。原报告保留当时的复现与结论。下文区分主回归、最终增量重跑、原生操作和安装复核，路线图剩余能力继续保留。

## 一、版本、样例与证据范围

| 项目 | 本轮记录 |
|---|---|
| 目标版本 | 旗舰版 `0.6.8 / 构建 42`；源码 `Info.plist` 已复核 |
| 实测环境 | Intel `x86_64`，macOS `13.7.8 (22H730)`，Swift `5.8.1`，SDK `13.3`；见[环境记录](../开发空间/build/verification/build42/environment.json) |
| 用户提供样例 | [`“错误”的行为 — 理查德・泰勒.epub`](../“错误”的行为%20—%20理查德・泰勒.epub) |
| 样例 SHA256 | `0749dc261aec6cb001cd20bc6997cedc9712e03cacec01ff633fb30aa0518534`；实际书籍最终专项确认原文件未变 |
| 样例范围 | **60/60 个 spine 页面、43 个本机图片附件**；最终实书 renderer **827 项 = 合成 185 项 + 实书 642 项**，不能把 185 与 827 再相加 |
| 数据边界 | EPUB 只读；位置、书籍样式及章节元数据存入本机 `EpubReading.json`。清除阅读记忆不删除原 EPUB，也不移除单独管理的阅读清单 |
| 源码冻结 | [最终清单](../开发空间/build/verification/build42/final-source-manifest.json)于本机18:39:14复核 **123份输入、0差异**，包含最后章节标题修复；变更对应关系见[冻结修订记录](../开发空间/build/verification/build42/source-freeze-amendment.json) |
| 最终发行状态 | 最后章节标题修复后的universal包构建/检查均exit0，于18:42:42安装到 `/Applications/轻阅.app`，0.6.8/42；安装与交付App哈希一致，最终123份打包输入复查无差异，真实Finder界面冷打开成功。见[安装登记](../开发空间/build/verification/build42/install.json)与[发行输入复核](../开发空间/build/verification/build42/final-release-input-recheck.json) |

构建 41 的测试统计、二进制和 ZIP 哈希属于历史构建，不计入本轮通过证据。Apple Silicon 交叉编译不等于实机测试；本机没有 Apple Silicon 硬件验收。交付使用 ad-hoc 签名，Developer ID 签名和公证不在本轮通过范围。

## 二、测试执行台账

| 层级 | 本轮实际结果 | 覆盖与证据 |
|---|---|---|
| `EPUBBookTests` | **117 checks passed** | 命名实体、字面声明、XML 边界、NAV/NCX、宽容降级、字体资源跳过及容器路径；已纳入[主回归日志](../开发空间/build/verification/build42/full-regression.log)与[汇总](../开发空间/build/verification/build42/full-regression-summary.json) |
| `EPUBReadingStoreTests` | **8 groups / 55 checks passed** | 章节元数据、旧记录兼容、保存快照/放弃、权限保护、500 本 LRU 及清理；见主回归日志与汇总 |
| `EPUBReaderWorkflowTests` 最终合成专项 | **185 checks passed，exit 0** | 原 170 项基础上新增 15 项原生 `NSEvent → NSWindow.performKeyEquivalent` 章节键盘事件回归；目录、实体、保存故障、即时同步保存、样式、图中缩放、文末锚点、页脚及片段目录均覆盖。见[最终合成日志](../开发空间/build/tests/epub-keyboard-synthetic-final.log)，执行结果记录于本机 18:26:24 |
| `EPUBReaderWorkflowTests --book` 最终实书专项 | **827 checks passed，exit 0** | **包含合成 185 项及实书 642 项**；60/60 spine、43 图片、章中保存/重开及原书未变。见[最终实际书籍日志](../开发空间/build/tests/epub-keyboard-actual-final.log)，执行结果记录于本机 18:27:03 |
| `EPUBIntegrationWorkflowTests` 最终集成 | **104 checks passed，exit 0** | 主回归101项含清除最近与位置 **6项**、退出取消 **8项**；关闭回书房章节标题修复后新增 **3项**，最终104项通过，见[最终标题回归日志](../开发空间/build/verification/build42/final-integration-chapter-title.log)。[上一轮101项日志](../开发空间/build/verification/build42/final-integration.log)保留为中间证据 |
| `WorkspaceParityTests` | **39 checks passed，exit 0** | EPUB 纳入工作区但跳过全局文本搜索与替换预览；最后章节标题修复后重新编译执行，见[最终独立复核日志](../开发空间/build/verification/build42/final-workspace-parity-chapter-title.log)及最终验证摘要 |
| 主回归 `scripts/test.sh` | **57/57 套通过，14,976 reported checks，FileCore 另 40 groups，exit 0** | 32 套纯模块结果与 25 套续跑 UI 结果构成本轮主回归；无缺失、重复或额外套件。见[完整日志](../开发空间/build/verification/build42/full-regression.log)和[机器汇总](../开发空间/build/verification/build42/full-regression-summary.json) |
| 独立 opt-in `ModalSafetyTests` | **23 checks passed，exit 0** | 本轮另跑，使用 61 份稳定输入快照，包含退出取消恢复修复；与最终输入相比，后续 EPUB 章节键及首页章节标题两处不同，该套只测 TXT 关闭/保存冲突取消。后两项由最终 renderer185及integration104覆盖。见[模态日志](../开发空间/build/verification/build42/modal-safety.log)、[快照哈希](../开发空间/build/verification/build42/modal-source-sha256.json)及最终验证摘要 |
| 原生界面 | **实书操作及最终包复核通过，详见第五节** | Desktop 文件夹授权后实际打开书籍；目录、排版菜单、偏好取消/应用、复制路径、图片缩放、文件库筛选和 Finder 热打开有独立记录。最终包真实Finder界面冷打开、硬件章节键、关于、关闭章节标题、完全退出后首页冷启动及继续阅读均通过 |
| 最终构建、产物与本机切换 | **最终包构建/检查均exit0，已安装** | universal包含x86_64与arm64；18:42:42切换为最后章节标题修复后的包。最终包真实Finder界面冷打开成功；第六节登记最终App与ZIP哈希 |

**统计口径：**57套主回归中的renderer为 **170项**、integration为 **101项**，总输出 **14,976 checks**。后续renderer185项、实书827项和integration104项分别重跑。用185替换170（+15）、104替换101（+3）后，去重有效检查数为 **14,994**；这是基线与增量合并计算，**不是一次全量执行的输出**。实书642项、独立模态23项、FileCore的40 groups均单列，不重复累加到主回归输出。最终结果及冻结输入见[最终验证摘要](../开发空间/build/verification/build42/final-verification-summary.json)。

最终 renderer 对应 SHA256：

- `EPUBReaderWindow.swift`：`90cf37dabc8bab07dc23b59526d891739a6091b38488b492724bac6354e58d6f`
- `EPUBReaderWorkflowTests.swift`：`caa17826490cd88eb7bf06bec10c2a04a5d9e3606847c796271ad20097cf64e1`
- 最终章节标题修复 `ReadingHomeCoordinator.swift`：`f4f34ef59834792a2dfb57f6644f5d9895e0667e7dee6fe897d7e3f90b80c189`
- 最终 `EPUBIntegrationWorkflowTests.swift`：`ea9e60b309f4b89268e80692b59a9469849a1508d560b93fe8bcf68f4385c801`

测试入口：[`EPUBBookTests.swift`](../开发空间/Tests/EPUBBookTests.swift)、[`EPUBReadingStoreTests.swift`](../开发空间/Tests/EPUBReadingStoreTests.swift)、[`EPUBReaderWorkflowTests.swift`](../开发空间/Tests/EPUBReaderWorkflowTests.swift)、[`EPUBIntegrationWorkflowTests.swift`](../开发空间/Tests/EPUBIntegrationWorkflowTests.swift)、[`WorkspaceParityTests.swift`](../开发空间/Tests/WorkspaceParityTests.swift)。

## 三、E-01～E-12 修复与验收映射

| 编号 / 原级别 | 当前实现 | 本轮实际证据 |
|---|---|---|
| **E-01 / P1** 重名目录项错位、末章不可达 | 显式创建 `NSMenuItem` 并绑定目的地；标题与跳转目标分离，避免同名项合并 | renderer **185 项**覆盖 `[插图, 正文, 插图, 尾声]` 四项和按 `3/2/0/1` 选择命中；实际书籍遍历 60 个 spine，原生目录确认 **60 个唯一项** |
| **E-02 / P1** HTML 命名实体造成丢字、图文退化或拒开 | 白名单 HTML 命名实体转为数字字符引用，保留 XML 预定义实体/数字引用；跳过 CDATA、注释及处理指令，禁用外部实体加载 | 解析 **117 项**及 renderer **185 项**覆盖元数据、回退标题、NAV/NCX、UTF-16、空格、引号、省略号、版权符号、图片及链接；实际书籍 **827 项**通过 |
| **E-03 / P1** 存储保护态阻断关闭、回书房、文件库与退出 | 不可读保护态保留原存储并允许离开；普通保存失败允许取消/放弃，放弃恢复最后成功快照。若放弃后被后续 TXT/退出守卫取消，`resumeReadingSession` 恢复可见 EPUB 的最后成功章节/样式并重新启用保存；布局未完成时同步保存先一次性收尾 | 存储 **55 项**、renderer **185 项**及 integration **104 项**通过。退出取消新增 **8 项**验证后续守卫、可见窗口、章节/样式、原存储、恢复保存及原书；清理相关另有 6 项。权限和 I/O 故障以隔离测试数据注入，不将其写作原生实书故障演练 |
| **E-04 / P2** Finder 未关联 EPUB | 增加 `.epub` Viewer 类型、`org.idpf.epub-container` 导入及 `application/epub+zip`，处理等级 `Alternate` | 源码声明已静态复核；本机原生 **Finder热打开与最终发行包真实Finder界面冷打开均成功**。后者通过“文件→打开方式→轻阅”恢复至第9/60节与14%。脚本冷打开曾受调用者OS/TCC权限阻挡，系统日志显示无沙盒访问权限（-54/-128），未将失败尝试写作成功；不宣称已改为系统默认阅读器 |
| **E-05 / P2** 文件库分类/书名错误、工作区忽略 EPUB | 文件库提供 EPUB 类型、从代码类排除并优先显示出版物书名；工作区扫描包含 EPUB，全局文本搜索和替换预览跳过二进制 | integration **104 项**、WorkspaceParity **39 项**通过；原生选择“EPUB 电子书”仅 **1 条**，行内显示出版物书名、`EPUB` 与 **14%** |
| **E-06 / P2** 字面 `<!ENTITY` 误触发拒绝渲染 | XML 预处理按词法边界跳过 CDATA/注释/处理指令，仅拒绝真实实体声明；解析委托继续阻止内部/外部实体 | 解析 **117 项**及 renderer **185 项**确认 CDATA 字面文本可见、注释不可见且不退化整章 |
| **E-07 / P2** 字体/主题未落地、与全局设置脱节 | 字体、浅色/暖纸/深色、字号、行距、版心实际排版并持久化；提供排版菜单和设置路由，仅应用用户改动的字段，快速打开支持 EPUB 主题命令 | renderer **185 项**及 integration **104 项**通过；原生核实排版菜单的主题/字体/字号/宽度/行距，设置字号 **取消不生效、应用生效并恢复 20** |
| **E-08 / P2** 长图中部缩窗回图顶 | 重排前保留字符锚点，以及图内阅读时的章节滚动比例，尺寸变化后恢复 | renderer **185 项**覆盖图内阅读时章节滚动比例 60% 在不同窗宽下恢复；原生 `820 → 620 → 940 → 820pt` 连续调整，比例最大偏差 **0.0055**。这里保留的是全章滚动比例，自动容差为比例差 `<0.03`，不将其写作图片局部坐标或原建议的 `≤2px` |
| **E-09 / P2** 文末空锚点回章首 | 非空正文中 `offset >= text.length` 时恢复到章节底部 | renderer **185 项**覆盖目录片段和正文链接跳至 EOF，两条路径均有距底部 `≤1px` 断言 |
| **E-10 / P3** 冷启动重复百分比/丢节号、快速打开书名与在读状态错误 | 记录可选章节序号/总数/标题，兼容旧数据；区分整本与节内进度；快速打开采用书籍元数据、真实在读状态并去重 | 存储 **55 项**及 integration **104 项**覆盖元数据往返、旧数据、无污染校验和冷实例元数据；最后发现的currentBook分支章节标题覆盖已修复，新增3项断言通过。最终包关闭及完全退出后冷启动，hero/preview均保留 **第9/60节 · 节内38% · 第2章 机会成本和禀赋效应**，hero含整本14%；继续阅读恢复9/60 |
| **E-11 / P3** 页脚贴边、介绍遗漏 EPUB | 页脚分隔线及水平 14pt / 垂直 6pt 内边距，文字左对齐；关于与书房空态补入 EPUB | renderer **185 项**包含页脚实际对齐矩形至少 13pt 边距断言（设计目标 14pt）；文案已在源码补齐 |
| **E-12 / P3** 单文件多片段目录丢项、`pre` 空白丢失 | 展平 `book.navigation` 保留层级和片段，再补未列 spine；`pre` 保留换行/缩进并使用等宽字体 | renderer **185 项**覆盖同文件 3 个片段 + 3 个未列页面、片段跳转、三行缩进及等宽字体。当前是下拉目录，侧栏树仍属路线图 |

实现入口：[`EPUBBook.swift`](../开发空间/Sources/EPUBBook.swift)、[`EPUBReadingStore.swift`](../开发空间/Sources/EPUBReadingStore.swift)、[`EPUBReaderWindow.swift`](../开发空间/Sources/EPUBReaderWindow.swift)、[`ReadingHomeCoordinator.swift`](../开发空间/Sources/ReadingHomeCoordinator.swift)、[`ReadingHomeWindow.swift`](../开发空间/Sources/ReadingHomeWindow.swift)、[`ReadingLibraryWindow.swift`](../开发空间/Sources/ReadingLibraryWindow.swift)、[`WorkspaceScanner.swift`](../开发空间/Sources/WorkspaceScanner.swift)、[`GlobalSearchEngine.swift`](../开发空间/Sources/GlobalSearchEngine.swift)、[`Info.plist`](../开发空间/Resources/Info.plist)。

## 四、原报告路线图的本轮边界

原报告第六节 1～14 的能力规划单独跟踪，不能与 12 项缺陷修复混为“全部 EPUB 能力完成”。

| 原编号 | 本轮状态 | 当前行为与剩余范围 |
|---|---|---|
| 1 字体混淆与内容加密区分 | **已实现，解析已覆盖** | 对严格识别为受支持混淆声明的嵌入字体跳过读取，使用系统字体并提示；不解混淆或恢复字体。正文、图片、未知算法/资源声明仍拒绝 |
| 2 非关键结构宽容降级 | **部分完成，已实现部分通过** | 未使用远程 manifest 跳过、无效/外链目录过滤并保留有效子项、`linear="no"` 附属项跳过、安全百分号解码回退已覆盖；**线性 SVG 章节阅读仍不支持** |
| 3 主题与排版体系 | **已实现，自动与原生通过** | 见 E-07；EPUB 使用浅色/暖纸/深色，与文本主题不是逐一同名映射 |
| 4 语义标签 | **部分完成，已实现部分有渲染证据** | 引用、强调、代码、pre、有序/无序列表、h1～h6 和 hr 已处理；列表悬挂缩进、完整 CSS、Calibre 无 h 标签标题视觉增强未承诺完成 |
| 5 可收起层级目录侧栏 | **路线图剩余** | 已有层级下拉目录与片段跳转，未实现侧栏树 |
| 6 章内/全书查找 | **路线图剩余** | EPUB 前台禁用文本编辑器查找命令，尚无 EPUB 查找 |
| 7 链接跳转返回栈 | **路线图剩余** | 未实现位置历史栈和 `⌥←` 返回 |
| 8 键盘与焦点 | **已修复，最终自动及原生通过** | 真实操作发现 `⌘[` / `⌘]` 未绑定后补上窗口按键路由；新增 15 项 `NSEvent → NSWindow.performKeyEquivalent` 回归，最终185项通过；覆盖焦点与章节边界。最终发行包原生硬件按键确认第2章→第3章→第2章，封面与末节均不越界 |
| 9 窗口记忆与拖放 | **部分完成** | 已设 frame autosave；EPUB 窗口/书房/文件库拖放打开未承诺完成 |
| 10 只读安全命令 | **基础已实现，集成与部分原生通过** | 安全命令白名单随 integration104项通过；原生复制当前书籍路径准确，Finder 热打开成功。书签/摘录接入全局批注仍属规划 |
| 11 书房预览短路 | **已实现** | 缺少 EPUB 快照时显示静态只读提示，不调用 `TextFile.open` 后台读盘；未单列独立性能验收 |
| 12 ZIP 资源读取优化 | **路线图剩余** | 本轮未新增 Central Directory 随机访问或资源 LRU；功能通过不等于消除顺序重扫 |
| 13 异步渲染/图片解码 | **路线图剩余** | 章节解析与 ImageIO 解码未整体移至后台；大图/长章性能需专项测量 |
| 14 存储 LRU 与清理联动 | **已实现，存储与集成通过** | 第501本按 `lastOpenedAt` 淘汰；位置写入不改变打开顺序。清除最近与位置的6项断言验证关闭当前书、清空 EPUB 记忆、回书房、延迟任务不回写、保留阅读清单及原书；未对用户真实阅读记录执行清空操作 |

## 五、追加发现与原生操作证据

本轮严格测试追加发现以下四项边界，均已修复并回归：

1. **布局尚未结束时同步保存遗漏位置。** `awaitingLayout` 下立即保存/离开曾跳过捕获；改为一次性同步收尾，后续回调不会覆写，已纳入最终 renderer185项。
2. **放弃 EPUB 进度后取消整个退出，阅读会话未恢复。** 后续隐藏 TXT 的退出检查取消时，现在恢复最后成功章节/样式并重新启用保存。integration104项包含8项新增断言。测试夹具同时补足预期故障的 `onError` 回调，避免错误弹窗干扰自动执行。
3. **实际章节快捷键缺绑定。** 较早构建42原生操作中 `⌘[` / `⌘]` 未切章；补充窗口按键路由，并以15项真实 AppKit 键盘事件回归验证。最终185/827均通过；最终发行包安装后真实硬件键再次通过。
4. **关闭回书房丢失章节标题。** `snapshot`先以持久化标题创建位置文案，却被`currentBook`分支不含标题的文案覆盖；已保留当前书籍分支中的章节标题，新增3项断言已随最终104项集成通过。最终发行包原生关闭后，书房hero/preview均保留章节标题，继续阅读正确恢复。

原生测试经 `macos_automator` 读取实际窗口、菜单和控件后执行，先处理 macOS Desktop 文件夹访问授权，再用用户书籍检查。

| 原生操作 | 观察结果 | 证据 |
|---|---|---|
| 打开实际 EPUB | Desktop 授权后打开成功，正文/图片与目录可用 | [授权后界面](../开发空间/build/verification/build42/native/after-desktop-approved.json)、[书籍界面](../开发空间/build/verification/build42/native/epub-open-ui.json) |
| 目录 | **60 个唯一目录项** | [目录菜单](../开发空间/build/verification/build42/native/toc-menu.json) |
| 排版 | 主题、字体、字号、宽度、行距菜单可达并有实际操作 | [排版菜单](../开发空间/build/verification/build42/native/menus-typography.json)、[操作记录](../开发空间/build/verification/build42/native/typography-actions.json) |
| 偏好设置 | 字号取消不生效、应用生效，随后恢复20 | [取消](../开发空间/build/verification/build42/native/preferences-cancel.json)、[应用](../开发空间/build/verification/build42/native/preferences-apply.json)、[恢复](../开发空间/build/verification/build42/native/preferences-restore.json) |
| 图片中部缩放 | 以0.6比例连续缩窄/扩宽，最大偏差约0.0055 | [数值记录](../开发空间/build/verification/build42/native/cover-resize.json)、[截图](../开发空间/build/verification/build42/native/cover-resize.png) |
| 复制书籍路径 | 剪贴板路径与用户 EPUB 实际路径一致；同次操作记录了修复前快捷键失败 | [操作记录](../开发空间/build/verification/build42/native/chapter-shortcuts-copy.json) |
| 文件库 EPUB 筛选 | 仅1条；显示出版物书名、EPUB、14% | [筛选](../开发空间/build/verification/build42/native/library-epub-filter.json)、[行内容](../开发空间/build/verification/build42/native/library-epub-row.json) |
| Finder 热打开 | 应用已运行时从 Finder 打开书籍，无错误 | [热打开后界面](../开发空间/build/verification/build42/native/after-finder-warm.json) |
| 退出前书房元数据 | 整本14%、第9/60节、节内38%，无重复百分比 | [元数据记录](../开发空间/build/verification/build42/native/home-cold-metadata-prequit.json) |
| 最终发行包真实Finder界面冷打开 | 进程PID13348来自`/Applications/轻阅.app`；第9/60节、整本14%、第2章，节内0.378172 | [最终Finder界面操作](../开发空间/build/verification/build42/native/final42-finder-open.json)、[最终核实](../开发空间/build/verification/build42/native/final42-finder-verified.json) |
| 最终发行包硬件章节键 | `⌘]`第2章→第3章，`⌘[`回第2章；封面、末节边界稳定，恢复第9/60节内0.382，`passed:true` | [最终按键记录](../开发空间/build/verification/build42/native/final42-keyboard.json) |
| 最终发行包关于 | `版本0.6.8 · Mac 构建 42 (42)`，介绍含EPUB | [最终关于窗口](../开发空间/build/verification/build42/native/final42-about.json) |
| 最终发行包关闭与继续 | 关闭回书房后hero/preview均保留第9/60节、节内38%及章节标题，hero另显示整本14%，`passed:true`；继续阅读回第2章，节内0.378172 | [关闭后书房](../开发空间/build/verification/build42/native/final42-home-after-close.json)、[继续阅读核实](../开发空间/build/verification/build42/native/final42-warm-continue-verified.json) |
| 最终发行包完全退出及冷启动 | 确认`running:0`后启动新PID13562，仅显示书房；hero/preview均保留第2章标题、第9/60节及节内38%，hero整本14%，`passed:true`；截图目视标题与布局正常 | [完全退出](../开发空间/build/verification/build42/native/final42-quit-after-permission.json)、[新进程启动](../开发空间/build/verification/build42/native/final42-cold-launch.json)、[冷启动元数据](../开发空间/build/verification/build42/native/final42-cold-home.json)、[截图](../开发空间/build/verification/build42/native/final42-cold-home.png) |
| 最终发行包冷启动后继续阅读 | 第2章、第9/60节、整本14%，节内0.378172；相对保存0.382偏差约0.00383 | [继续阅读操作](../开发空间/build/verification/build42/native/final42-cold-continue.json)、[最终核实](../开发空间/build/verification/build42/native/final42-cold-continue-verified.json) |

排版/文件库等证据来自同轮构建42，`final42-*`为最后章节标题修复后的发行包复核。脚本Finder尝试的系统日志明确为调用者无沙盒访问权限，出现`-54/-128`；未修改产品打开路由，改用真实Finder界面后冷打开成功。

最终包ad-hoc重新签名后，macOS再次请求轻阅访问Desktop。第一次退出操作被该授权弹窗阻挡，未将当时仍有进程记作已退出；实际读取[系统授权提示](../开发空间/build/verification/build42/native/final42-os-alerts.json)并[批准访问](../开发空间/build/verification/build42/native/final42-desktop-approved.json)后，重试退出确认`running:0`，再执行上述冷启动测试。

## 六、最终发行与本机切换登记

18:49:46的[本机最终机器验证](../开发空间/build/verification/build42/final-local-verification.json)确认PID13562的实际可执行路径为`/Applications/轻阅.app/Contents/MacOS/LightReader`，安装与交付二进制、ZIP哈希、双架构、`codesign --deep --strict`、123份输入零差异、原书未变及当前阅读位置/样式均通过；[原生验收汇总](../开发空间/build/verification/build42/native-summary.json)汇集最终包Finder冷打开、章节键、关于、关闭、退出、冷启动及继续阅读证据。

| 字段 | 当前登记 |
|---|---|
| 冻结输入 | 最终123份、0差异；18:39:14实读复核，包含章节标题追加修复 |
| renderer / 实书 / integration | **185 / 827（含185）/ 104**项通过、exit0；integration104含最后3项章节标题断言 |
| 主回归 | **57/57套、14,976 checks，另FileCore40groups，exit0**；renderer后增15项、integration后增3项单列，去重有效14,994不是单次输出 |
| 独立补测 | WorkspaceParity **39**、ModalSafety **23**项通过，exit0 |
| 构建与产物校验 | 最终包**均exit0**，universal（x86_64、arm64），0.6.8/42；[构建日志](../开发空间/build/verification/build42/release-build.log)、[产物检查](../开发空间/build/verification/build42/artifact-check.log) |
| 最终App可执行文件SHA256 | `167d9f854dada3242030227cc257b28693cf18414226e5313970e182a0de8bc4`，安装与交付App一致 |
| 最终交付App | [`轻阅.app`](../交付产品/轻阅-macOS-0.6.8/轻阅.app) |
| ZIP及SHA256 | [`轻阅-macOS-0.6.8-交付.zip`](../交付产品/轻阅-macOS-0.6.8-交付.zip)：`03b9c3d1001c6b62465280cfeadcb796892d842a53026b0d10834f5025b9b784` |
| 本机安装及实际运行 | 18:42:42安装0.6.8/42，路径`/Applications/轻阅.app`；真实Finder界面冷打开PID13348，完全退出后新PID13562，最终继续阅读成功。安装与交付哈希一致，见安装登记与发行输入复核 |
| 原生键盘/冷启动 | 最终发行包真实Finder界面冷打开、硬件章节键、关于、关闭回书房保留章节标题、完全退出后冷启动及继续阅读全部通过；14%/9/60/第2章正确 |
| 原书最终专项后SHA256 | `0749dc261aec6cb001cd20bc6997cedc9712e03cacec01ff633fb30aa0518534`，专项确认未变 |
| 架构及签名边界 | 最终产物universal（x86_64+arm64）、ad-hoc；Apple Silicon实机、Developer ID及公证未验收 |

本轮12项原缺陷已有修复与回归证据，保存时序、退出取消恢复、章节键及关闭后章节标题四项追加问题已修复并回归。最终123份源码输入复核无差异，0.6.8/42最终发行包已安装、哈希已登记，最终原生复核通过。侧栏、查找、返回栈、ZIP随机访问及后台渲染等路线图继续保留。
