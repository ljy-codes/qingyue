# 轻阅 Mac 0.6.7 / 构建 31：Tab 两空格

> 发布前追加了最终 45 套全量回归，并整理了打包说明。当前 GitHub 包与最终 SHA256 见 [发布与整理记录](Mac0.6.7发布与整理-2026-12-09.md)；下文保留本阶段专项及当时包哈希。

日期：2026-12-09；分支：`mac`。按用户最终更正，以 **2 个空格**为准，已完成构建、核验和本机更新。

## 规则与实现

- 普通编辑按 Tab 输入两个空格，Shift+Tab 回退普通两空格缩进。产品按键与显示共用 `ReaderTabLayout.columns = 2`。
- 已有字面 Tab 使用当前字体两个空格宽度的周期制表位；清空系统默认的 28pt stops。行中 Tab 前进到下一个两列边界，例如 `a\tX` 与 `a X` 对齐、双 Tab 与四空格对齐。
- 编辑区 defaultParagraphStyle、已有 storage 及 typingAttributes 同步；切换标签、字体大小、偏好与高亮后仍保持该规则。输入法组合文本期间不重设属性。
- TXT / 结构化预览及 Markdown 字面代码块使用相同政策，字号变化后重算；原文 `\t` 和 UTF-16 锚点不因打开 / 预览而改写。
- 显式整理 TXT 时仅按两列展开行首 Tab，保留原有明确空格和行内 Tab；TSV 引号内字面 Tab 转两个空格。HTML 导出的 CSS 使用 `tab-size:2`，纯文本复制保留真实 Tab。
- Markdown 的四列代码识别等解析规则、列表结构和表格 Tab 导航保留其语法语义，未把解析常量批量替换。

## 验证

8 套专项、**3245 项检查全部通过**：

| 测试 | checks |
|---|---:|
| ReadingDocumentTests | 1009 |
| FormattingParityTests | 206 |
| ReaderPresentationWorkflowTests | 389 |
| ReaderMenusTests | 104 |
| TextEditingTests | 1086 |
| MarkdownTableEditingTests | 205 |
| MarkdownListEditingTests | 150 |
| RichReadingTests | 96 |

覆盖 10 / 14 / 22pt 的真实 TextKit 制表几何、14→18→14 的编辑 / 预览字号切换、真实 Tab / Shift-Tab、原文与磁盘字节、UTF-16 锚点、纯文本整理、TSV 与 HTML 输出；已有只读模式回归继续通过。

打包应用使用 `开发空间/build/tab-two-native/Support` 与自有夹具隔离检查。已逐图核验：编辑及预览中单 Tab 与两个空格的 X 起点重合，双 Tab 与四空格重合，行中奇数列案例正确；夹具原始 UTF-8 字节保持完全一致。未读取用户文档作为夹具。

截图：[编辑](screenshots/0.6.7-build31/tab-two-editor.png)、[预览](screenshots/0.6.7-build31/tab-two-preview.png)。

日志位于 `docs/verification/Mac0.6.7-build31-*-2026-12-09.txt`，源码清单为 [SHA256](verification/Mac0.6.7-build31-source-sha256.json)。

## 交付与安装

- 当前：**0.6.7 / Mac 构建 31**，macOS 13.0+，universal（x86_64 + arm64），ad-hoc 签名。
- 交付：`交付产品/轻阅-macOS-0.6.7/` 及对应 ZIP。
- ZIP SHA256：`83f2411bc5b870e5d95ddec0e64d5b8202b178a600446eaaebfdc635bd67b4ba`。
- 可执行 SHA256：`52117fe8b6b33c761b8949d42834dc6aa8ead44d1789a97013bd7fd0db23fd49`。
- [构建](verification/Mac0.6.7-build31-build-2026-12-09.txt)、[产物核验](verification/Mac0.6.7-build31-artifact-2026-12-09.txt)通过版本、架构、签名、图标、SHA256 和 ZIP 内容检查。
- 构建 30、旧安装及正常退出后的运行数据备份在 `开发空间/build/upgrade-backup-0.6.7-build30/`；本机 `/Applications/轻阅.app` 已更新并重新启动，安装二进制与核验过的交付物一致。
- 本轮采用上述专项回归，不将先前构建的全量记录当作本次测试结果。Apple Silicon 实机、Developer ID 与公证未包含在本机交叉编译核验中。
