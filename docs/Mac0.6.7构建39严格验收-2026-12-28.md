# Mac 0.6.7 构建 39 严格验收记录

验收日期：2026-12-28（UTC+8）。**结论：不通过。** 共确认 11 项产品问题：**2 项 P1、7 项 P2、2 项 P3**。两项 P1 分别影响 PDF 可读性，以及编辑后阅读内容和 HTML 导出内容的正确性，构成本次验收阻断项。

遵照“发现问题不要自己先修复，记录清楚即可”，本次只测试、记录和归档证据，没有修复产品，没有修改既有测试、脚本或交付应用，没有提交代码。文末列明验证边界，自动回归通过不等于这些未覆盖场景通过。

## 被验收对象与方法

| 项目 | 实际对象 / 方法 |
| --- | --- |
| 源码 | 分支 `mac`，提交 `7142a2759683a033408c0b28822d76196844ce6a`，重点审查构建 36–39 的更新 |
| 安装版 | `/Applications/轻阅.app`，0.6.7 / 构建 39，原生界面操作使用该安装版 |
| 交付版 | `交付产品/轻阅-macOS-0.6.7/轻阅.app` 与 `交付产品/轻阅-macOS-0.6.7-交付.zip` |
| 实机 | Intel / x86_64，macOS 13.7.8（22H730） |
| 编译工具 | Apple Swift 5.8.1，macOS SDK 13.3，最低目标 macOS 13.0 |
| 自动化 | 原有默认全量回归 + 单独 opt-in 模态诊断；未改断言或屏蔽失败 |
| 原生操作 | macos_automator / AppleScript-JXA / System Events；先读取实际窗口、菜单和 AX 控件，再选择目标 |
| 补充探针 | 从当前源码编译隔离探针，或原样摘取相关渲染函数；探针类型、控制组与端到端边界在专项报告中说明 |
| 隔离 | 独立测试进程及支持目录；只操作验收样例，原有用户窗口保留 |

## 已通过的检查

| 检查 | 结果 | 证据 |
| --- | --- | --- |
| 默认回归入口 `bash 开发空间/scripts/test.sh` | 52/52 套通过，14,430 项明确报告的 checks，另有 FileCore 40 组；退出 0，编译输出无 warning/error | [完整日志](verification/Mac0.6.7-build39-strict-full-2026-12-28.txt)、[结构化汇总](verification/Mac0.6.7-build39-strict-automated-summary-2026-12-28.json) |
| 单独 `ModalSafetyTests` | 23 checks 通过，编译与运行退出 0；包含真实 NSSavePanel/XPC 诊断 | [编译日志](verification/Mac0.6.7-build39-strict-modal-build-2026-12-28.txt)、[运行日志](verification/Mac0.6.7-build39-strict-modal-2026-12-28.txt) |
| 本次合计 | **53 套通过，14,453 checks，另有 FileCore 40 组**；分组数量未充作断言相加 | [汇总](verification/Mac0.6.7-build39-strict-automated-summary-2026-12-28.json) |
| 构建 36–39 专项旧回归 | 分别 16 / 65 / 51 / 56 checks 通过，已包含在上述默认 52 套内 | [完整日志](verification/Mac0.6.7-build39-strict-full-2026-12-28.txt) |
| 正式优化参数隔离编译 | 全部 56 个源文件，x86_64 与 arm64 均成功，均 0 警告 / 0 错误；通用产物两架构与最低系统版本正确 | [双架构编译记录](verification/Mac0.6.7-build39-strict-release-compile-2026-12-28.md) |
| 原交付校验脚本 | `check-artifact.sh` 通过 | [原始日志](verification/Mac0.6.7-build39-strict-artifact-2026-12-28.txt) |
| 独立安装 / 交付 / ZIP 核对 | 三份应用各 14 个常规文件的内容和权限一致；交付与 ZIP 目录各 16 个常规文件一致；ZIP CRC、解压及三份严格签名校验均通过 | [包核对报告](verification/Mac0.6.7-build39-strict-package-2026-12-28.md)、[逐文件证据](verification/Mac0.6.7-build39-strict-package-2026-12-28.json) |
| 使用说明一致性 | 源文、包外、应用内置、安装版及 ZIP 中共 6 份说明逐字节一致 | [包核对报告](verification/Mac0.6.7-build39-strict-package-2026-12-28.md) |

签名为 ad-hoc；上述通过仅代表当前应用签名和资源封存完整，不代表 Developer ID 或公证认证。正式编译产物放在隔离目录，未覆盖、签名或打包为既有交付；本次也不作可重复构建二进制逐字节一致的结论。

## 确认的问题

