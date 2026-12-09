# Mac 0.6.6 构建 26：短文显示与配置编辑修复

**结论：短文只显示末行的问题已修复；JSON/配置从首页默认进入编辑模式。最终连续回归及保存面板专项合计 44 套、11,418 项检查通过，另含 FileCore 38 组；universal 构建通过，已安装并启动本机修复版 0.6.6 / 26。**

- 修复提交：`d7e9a86370fb95b7ee97381d841a41e6cb63ff9c`；源于构建 25 的 `6ad5de2`。
- 执行环境：Intel Mac / macOS 13.7.8，Swift 5.8.1 / SDK 13.3。
- 110 个最终源码、资源、脚本、样本、测试及当前使用说明已冻结，并逐一与修复提交核对。

## 问题与根因

用户反馈：JSON 打开后只看见最后一个 `}`，切换编辑模式才能看见完整内容。使用不含凭据的四行模拟 JSON 在构建 25 源码上独立复现：文本内容未丢失，视口高 596、实际内容高 136，却被滚动到 `origin.y=86`，首行被移至视口上方。

`scrollToSource` 将目标行移到顶部，但 `NSClipView.scroll(to:)` 不会自动把传入原点限制在有效范围。短文档恢复末尾锚点、编辑与预览切换及窗口缩放都可能走到同一路径。长文档切到短文档后保留旧高度的推测未得到验证，不作为本次根因。

首页打开路径还会无条件将文件切换到阅读模式，覆盖 JSON/配置本来的编辑默认值。用户已明确选择“JSON/配置默认编辑，Markdown 保留预览”。

## 修复行为

- 通过 AppKit 的 `constrainBoundsRect` 限制滚动原点，覆盖源文锚点导航、旧编辑像素位置恢复及图文准备后的视口恢复。保持实际光标和 `sourceAnchor`，不把末尾位置重置成开头。
- 首页继续、文件选择、批量打开及快速打开已存文件时，JSON、配置和代码进入编辑模式；Markdown 和 TXT 进入阅读预览。首页请求以实际文件类型决定模式。
- 切换默认模式时以该标签最新 `sourceAnchor` 定位编辑光标；明确的章节或摘录跳转优先。避免回到陈旧的编辑位置。
- 批量打开一次捕获首页上下文，首个标签激活后隐藏首页也不影响后续文件；同批的重复路径及符号链接别名去重。模态及会话恢复期间延迟执行保留请求上下文。
- 普通标签切换和显式保存的会话模式保留，手动切换预览继续可用。没有给 App 添加“旗舰版”标记。

## 验证范围

新 `ReaderPresentationWorkflowTests` 使用真实 AppKit 文本视图、布局管理器及 Coordinator；所有输入为模拟数据，不读取生产凭据文件或使用用户截图中的密钥。

覆盖短 JSON 首尾同时可见、反复编辑/预览、精确 EOF/末括号光标与锚点、旧编辑位置 `y=20000`、JSON 与 Markdown 会话恢复、短长文档切换及缩放；覆盖首页文件选择、旧预览标签复用、批次中首页隐藏、真实/别名重复请求和快速切换；用长 JSON 的中段位置检验模式改变不丢失锚点，并核对源文从未被改写。

| 验证项 | 最终结果 |
| --- | --- |
| 原始 `bash 开发空间/scripts/test.sh` | 2026-12-04 23:23:53–23:40:28 一次连续完成，43 套、11,395 项检查，另含 FileCore 38 组，退出码 0 |
| 独立 ModalSafetyTests | 最终源码重新编译，真实 NSSavePanel / XPC，23:44:29–23:44:36 运行；23 项，退出码 0 |
| 新增显示专项 | ReaderPresentationWorkflow 252 项；精确光标、锚点、首页通用入口、批次和别名去重均通过 |
| 既有高风险回归 | CloseSafety 160、UIWorkflow 97（含长文 EOF）、LayoutParity 120、ReadingHomeWorkflow 44、ReadingHomeState 246 项通过 |
| 构建及诊断 | Swift 5.8.1 / SDK 13.3，`x86_64 + arm64`，macOS 13.0+；回归与最终构建无编译警告 |
| 源码与交付 | Manifest、源码快照及工作区的全部 110 文件与修复提交一致，严格签名校验通过 |
| 本机安装 | `/Applications/轻阅.app` 全部 14 文件与交付 App 一致；原有 4 个会话路径保留，“关于轻阅”显示 0.6.6 / 26 |

