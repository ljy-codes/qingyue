# Mac 0.6.8 / 构建 41 EPUB 严格验收

日期：2026-12-31。构建 40 的历史报告保留在[修复与功能升级图集](Mac0.6.8构建40修复与功能升级图集-2026-12-29.md)。本文件记录构建 41 的最终验收：**57/57 套通过**，最终 universal 交付包已检查并切换到本机；独立模态安全 23 项另计。

## 版本与范围

最终版本为旗舰版 **0.6.8 / Mac 构建 41**，最低 macOS 13，交付为 universal（x86_64 + arm64），使用 ad hoc 签名。已在本机 macOS 13.7.8 / Intel 实际运行；Apple Silicon 未做硬件测试，Developer ID 签名与公证未执行。

EPUB 新增本机出版物解析、阅读顺序与目录、原生正文与图片、书内章节和锚点链接、阅读位置及进度恢复，并接入书房与文件库。阅读为只读，阅读记忆写入应用数据目录，原 EPUB 不写回。渲染采用原生文本重排，不承诺完整网页 CSS、脚本或固定版式还原。

## 实际出版物检查

使用用户提供的 `“错误”的行为 — 理查德・泰勒.epub`。以下为真实 AppKit 排版探针与专项测试结果；最终安装版的可见界面复核另记于下文。

| 检查项 | 已观察结果 |
| --- | --- |
| 出版物打开与阅读顺序 | 60/60 个内容页可读，无错误回调 |
| 原生正文 | 合计 244,633 个 UTF-16 字元，章节内容非空 |
| 本机图片 | 43 个图片附件成功加入正文，包含封面 |
| 文档布局 | 60 个内容页的文档宽度与视口一致，文档高度覆盖视口 |
| 滚动至末端 | 60/60 页可到末端，最终整本进度为 1.0 |
| 保存后重新打开 | 实际书中段保存后重新打开，章节及文字位置恢复；合成书另验证相对位置 0 和 1 的精确边界 |
| 长图中部保存后重新打开 | 合成封面及实际封面在图中部保存并重开，相同视口下滚动位置误差均不超过 1px |
| 初次布局前立即保存 | 既有文字偏移 503 保留，未被顶部位置覆盖 |
| 原书保护 | 阅读链路只读；原 EPUB 不进入源文件写回或编辑保存链路 |

早期排版探针遍历摘要：

```text
ALL chapters 60 bottoms 60 characters 244633 attachments 43 finalProgress 1.0 errors []
IMMEDIATE savedOffset Optional(503) expected Optional(503)
```

`EPUBReaderWorkflowTests --book` 最终已记录 **754 checks passed / exit 0**，日志为 `开发空间/build/tests/EPUBReaderWorkflowTests-final.log`，同时覆盖合成出版物及这本实际书。覆盖真实 attributed link 跳转、章节内 fragment、外链抑制、首尾按钮、短末页 100%、重复引用文字与过期偏移、初次布局前保存、620/840/1280 宽度重排、快速切节、错误打开保留当前书、实体与嵌套预算，长图中部保存后重开位置误差不超过 1px，以及原书字节不变。普通文字恢复用例显式确认锚点不属于图片附件，故意污染 `fraction` 或 `textOffset` 的原断言保留并通过。测试等待方式已改为确认主队列布局执行完成，避免仅等待固定时长产生误报。

复现实际书专项检查（仓库根目录）：

```sh
xcrun swiftc -module-cache-path 开发空间/build/tests/ModuleCache \
  开发空间/Sources/EPUBBook.swift 开发空间/Sources/EPUBReadingStore.swift \
  开发空间/Sources/EPUBReaderWindow.swift 开发空间/Tests/EPUBReaderWorkflowTests.swift \
  -framework AppKit -o 开发空间/build/tests/EPUBReaderWorkflowTests-probe
开发空间/build/tests/EPUBReaderWorkflowTests-probe --book '“错误”的行为 — 理查德・泰勒.epub'
```