级别口径：P1 为核心输出或内容正确性问题，本次阻断验收；P2 为可复现功能错误；P3 为边界输入兼容性问题。所有条目状态均为 **已记录，未修复**。S 编号与安全专项一致，R 编号对应渲染专项第 1–6 节。

| 编号 / 级别 | 最小复现与预期 | 实际结果 / 影响 | 验证层级与定位 |
| --- | --- | --- | --- |
| **R-06 / P1** | 安装版打开验收 Markdown，从文件菜单导出 PDF；正文、代码及图表应正常朝向 | 实际 14 页 A4 PDF 的正文字形上下翻转，Mermaid 图表整体上下翻转，影响阅读 | **安装版原生端到端**。`ReaderWindow+DiagramsAndExport.swift:394,403,404,407,410,432`；[实际 PDF](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/strict-native-export.pdf)、[第 1 页](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/native-export-01.png)、[第 2 页](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/native-export-02.png) |
| **S-01 / P1** | 大于 24,000 UTF-16 单元的 Markdown 开始异步阅读排版，完成前切回编辑，将 ORIGINAL 改成 MODIFIED，等旧任务完成后再阅读 | 源文是 MODIFIED，阅读缓存却被旧任务重新写入 ORIGINAL；HTML 数据导出也使用旧正文 | **真实窗口逻辑隔离探针**，用队列信号量确定性放大竞争窗口；完整 HTML 保存菜单未跑。`ReaderWindow.swift:2156,2184,2185`；[原始输出](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.expanded.txt)、[错误 HTML](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/race-export.html) |
| R-01 / P2 | 宽 SVG/Mermaid 与已加载本地图片混排，生成 A4 打印输入；图形应受纸宽约束 | 同一 SVG：无已加载本地图时 491.28pt，有本地图时变为 680pt，超出 507.28pt 正文区域 | **真实打印输入对象探针**；尚未做该组合实际 PDF 像素裁剪确认。`ReaderWindow+DiagramsAndExport.swift:302,320,325,413`；[渲染原始输出](verification/Mac0.6.7-build39-strict-render-probe-2026-12-28.txt) |
| R-02 / P2 | 四反引号的 Markdown 示例代码围栏内含字面的三反引号 Mermaid 示例；应保留代码 | 后置 Mermaid 扫描将内部示例替换成 1 个图表，示例源码从阅读内容消失 | **原样图表处理函数探针**。`ReaderWindow+DiagramsAndExport.swift:29,45,89`；[渲染专项第 2 节](verification/Mac0.6.7-build39-strict-render-audit-2026-12-28.md) |
| R-03 / P2 | 长 Markdown 进入编辑 / 预览分屏，滚动右侧预览到初始屏幕外的 Python 代码块；应显示语言和复制按钮 | 末尾代码块可见，但语言 / 复制浮层缺失；同一位置改为阅读模式则正常显示 PYTHON 和“复制” | **安装版原生端到端，有同文件控制组**。`ReaderWindow.swift:1488,1490`、`ReaderPresentation.swift:178`；[分屏缺失](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/split-scroll-end.png)、[阅读正常](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/reading-scroll-end.png) |
| S-02 / P2 | 打开 300,001 个“中”，仅删除 1 字；今日新增应仍为 0 | 今日新增跳为 300,000，影响写作统计和目标状态 | **真实 `textDidChange` / 统计存储路径探针**。`ReaderWindow.swift:43,1447–1452`；[原始输出](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.expanded.txt) |
| S-03 / P2 | 阅读态正文含 Markdown 链接后，选中可见的“乙丙丁戊”4 字并查看统计 | 显示“选区 1 字”；把显示选区偏移直接用于源文，实际切到了 `](ht` | **真实面板刷新探针**。`ReaderWindow+WritingAndHistory.swift:170–175`；[原始输出](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.expanded.txt) |
| S-04 / P2 | 合法带 BOM 的 UTF-16 LE / BE 文本，显式指定编码尾部读取；应得到尾部文本 | 完整打开正确，尾部却报二进制 / 不支持编码；52,494,338 字节生产阈值样例及默认 8MiB 尾部同样失败 | **真实文件核心路径探针**，切片为偶数字节对齐，排除了半个代码单元。`TextFile.swift:314,325`；[编码原始输出](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/tail-codec.expanded.txt) |
| S-05 / P2 | 编辑混合 LF / CRLF 文件，保存时选择“统一为 LF”；应正常保存且留下手动历史 | 正文已正确保存为 LF、界面显示已保存，但历史为 0；随后普通 LF 保存产生 2 份手动历史 | **安装版原生端到端，有同环境普通保存控制组**。`ReaderWindow.swift:1307–1308,1316–1323`；[完整操作与时间线](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/README.md)、[0 份历史](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/mixed-history-empty.png)、[普通保存 2 份](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/mixed-history-normal-control.png) |
| R-04 / P3 | Mermaid 开围栏为 3 个反引号，合法闭围栏为 4 个；应正常渲染 | 0 图表、0 提示，静默降级成源码 | **原样图表处理函数探针**。`ReaderWindow+DiagramsAndExport.swift:29`；[渲染专项第 4 节](verification/Mac0.6.7-build39-strict-render-audit-2026-12-28.md) |
| R-05 / P3 | 代码语言写 `mermaid-example`，正文恰为合法图表；应保留该语言的字面代码 | 被错误识别为 Mermaid，生成 1 个图表 | **原样图表处理函数探针**。`ReaderWindow+DiagramsAndExport.swift:29`；[渲染专项第 5 节](verification/Mac0.6.7-build39-strict-render-audit-2026-12-28.md) |

