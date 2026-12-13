# Mac 0.6.7 / 构建 32：页面重构与验证记录

日期：2026-12-13。本轮将已确认的 UI Atlas 页面方案落实到 Mac 原生 AppKit 界面，目标是让续读、文件查找和阅读操作更直接。

**交付状态：** 46/46 套回归通过，最终设置布局复测通过；Mac 0.6.7 / 构建 32 已安装到 `/Applications/轻阅.app`。安装后连续三次重启均继续最后选择的 B 文档，源位置保持第 42 行，原始 cf.md 图片在安装版原生窗口中完整显示。

公开摘要见[构建 32 验收摘要](verification/Mac0.6.7-build32-summary-2026-12-13.json)；下文 `本机验收/` 链接为仅本机保留的原始证据，用户样本及截图不上传。发布状态见[2026-12-13发布与清理](发布与清理-2026-12-13.md)。

## 页面行为

- 书房、文件页和阅读页共享稳定导航：书房、文件、摘录与批注、当前文档、设置、快速打开。图标使用原生 SF Symbols，快速打开提示与实际 `⌘K` 快捷键一致；没有当前文档时禁用对应入口。
- 书房改为紧凑的续读区，展示文件名、保存位置、线性进度及继续阅读按钮，下方列出实际最近阅读的 5 项。首页使用已有元数据，不为展示首页而读取文档正文；缺失文件仍可由用户明确选择后重新定位或移除记录。
- 文件页使用原生表格，统一最近阅读、已固定和工作区，支持文件名或路径搜索以及类型筛选。刷新元数据和切换页面保留查询、筛选、选择与滚动位置；选中、固定或切换工作区不会激活文档或抢占上次阅读记录。
- 阅读页收拢为目录、查找、Aa、更多等常用入口，低频操作放入更多菜单；原有标签、源文位置、只读阅读、编辑与关闭保存流程继续沿用。
- 设置按阅读排版、主题外观、应用图标分组，集中使用一个实际阅读／JSON 预览，应用与取消分开。小窗口通过参数／预览切换保留可用空间。7 套主题的明暗组合、4 款原始应用图标和阅读节奏继续提供。