## 本轮修复与保护范围

- EPUB 使用独立原生只读阅读窗口，正文、附件和书内链接在本机处理。
- 修复正文视图宽高和滚动容器布局导致的空白；按视口重排正文和图片。
- 图片解码移至 XML 解析完成后，修复封面及正文图片丢失；兼容封面 SVG 包装中的本机位图。
- 目录优先采用出版物目录标题，保留内容页序号；书房显示出版物标题与“第几节”位置。
- 章节切换与初次布局期间暂停位置保存，避免未完成布局时覆盖原阅读位置；普通文字恢复时优先校验原文字偏移，再尝试引用文字和相对位置。
- 修复长图中部保存后重开跳回图顶：图片内的不同滚动位置可能共用同一个附件字符锚点，恢复时对图片附件锚点优先使用已保存的节内滚动比例 `fraction`。合成封面和实际封面均新增中部保存、重开断言，相同视口下滚动位置误差不超过 1px；普通文字仍保留文字锚点优先及过期偏移回退验证。
- EPUB 前台的保存与关闭快捷键路由至阅读窗口；关闭设置等辅助窗口时优先处理辅助窗口。禁用可能操作隐藏文本的编辑及导出命令。
- 修复冷启动打开 EPUB 后被书房覆盖：Launch Services 可能在 `applicationDidFinishLaunching` 之前发出打开文件事件，先行打开的 EPUB 曾被启动收尾的书房呈现覆盖。启动收尾改为 `presentInitialWindowIfNeeded()`，已有 EPUB、文本、书房或文件库窗口可见时保留该窗口；没有窗口时才显示书房。新增无文档、文本及 EPUB 三类初始呈现断言，已随最终 60 项集成检查通过，最终安装版也已确认冷启动直接保留 EPUB 阅读窗口。
- 移除或重新定位当前书时取消延迟回调，避免旧窗口重新写回已移除记录；失败写入支持重试。
- 阅读记忆按书籍指纹校验，避免同路径不同内容之间的旧回调写入。
- 阅读记忆因权限或 I/O 错误不可读取时，保留原存储并阻止当前会话覆盖；已确认损坏的内容才进入隔离流程。
- 章节 XML 拒绝实体声明与外部实体，具有节点和嵌套深度预算；图片按资源限制与降采样流程呈现。

`EPUBIntegrationWorkflowTests` 最终已记录 **60 checks passed / exit 0**，包含新增的无文档、文本及 EPUB 三类初始呈现断言，以及实际菜单路由、隐藏脏文本隔离、辅助窗口关闭、书房标题与位置、继续阅读、快速打开、移除后运行 0.8 秒确认延迟保存不复活、保存失败重试、重定位与退出。最终日志为 `开发空间/build/tests/EPUBIntegrationWorkflowTests-final60.log`；新增启动断言前的 57 项结果另保留在 `EPUBIntegrationWorkflowTests-final57.log`。

独立 `ModalSafetyTests` 已记录 **23 checks passed / exit 0**；按脚本相同 UI 源码列表完成单次独立编译，编译日志为空，无警告或错误，真实 NSAlert / NSSavePanel 流程通过，隔离临时数据已清理。日志为 `开发空间/build/tests/ModalSafetyTests-build41-build.log` 与 `ModalSafetyTests-build41-run.log`。

## 最终自动验收与交付

完整回归 **56 套全部通过，退出 0**，最后两套为 `Build39VisualAndReadingTests: 56 checks passed` 与 `Build40FixesAndFeaturesTests: 96 checks passed`。再加独立执行、包含实际书的 `EPUBReaderWorkflowTests` 754 项，合计 **57/57 套通过**。最终集成 60 项替换完整回归日志中较早的 57 项结果，同一套不重复计数；独立 `ModalSafetyTests` 23 项另计。

