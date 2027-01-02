# 轻阅 · 开发空间

当前版本：**旗舰版 0.6.8 · Mac 构建 43**。目标为 Intel 与 Apple Silicon Mac / macOS 13+，使用 Swift、AppKit 和系统文本组件，无第三方运行时。

当前分支为 `mac`；`main` 维护公共契约，`windows` 维护 Windows 实现。公开入口见[文档导航](../docs/README.md)、[变更记录](../CHANGELOG.md)、[构建 42 EPUB 修复验收记录](../docs/Mac0.6.8构建42EPUB修复验收-2027-01-01.md)与[构建 40 修复与功能升级图集](../docs/Mac0.6.8构建40修复与功能升级图集-2026-12-29.md)。构建 43 在构建 42 的基础上新增 EPUB 经典「黑纸白字」主题（`.black`），修复非良构 HTML 回退路径数字实体解码、未列入目录封面/前序页阅读顺序合并，并隔离 EPUB 偏好设置对文本阅读器配置的覆盖；核心回归 `EPUBBookTests` 117、`EPUBReadingStoreTests` 56、`EPUBReaderWorkflowTests --book` 834、`WorkspaceParityTests` 39、`EPUBIntegrationWorkflowTests` 107 全部通过。构建 41 的[初始交付验收](../docs/Mac0.6.8构建41EPUB严格验收-2026-12-31.md)与[深度问题记录](../docs/Mac0.6.8构建41EPUB深度测试验收与问题优化记录-2027-01-01.md)作为历史保留；构建 40 的 **53/53 套**历史结果继续保留。

构建 42 延续独立只读 EPUB 阅读链路：本机 ZIP/出版物解析、原生正文和图片、书内链接、按书籍指纹隔离的阅读记忆，以及书房和文件库入口。本轮处理深度测试的 E-01～E-12，包括重名/片段目录、命名实体、不可读存储保护态、Finder 文档声明、文件库与工作区、字体主题与偏好设置、长图缩放及文末锚点，并补充章节元数据与页脚；另修复同步保存时序、放弃进度后取消退出和章节快捷键缺绑定。EPUB 不进入文本编辑与源文件保存链路，不执行脚本；显示采用原生重排，不承诺完整网页 CSS 或固定版式还原。解析 **117 项**、存储 **55 项**、最终合成 renderer **185 项**、integration **104 项**通过；用户样例《“错误”的行为》renderer **827 项**通过，覆盖 **60/60 个内容页和 43 个图片附件**，原书哈希未变。827 已含合成 185 项，不能把两者相加。

## 目录

- `Sources/`：Mac 界面、文件读写、编辑、搜索、阅读、主题、工作区与批注；EPUB 核心位于 `EPUBBook.swift`、`EPUBReaderWindow.swift` 和 `EPUBReadingStore.swift`。
- `Resources/`：Info.plist、四款图标资源。
- `Samples/`：TXT / Markdown / JSON / YAML / 配置示例。
- `Tests/`：文件、文本、阅读、搜索、编辑、主题、布局、窗口与工作区流程测试。
- `scripts/build.sh`：编译、生成图标、签名、打包交付目录和 ZIP。
- `scripts/test.sh`：完整回归测试入口。
- `scripts/check-artifact.sh`：复核交付包版本、架构、签名、校验和与 ZIP 内容。
- `Windows/`：本树保留的 Windows 相关目录；最新 WPF 实现与发布以 [`windows` 分支](https://github.com/ljy-codes/qingyue/tree/windows)为准，当前 Windows 发布基线为 0.6.6 / 构建 1，本轮不执行 Windows 构建或验收。

## 构建

```bash
bash scripts/build.sh
```

输出：`../交付产品/轻阅-macOS-0.6.8/轻阅.app`、`SHA256SUMS.txt` 和 `轻阅-macOS-0.6.8-交付.zip`。构建缓存写入 `build/`，不提交到 Git。

官方附件名为 `qingyue-macos-universal-0.6.8.zip`，通过 Release 下载；本地产物目录不作为仓库下载链接。用户本地文件与备份保留原则见[本地文件说明](../docs/本地文件说明.md)。

默认目标为 universal（x86_64 + arm64）。可用 `QINGYUE_ARCH=x86_64` 或 `QINGYUE_ARCH=arm64` 选择单架构构建；`QINGYUE_MACOS_TARGET` 可显式提高最低系统版本，默认 macOS 13.0。

## 测试

```bash
bash scripts/test.sh
bash scripts/check-artifact.sh
```

主回归 **57/57 套通过，输出 14,976 checks，FileCore 另有 40 groups，退出码 0**，无缺失、重复或额外套件；其中保留 32 套纯模块结果，25 套 UI 在最终退出恢复修复后续跑。章节快捷键修复后的 renderer **185 项**及实际书籍 **827 项**增量重跑均退出码 0；主回归原renderer为170项、integration为101项；最终分别替换为185/104后去重有效14,994项，不能将该合并计算写作一次全量输出。WorkspaceParity **39 项**、独立 opt-in ModalSafety **23 项**通过。integration **104 项**最终重编通过、退出码0，包含清除最近与位置 6 项、退出取消 8 项及关闭回书房章节标题 3 项断言。最终执行证据与安装复核见[构建 42 验收记录](../docs/Mac0.6.8构建42EPUB修复验收-2027-01-01.md)。该记录同时列出实际样例、原生目录/排版/设置/文件库/Finder 验证及最终交付状态。

默认交付目标为 universal（x86_64 + arm64），使用 ad hoc 签名；最后章节标题修复后的最终构建/产物检查均退出码0，本机已于18:42:42安装 `/Applications/轻阅.app`（0.6.8/42），安装版与交付版哈希一致。最终包真实Finder界面冷打开、硬件章节键、关于、关闭回书房章节标题、完全退出后冷启动及继续阅读全部通过，App及ZIP哈希和证据见[构建 42 记录](../docs/Mac0.6.8构建42EPUB修复验收-2027-01-01.md)。不将交叉编译视为 Apple Silicon 硬件测试；Developer ID 签名或公证不在本机自动回归的通过范围。

## 约定

- 文件写回必须由用户明确保存；草稿只用于本机恢复，不自动覆盖原文件。
- 阅读与编辑共用主题 token，但阅读布局与编辑布局分别处理。
- 主题变更只影响显示，不改变编码、换行、保存策略或正文。
- 新增 Markdown 块、图片、图表和交互时，应同时补源文/显示范围、资源预算和错误降级测试。
- EPUB 阅读位置只写应用数据目录，不改写原 EPUB；阅读记忆因权限或 I/O 错误不可读取时，必须保留原存储并阻止覆盖。