S-01 的实际源文件保存已单独验证，落盘仍是正确的新正文；PDF 路径也从新源文构建，因此不将其扩展为“源文丢失”或“PDF 使用旧缓存”。R-06 是独立的 PDF 朝向错误。S-05 只将缺少历史快照计为确认缺陷，混合换行分支的行边变更标记基线遗漏仍仅为静态发现；统一 CRLF 的按钮路径未单独原生复现。

详细复现、控制组、原始输出和源码定位见 [安全与工作流专项](verification/Mac0.6.7-build39-strict-safety-audit-2026-12-28.md) 与 [渲染专项](verification/Mac0.6.7-build39-strict-render-audit-2026-12-28.md)。对应 [安全探针与原生证据说明](verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/README.md)、[渲染证据目录](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/) 和 [渲染探针重跑说明](verification/Mac0.6.7-build39-strict-render-evidence-2026-12-28/probe/README.md) 保留复核材料。

## 文档与测试覆盖观察

以下未加入 11 项产品缺陷统计，供后续整理：

| 位置 | 观察 |
| --- | --- |
| [根 README](../README.md:3) | “当前发布 / 本轮更新 / 交付”仍为构建 38，落后于被验收的 39 |
| [开发空间 README](../开发空间/README.md:3) | 仍称构建 36、50 套测试；当前默认入口实际为 52 套 |
| [本地文件说明](本地文件说明.md:3) | 当前 Mac 与证据入口仍指构建 32 |
| [文档索引](README.md:29) | “本轮发布与整理”仍指构建 32，且后面仍标“当前本机交付”，与首段的构建 39 冲突 |
| [构建 39 图集](Mac0.6.7构建39视觉与阅读编辑升级与Windows参考图集-2026-12-28.md:136) | 写 53/53 套而未说明 ModalSafety 单独执行；本次确认的口径是默认 52 + opt-in 1，不能称默认脚本一次运行 53 套 |

现有 PDF 检查侧重文件签名、可解析和页数，未验证文字实际朝向；Build39 代码复制测试覆盖初始代码块，未覆盖分屏滚动；异步缓存、统计阈值、显示选区与源文坐标、混合换行保存后的历史等组合场景亦有覆盖空缺。这解释了回归全过但严格验收仍发现问题的结果。

## 边界、环境恢复与完整性

- 原生功能只在本台 Intel / macOS 13.7.8 验证；arm64 是交叉编译通过，没有 Apple Silicon 实机运行结论，也未覆盖其他 macOS 版本。
- 没有把全部菜单、真实联网更新服务、全部外设打印和长时压力运行列为通过。宽图混合图片的对象宽度错误已确认，实际 PDF 裁剪像素尚未验证；HTML 旧缓存已确认到实际数据导出路径，完整保存菜单未执行该竞争场景。
- 中文输入法曾令自动输入标记和预期不同，并令候选窗改变窗口索引；原始失败及后续控制证据保留。此类自动化输入 / 目标选择问题未计作应用缺陷。
- 隔离测试应用已正常退出，原有用户进程及窗口保留并恢复前台；剪贴板原有 4 种格式的数据逐字节核对一致。系统另合成了 UTF-16 格式，因此最初按格式总数相等的检查为 false，后续逐项数据核对全部为 true。
- 未发现本次 LightReader / 轻阅命名的 macOS 崩溃报告；这不构成所有异常均不存在的保证。
- 测前保存了源码、测试、脚本及 Info.plist 的 116 项 SHA-256、安装版和交付版关键哈希；测后复核未变化，已跟踪文件无差异。只新增本次验收文档 / 证据；未创建修复提交。

完整性记录：[测前输入清单](verification/Mac0.6.7-build39-strict-inputs-2026-12-28.json)、[测后完整性与恢复核对](verification/Mac0.6.7-build39-strict-final-integrity-2026-12-28.json)。