方案参考：[UI Atlas knowledge-library recipe](https://github.com/ljy-codes/ui-atlas/blob/main/recipes/knowledge-library.md)。Mac 采用原生窗口、控件与快捷键。

## 修复与保护

1. 修复带图标按钮的标题被重复右移：图标与标题按实际可用宽度作为一组居中，长标题截断。独立 AppKit 位图对比确认，无图标和纯图标按钮的 PNG 与修改前逐字节一致；图标加标题的绘制组中心误差不超过 1 个渲染像素。
2. 修复工作区扫描后窄窗内容自动撑宽：隐藏的工作区完整路径仍参与横向尺寸计算，曾使请求 860 宽的内容区变为 913／1002。工作区路径、状态、搜索及表格路径允许压缩和截断后，27 条记录经过搜索、筛选、切换作用域和工作区扫描，内容区准确保持请求的 1180×760、860×620、860×520。
3. 书房与文件页按屏幕 `visibleFrame` 换算可用内容尺寸，初始内容不超过 1120×760，最小内容不超过可用范围内的 860×520，居中后将窗口边界限制在可用工作区内。原生几何验证确认初始窗口和三种测试尺寸均正常。
4. 工作区选择同时更新阅读器当前根目录与持久偏好，避免文件页已经切到 B，而全局搜索仍扫描缓存中的 A。专项测试检查了实际搜索结果、源文、标签、阅读位置与最后打开时间。
5. 元数据保存失败时保留内存中的待保存改动，书房和文件页提供重试；失败阻止退出并显示可恢复界面。成功重试清理待保存状态与旧错误消息。缺失文件迁移继续检查文件身份和冲突，避免覆盖其他文档记录。
6. 设置参数组改用有效的 leading 对齐，并明确组与子项宽度，修复窗口缩窄后整列右移 388pt。960→860→1180 往返时六行参数逻辑左界均为 x=148，横向滚动保持 0，竖向滚动保留。
7. 首页文字和主按钮按实际背景核验对比度，主按钮悬浮状态保留可读文字。明暗切换同步刷新表面、文字、进度和导航选中状态。

## 已完成测试及来源

以 [测试汇总 JSON](../本机验收/0.6.7-Mac构建32/ui-refactor/test-results.json) 为准：**预期 46 套，已通过 46 套，无缺项；共 14,152 项具名 checks，另有 FileCoreTests 38 组。** ReadingListStoreTests 与 WorkspaceStoreTests 同时报告组数和 checks，其 checks 已计入总数。

这是各最终测试日志的汇总，来源分布如下；参数布局修复后另外复跑外观与页面矩阵，最终外观 294 项、页面矩阵 805 项通过。原始日志保留迭代失败供定位，汇总逐套使用修复后的通过记录。

| 日志 | 范围 |
| --- | --- |
| [主测试日志](../本机验收/0.6.7-Mac构建32/ui-refactor-tests-final.log) | 文件、文本、Markdown、图像与 SVG、存储、关闭安全、菜单及基础界面等 34 套 |
| [后段测试日志](../本机验收/0.6.7-Mac构建32/ui-refactor-tests-final-tail.log) | 外观、布局、同步、工作区窗口、阅读清单、批注窗口 6 套 |
| [首页专项日志](../本机验收/0.6.7-Mac构建32/ui-refactor-tests-final-six.log) | ReadingHomeWindowTests、ReadingHomeWorkflowTests |
| [呈现与页面矩阵日志](../本机验收/0.6.7-Mac构建32/ui-refactor-tests-final-three.log) | ReaderPresentationWorkflowTests、ResumePositionWorkflowTests、PageLayoutWorkflowTests |
| [状态专项日志](../本机验收/0.6.7-Mac构建32/ui-refactor-state-final.log) | ReadingHomeStateTests |
| [最终设置缩放复测](../本机验收/0.6.7-Mac构建32/ui-refactor-tests-settings-resize.log) | AppearanceParityTests 294 项、PageLayoutWorkflowTests 805 项 |

关键专项结果：

| 测试套件 | 已通过 checks | 主要覆盖 |
| --- | ---: | --- |
| ReadingHomeWindowTests | 709 | 真实续读选择、缺失文件恢复、保存重试、7 主题明暗下的实际颜色与像素 |
| ReadingHomeWorkflowTests | 56 | 共享存储、失败退出、重试、打开入口与工作区切换 |
| ReadingHomeStateTests | 273 | 完成状态、滚动与重启位置、活动／后台标签迁移、冲突、待保存元数据 |
| ReaderPresentationWorkflowTests | 389 | 首页与标签入口、短文长文滚动、TXT 字面预览、只读与源文位置 |
| ResumePositionWorkflowTests | 86 | 最后明确选择、保存位置、不同文档及重启续读 |
| PageLayoutWorkflowTests | 805 | 真实原生导航和表格、查询状态、三种窗口尺寸、主题与设置预览 |
| AppearanceParityTests / LayoutParityTests | 294 / 166 | 外观与布局回归 |
| CloseSafetyWorkflowTests | 160 | 脏文档、取消关闭、保存失败及退出保护 |
| InlineSVGTests | 81 | 本地 SVG 解析、渲染、像素与预算、源文映射 |

其余套件及逐项结果保存在汇总 JSON 中，未将旧构建的结果算入本轮套件数。

## 原始 cf.md 的实际阅读回归

使用隔离的应用支持目录和偏好，通过真实 `ReaderWindow` 打开原始 `cf.md`，等待媒体加载完成，保持只读并滚动到附件所在位置。**31 条断言通过**，结果保存在 [cf 回归结果](../本机验收/0.6.7-Mac构建32/ui-refactor/cf-regression/result.json) 与 [运行日志](../本机验收/0.6.7-Mac构建32/ui-refactor/cf-regression/run.log)。

- 每个明暗主题均得到 1 个普通 `NSTextAttachment`，它是内联 SVG 的本地光栅图；`ReadingImageAttachment` 为 0，与该文件没有外链图片的内容一致。
- PNG 为 2200×1000，165,554 字节；实际布局约为 787×357.7，保留 1100:500 比例，整张图在滚动后的阅读视口内可见。像素检查有可见线条、文字、浅色背景与颜色变化。
- 阅读文本未泄露 `<svg`、`diagram-boundary` 等实现源码，无媒体警告。
- 浅色与深色 PNG 逐字节相同，SHA256 均为 `747706264b8c8acac3e1aa9328435e5d6877d0cf423822c6b33378e25a2d70d3`，图片没有随主题反色。
- 阅读器内存文本按既有规则将 CRLF 规范化为 LF；原磁盘文件没有写回。打开前与关闭后均为 39,494 字节，SHA256 均为 `0178d5e5e4f7ac97747137c11f15aa04571a42d35a12d36e4ab86ef7f20bb3d4`。

少量本机证据入口：[文件页原生截图](../本机验收/0.6.7-Mac构建32/ui-refactor/candidate-library-native.png)、[设置页原生截图](../本机验收/0.6.7-Mac构建32/ui-refactor/candidate-settings-native.png)、[cf 深色实际阅读视图](../本机验收/0.6.7-Mac构建32/ui-refactor/cf-regression/cf-dark-reader-attachment-1.png)、[cf 浅色实际阅读视图](../本机验收/0.6.7-Mac构建32/ui-refactor/cf-regression/cf-light-reader-attachment-1.png)。这些是候选构建／专项验证证据；最终安装后的截图见下方交付段。这些证据已归档到 `本机验收/0.6.7-Mac构建32/`，不加入 Git；临时编译与测试二进制已删除。本机验收链接仅在此工作区可用，不随公开源码上传。

## 执行环境与保留范围

实际运行和界面验证环境为 **Intel Mac / macOS 13.7.8**。universal 产物包含 x86_64 与 arm64；**arm64 仅完成编译和签名核验，未在 Apple Silicon 实机运行**。本记录不将 Windows 端结果或 Developer ID／公证作为本机验收结论。

旧构建 31 仅保留一份[回滚 ZIP](../本机验收/0.6.7-Mac构建32/pre-build32-backup/delivery-build31.zip)。本轮本机清理已删除三份内容相同的旧 app／解包目录；保留 ZIP 内的 14 个应用文件已与三份旧 app 逐一核对，完全相同。原 `cf.md`、真实文档与现有阅读数据继续保留；专项测试使用隔离目录。

本轮没有把超过 30 MiB 的单个文件直接发送给 AI。应用、安装包、缓存与大文件留在本机；验证使用源码、元数据、哈希和小型截图。

## 最终交付与安装验证

- 最终源码输入清单：[source-manifest.json](../本机验收/0.6.7-Mac构建32/ui-refactor/source-manifest.json)。构建前后的所有 Swift 源码和 Info.plist 哈希一致。
- [双架构构建日志](../本机验收/0.6.7-Mac构建32/ui-refactor-build-final.log)与[签名、图标尺寸、SHA256、ZIP 解包检查](../本机验收/0.6.7-Mac构建32/ui-refactor-artifact-check.log)通过。架构为 `x86_64 arm64`，目标 macOS 13.0+。
- 已安装 `/Applications/轻阅.app`；与交付 `.app` 的全部 14 个文件 SHA256 一致。旧应用通过正常退出后替换；本轮整理后仅保留上述单份 build31 回滚 ZIP，重复 app 已删除。
- 应用的关于面板实读：`版本0.6.7 · Mac 构建 32 (32)`。见[安装信息](../本机验收/0.6.7-Mac构建32/ui-refactor/installation.json)及[安装版运行结果](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/result.json)。
- [交付 ZIP](../交付产品/轻阅-macOS-0.6.7-交付.zip)：4,131,217 字节（约 3.94 MiB）。SHA256：`aa924d03c62db2f070db2a225c2e07cd86ecfddc957d45c21bde68b7b468e825`。
- 可执行文件 SHA256：`1632d090b39b24f3411aa568c836b87060735cd9d8adc47249b53136165a86e3`。

安装版使用隔离目录启动，先打开 cf.md，再明确打开生成的 `续读目标-B.txt` 并移动到末尾。正常退出后，连续三次以无文件参数重新启动；每次书房的继续阅读目标都是 B，点击后打开 B，退出后 `sourceAnchor=650`、`lastLine=42` 均保持一致。两个源文件哈希始终不变。见[逐次重启记录](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/restarts.json)，以及[第一次](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/restart-1-native.png)、[第二次](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/restart-2-native.png)、[第三次](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/restart-3-native.png)的原生窗口截图。普通 TXT／Markdown 及多文档位置的其他组合由 ResumePositionWorkflowTests 和 ReaderPresentationWorkflowTests 覆盖。

安装后的原生窗口复看：[cf.md 完整流程图](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/cf-installed-native.png)、[860×520 设置参数](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/settings-short-installed-native.png)、[四款原始彩色图标](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/icons-installed-native.png)、[关于面板](../本机验收/0.6.7-Mac构建32/ui-refactor/installed-smoke/about-installed-native.png)。修正后的六行参数左对齐，应用与取消可见；图标保留原色，SVG 图未反色。

原生测试结束后已退出隔离实例，并正常打开 `/Applications/轻阅.app`，使用原有数据与偏好。本段记录本机安装验收；GitHub 发布状态以最新发布记录和 Release 页面为准。

## 本机文件整理（2026-12-13）

清理可重建的编译／模块缓存、测试二进制、架构中间件、临时目录和两份验证程序；三份重复旧 app／解包目录去重后仅留一份旧版本回滚 ZIP。原 `开发空间/build/` 中的剩余日志、截图、源码输入哈希和安装验证记录整体迁移至 `本机验收/0.6.7-Mac构建32/`。今后的 `开发空间/build/` 继续只作可重建缓存。

本次原 build 目录逻辑大小为 **665,584,464 字节**，删除 **638,155,534 字节**（约 608.59 MiB），保留原始证据与单份回滚包 **27,428,930 字节**。移动前后对全部保留文件核对 SHA256，原始日志与 JSON 原文未改写；其中的旧路径仍表示当时执行位置。用户文件、原私有交接、已有 `本机备份/`、真实 Application Support 以及 Windows 工作区均未清理。详见[本机清理清单](../本机验收/0.6.7-Mac构建32/cleanup-local.json)。
