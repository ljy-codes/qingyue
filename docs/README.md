# 轻阅文档导航

维护日期：2026-12-09。当前 Mac 为 **0.6.7 / 构建 31**，Windows 发布基线为 **0.6.6 / Windows 构建 1**。长期分支为 `main`、`mac`、`windows`。

Mac 0.6.7 发布，最终交付的 **45 套全量回归通过**。当前发布状态、最终测试及附件以 [Mac Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos) 和[构建 31 记录](Mac0.6.7构建31Tab两空格-2026-12-09.md)为准；官方 ZIP 名为 `qingyue-macos-universal-0.6.7.zip`。本轮没有执行 Windows 验证。

## 当前维护入口

| 文档 | 用途 |
|---|---|
| [Mac 使用说明](../操作指导/使用说明.md) | 当前功能、操作、保存与续读边界 |
| [开发空间说明](../开发空间/README.md) | Mac 源码结构、构建与测试入口 |
| [跨平台版本与功能对齐规则](跨平台版本与功能对齐规则.md) | 平台分工、当前基线和独立验收要求 |
| [功能对照表](功能对照表.md) | 当前 Mac 参考行为与 Windows 核对项目 |
| [Windows 公开交接](handoff/Windows公开交接.md) | 公开分支、Release、主契约和后续对齐范围 |
| [本地文件说明](本地文件说明.md) | 当前交付、用户文件、备份、运行数据与缓存的保留范围 |
| [GitHub 与本地整理记录](GitHub与本地整理记录.md) | 当前发布整理状态及按日期保留的历史过程 |
| [配色方案](配色方案.md) | 7 套主题与经典中性深灰令牌；实际值以源码目录为准 |

公共功能契约维护在 [`main/docs/windows/README.md`](https://github.com/ljy-codes/qingyue/blob/main/docs/windows/README.md)。Windows 当前代码见 [`windows` 分支](https://github.com/ljy-codes/qingyue/tree/windows)，已发布基线见 [v0.6.6-windows](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.6-windows)。

## 0.6.7 发布与阶段证据

最终 GitHub 交付与整理结果见 [0.6.7 发布记录](Mac0.6.7发布与整理-2026-12-09.md)。

| 记录 | 归属 |
|---|---|
| [构建 31：Tab 两空格](Mac0.6.7构建31Tab两空格-2026-12-09.md) | 当前行为记录；两列 Tab 的输入、显示、整理和导出，以及最终验收入口 |
| [构建 30：TXT 预览与只读修复](archive/mac/0.6.7-development/Mac0.6.7构建30TXT预览与只读修复-2026-12-08.md) | 历史阶段；TXT 字面几何及格式化只读保护 |
| [构建 29：浅色首页修复](archive/mac/0.6.7-development/Mac0.6.7构建29浅色首页修复-2026-12-08.md) | 历史阶段；7 主题与首页明暗一致性 |
| [构建 28：实施与验收](archive/mac/0.6.7-development/Mac0.6.7构建28实施与验收-2026-12-08.md) | 历史阶段；中性深灰、续读、缺失/重建文件和设置预览 |
| [0.6.7 总方案](archive/design/Mac0.6.7续读与中性深灰方案-2026-12-07.md) | 方案来源及修订，最终行为以之后的构建记录和当前使用说明为准 |

各记录中的测试、SHA256 与截图属于明确标注的构建，不能当作其他构建的通过证据。`archive/design/0.6.7-mockups/` 是设计效果图；原生运行图及复核日志由对应验收记录引用。

## 更早的历史记录

- [Mac 0.6.6 / 构建 27 发布](archive/mac/legacy/Mac0.6.6构建27旗舰版发布-2026-12-06.md)
- [Mac 0.6.6 / 构建 26 修复](archive/mac/legacy/Mac0.6.6构建26短文显示与配置编辑修复-2026-12-04.md)
- [Mac 0.6.4 关闭安全修复](archive/mac/legacy/Mac0.6.4关闭安全修复与验收.md)
- [Mac 0.6.2 内嵌 SVG 修复](archive/mac/legacy/Mac0.6.2内嵌SVG修复与验收.md)
- [Mac 0.6.0 全覆盖验收](archive/mac/legacy/Mac0.6.0全覆盖验收-2026-12-01.md)

历史报告保留当时的事实和结论，包括旧 `macos` 分支名称、Windows 旧版本及当时的待定项；当前状态以本页上方维护入口为准，关闭契约已定稿。其他历史报告、issues 和原始日志按文件日期与构建号追溯。