| 项目 | 最终结果与证据 |
| --- | --- |
| 完整回归 56 套 | 通过 / exit 0，[完整日志](../开发空间/build/verification/build41/regression-56.log)；实际 EPUB 专项另计一套 |
| 实际与合成 EPUB 专项 | 754 项通过 / exit 0，`开发空间/build/tests/EPUBReaderWorkflowTests-final.log` |
| 最终 EPUB 集成 | 60 项通过 / exit 0，`开发空间/build/tests/EPUBIntegrationWorkflowTests-final60.log` |
| 独立模态安全 | 23 项通过 / exit 0，`开发空间/build/tests/ModalSafetyTests-build41-run.log` |
| 最终构建 | 0.6.8 / Mac 构建 41，universal，ad hoc 签名，exit 0，[构建日志](../开发空间/build/verification/build41/release-build.log) |
| 交付包检查 | 通过 / exit 0，包含 x86_64、arm64，两架构与版本、签名、清单及 ZIP 检查通过，[产物日志](../开发空间/build/verification/build41/release-artifact.log) |
| 最终本机切换 | `/Applications/轻阅.app` 已安装运行，与交付二进制一致；[最终核验记录](../开发空间/build/verification/build41/final-verification.json) |

交付目录为 `交付产品/轻阅-macOS-0.6.8/轻阅.app`，ZIP 为 `交付产品/轻阅-macOS-0.6.8-交付.zip`。

| 校验对象 | SHA-256 |
| --- | --- |
| 交付与本机 `LightReader` 二进制 | `c0e7fa9048d1c3c6a5969036696841444d4aeeff16d204df248fcbee92d6fd6e` |
| 交付 ZIP | `483749b47e9c4bba349c2d2076dd06a3f9a39eaead88614ad1b695bc5b2a3432` |
| 原 EPUB，验收前后均为 2,717,643 bytes | `0749dc261aec6cb001cd20bc6997cedc9712e03cacec01ff633fb30aa0518534` |

原 EPUB 验收前后字节数和 SHA-256 完全一致。

## 最终安装版界面复核

本机进程路径经 `libproc` 确认是 `/Applications/轻阅.app/Contents/MacOS/LightReader`，核验时 PID 为 `77845`。关于窗口实见 **0.6.8 · Mac 构建 41（41）**。打开用户指定的桌面书籍时已按其开书授权处理系统 Desktop 访问提示。

| 可见界面操作 | 结果 |
| --- | --- |
| 退出后冷启动打开实际书 | 直接显示 EPUB 阅读窗口，未被书房覆盖；显示 60 项目录 |
| 封面长图中部保存后重开 | 保存比例 `0.5`，重开比例 `0.499859`，保持图像中部 |
| 第 8 节正文中部保存、退出并重开 | 保存目标比例 `0.45`，存储比例 `0.449970856809`，重开比例 `0.449776568875`，正文中部恢复正常 |
| 最终停留状态 | 实际书第 8 节正文中部，运行最终安装版 |

界面证据：[冷启动记录](../开发空间/build/verification/build41/native-cold-open.json)、[最终正文恢复记录](../开发空间/build/verification/build41/native-final-resume.json)、[封面截图](../开发空间/build/verification/build41/final-cover.png)、[正文截图](../开发空间/build/verification/build41/final-reading.png)、[关于窗口截图](../开发空间/build/verification/build41/final-about.png)。

切换前应用备份保留于 `/Applications/轻阅.previous-build41-20261231-222313.app`。用户数据备份保留于 `开发空间/build/verification/build41/user-data-before-final-install-20261231-222313`。

构建 40 的全量 **53/53 套**历史报告继续保留。以上结论来自 Intel / macOS 13.7.8 的自动与界面验收；universal 中的 arm64 架构已通过产物检查，未进行 Apple Silicon 硬件测试。Developer ID 签名与公证未执行。
