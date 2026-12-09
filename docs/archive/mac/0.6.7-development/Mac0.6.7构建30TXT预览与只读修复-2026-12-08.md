# 轻阅 Mac 0.6.7 / 构建 30：TXT 预览与只读修复

> 后续同版本交付已更新至构建 31：[Tab 两空格规则](../../../Mac0.6.7构建31Tab两空格-2026-12-09.md)。下文保留构建 30 历史验收，原交付已备份至项目 build 目录。

日期：2026-12-08；分支：`mac`。已完成本地修复、专项回归、universal 产物核验和本机升级。

## 问题与最终行为

用户反馈 TXT 编辑排版合适，切到预览后却使用宋体、窄版心及大段距，空行被放大，仍显示可用的“整理 TXT”。原因是纯文本与 Markdown 共用了阅读字体 / 段距，预览工具栏与通用格式化入口未同时按只读模式限制。

- TXT 预览现在采用编辑区同字号的等宽字体、默认 tab 规则与全宽布局，边距沿用编辑器 18×20pt。保留原换行、连续空行、空格、制表符、中文、emoji 和末尾换行状态；不再在每个 LF 后附加段距，也不套用纸感的宋体或 680pt 版心。
- 编辑区行号尺在预览中隐藏，视口自然增加其原占宽度；不把这部分宽度变化误当文本内容改变。UTF-16 源文映射仍为精确一一对应。
- 预览隐藏并禁用整理 / 格式化工具栏按钮；通用格式化、JSON 整理及 Markdown 编辑菜单按模式禁用。菜单、快捷键或直接方法调用都不能借格式化切回编辑、改写预览来源。
- 编辑模式仍能显式整理 TXT，内容只在缓冲区修改并可单步撤销；实际保存策略不变。
- 进入预览、切换标签或类型时使旧格式化 token 失效。异步结果返回及弹窗确认后，重新检查模式、活动文档 ID、类型、UTF-8 源文、编辑区内容与 IME 状态，避免应用旧结果。已去除格式化回调中的自动切换编辑模式。
- Markdown 的正文阅读排版与结构化高亮沿原规则；阅读节奏回归改用 Markdown 自有正文夹具继续检验 prose 字体 / 行距 / 段距，而不再要求 TXT 套用该样式。

## 专项回归

| 测试 | 结果与重点 |
|---|---|
| ReadingDocumentTests | **555 checks**；与真实 plain NSTextView 逐行、逐 UTF-16 字形坐标比较，容差 0.01pt；覆盖多空行、tab、多空格、CJK、emoji、末尾有无 LF，并验证 MD / JSON 样式边界 |
| ReaderPresentationWorkflowTests | **347 checks**；保留原 252 项，新增 TXT 字号 / 等宽 / 全宽、相对 glyph 几何、三次来回切换的锚点和字节、只读格式化拦截、异步取消、回编辑整理与撤销及 JSON / MD 边界 |
| ReaderMenusTests | **104 checks**；在真实 TXT / JSON / MD 预览上刷新菜单，验证 12 个源文变更命令禁用、回编辑可用 |
| ResumePositionWorkflowTests | **86 checks**；验证 TXT 几何变化后点击、切标签、直接退出与重启续读仍正常 |
| ReadingHomeStateTests | **246 checks**；清单、重定位、失败重试、别名与 Markdown 阅读节奏恢复 |

以上 **5 套、1,338 项**全部通过。本轮按渲染及只读操作范围执行专项回归，未把构建 28 的全量记录当作本次结果。

日志：[文档排版](../../../verification/Mac0.6.7-build30-document-2026-12-08.txt)、[真实窗口流程](../../../verification/Mac0.6.7-build30-presentation-2026-12-08.txt)、[菜单](../../../verification/Mac0.6.7-build30-menus-2026-12-08.txt)、[续读](../../../verification/Mac0.6.7-build30-resume-2026-12-08.txt)、[首页状态](../../../verification/Mac0.6.7-build30-home-state-2026-12-08.txt)。

## 打包应用的原生检查

通过本机 `macos_automator` / System Events，在 `开发空间/build/txt-preview-native/Support` 隔离运行已打包 app，使用自有生成 TXT 夹具：

1. 编辑模式能看到并使用“整理 TXT”，实际字号、空行和缩进紧凑。
2. 从系统菜单切换为预览后，“整理 TXT”不再出现在窗口可访问按钮列表中，仅保留只读导航等操作；系统“编辑 → 格式化 / 整理文本”的 `enabled` 实际为 `false`。
3. 已逐图检查编辑 / 预览，预览的原生文本视觉保持原有相邻行节奏及缩进，空行仅来自源文件。夹具原始 UTF-8 字节保持完全一致。

截图：[编辑模式](../../screenshots/0.6.7-build30/txt-editor.png)、[预览模式](../../screenshots/0.6.7-build30/txt-preview.png)。按指定隔离进程的窗口 ID 采集，未读取用户 `自我测试.txt` 或 `auth.json` 作为夹具。

## 交付与升级

- 版本 **0.6.7 / Mac 构建 30**，macOS 13.0+，x86_64 + arm64，ad-hoc 签名。
- 产物：`交付产品/轻阅-macOS-0.6.7/`、`交付产品/轻阅-macOS-0.6.7-交付.zip`。
- ZIP SHA256：`0d84a51d8bebf621598566877f139061bd5f82265f3e505c33eace8c789f0c4f`。
- 可执行 SHA256：`0d42505a45ab45c037698e3e6cdb9db6efc42194d720e12d1fadb31e653ecd0c`。
- [构建日志](../../../verification/Mac0.6.7-build30-build-2026-12-08.txt)、[产物检查](../../../verification/Mac0.6.7-build30-artifact-2026-12-08.txt)、[源码 SHA256](../../../verification/Mac0.6.7-build30-source-sha256.json)。版本、双架构、图标、签名、SHA256、ZIP 内容均检查通过。
- 旧安装经正常退出，运行数据与构建 29 备份在 `开发空间/build/upgrade-backup-0.6.7-build29/`。`/Applications/轻阅.app` 已替换、核对版本 / 签名 / 二进制一致性并启动。
- 项目产物、临时文件和测试夹具均在项目内。Apple Silicon 实机、Developer ID 与公证未包含在本机交叉编译核验范围。