时间均为 Asia/Shanghai。本轮仅核验 Intel / macOS 13.7.8 实际运行；Apple Silicon 完成架构编译但未实机运行，Windows、Developer ID 和公证不在本次范围。

证据：[最终连续回归](../../../verification/Mac0.6.6-build26-full-2026-12-04.txt)、[保存面板专项](../../../verification/Mac0.6.6-build26-modal-2026-12-04.txt)、[最终构建](../../../verification/Mac0.6.6-build26-build-2026-12-04.txt)、[产物核验](../../../verification/Mac0.6.6-build26-artifact-2026-12-04.txt)、[冻结输入](../../../verification/Mac0.6.6-build26-inputs-2026-12-04.json)、[源码及快照核验](../../../verification/Mac0.6.6-build26-source-proof-2026-12-04.json)、[安装核验](../../../verification/Mac0.6.6-build26-installed-2026-12-04.json)。

最终入口专项已单独重新编译运行，252 项检查通过，包含源文锚点、光标、源文件字节、首页文件选择与快速切换；见[入口专项记录](../../../verification/Mac0.6.6-build26-presentation-entrypoints-2026-12-04.txt)。

证据：[旧版失败复现](../../../verification/Mac0.6.6-build26-presentation-baseline-2026-12-04.txt)、[首轮修复验证](../../../verification/Mac0.6.6-build26-presentation-2026-12-04.txt)、[精确位置验证](../../../verification/Mac0.6.6-build26-presentation-final-2026-12-04.txt)。这些先行专项在后续补齐首页通用入口之前执行，最终结论以连续回归记录为准。

首次构建在加入批量别名去重时主动停止，`-preliminary` 日志及输入清单保留为过程证据；最终构建重新执行成功。原先因误解而添加 App“旗舰版”标记的临时产物不属于本次修复，已撤回，未加入本次 Git 提交。

## 原生呈现与交付

[编辑模式截图](../../screenshots/legacy/qingyue-build26-json-edit.png)及[末尾预览截图](../../screenshots/legacy/qingyue-build26-json-preview-eof.png)来自同一份模拟 JSON 的真实 Coordinator / AppKit 内容区，1180×760 点、2360×1520 像素。两模式滚动原点均为 0，首尾同时可见，EOF 锚点与光标均保持 45；原文字节未变。该独立验证不含 AppDelegate 系统菜单及标题栏，不能替代安装版全部 GUI 场景。见[复现源码](../../../verification/Mac0.6.6-build26-visual-repro.swift)与[几何记录](../../../verification/Mac0.6.6-build26-visual-2026-12-04.txt)。

- 交付目录：`交付产品/轻阅-macOS-0.6.6/`；ZIP：`交付产品/轻阅-macOS-0.6.6-交付.zip`。
- 可执行 SHA256：`1647efb6d8b879a5943a0f09fdc4b581faf9bcf8bf4a229a28d5db2afa5b7f21`。
- 源码快照 SHA256：`8d1939a7510be5e4b285400941f7dfbbad57de55cc7d95311b84973e01c4dd9a`。
- 本机回退目录：`交付产品/历史备份/本机升级-build25-to26-scrollfix-20261204-234641/`，保留构建 25 App、支持目录和偏好备份。
- 安装通过同文件系统原子交换完成；应用正常退出、重新启动并核对关于窗口，未读取或编辑用户凭据文件。

本次修复提交到 `macos` 分支；GitHub 的 `旗舰版` 分支保留 `6ad5de2` 所指向的构建 25 基线，便于对照。
