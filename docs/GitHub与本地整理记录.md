# GitHub 与本地整理记录

参考仓库：<https://github.com/ljy-codes/api-workbench>。

## 当前Mac交付（2026-12-03）

- 最新Mac为0.6.4/build20，所有临时脏文档小关闭入口统一确认；[修复与验收](Mac0.6.4关闭安全修复与验收.md)。
- Release/标签为v0.6.4-macos，仅提供universal ZIP和SHA256。旧0.6.2 Mac发布物已清理，Windows历史发布物不动。
- ZIP SHA256：4465d64b2de56dafe8ca231f8b890df299247b64238a156e5dc8d55937fc50a8，与GitHub服务端一致。
- 全量回归通过，关闭专项160、UIWorkflow97、存储23组113项、保存面板专项23项通过。本机应用已替换，源码/已安装可执行文件一致。
- main更新关闭决议并解除HOLD-CLOSE，Windows代码保持已清空，85个用例仍未执行。
- 本地只保留0.6.4交付目录/ZIP，构建缓存已清理；用户cf.md未改写、未提交。


## 0.6.2 历史交付（2026-12-02）

- Mac 最新版本为 0.6.2 / 构建 18，修复正文内嵌 SVG 流程图显示为代码的问题；详情见 [修复与验收](Mac0.6.2内嵌SVG修复与验收.md)。
- `macos` 修复已推送，最新 Release/标签为 `v0.6.2-macos`。旧 Mac 0.6.0 Release/标签已清理，Windows 发布物不动。
- 最新 ZIP 为 `qingyue-macos-universal-0.6.2.zip`，GitHub SHA256 与本地均为 `cbbf310dfa571d5bdcc8379ca95e512910090771b834aad87101717061a62882`。
- `/Applications/轻阅.app` 已替换为 0.6.2 / 18 并验证实际图表；本地只保留 0.6.2 交付目录与 ZIP，构建缓存已清理。
- 用户的 cf.md 留在本机且未改写、未提交；跨平台质量分析继续暂停。

## 0.6.0 历史交付（2026-12-01）

- 长期分支为 `main`、`macos`、`windows`；`main` 只保存功能契约和发布记录，Mac/Windows 源码分别留在对应平台分支。
- Mac 已升级为 `0.6.0` / 构建 `16`，`macos` 分支已推送并通过全量 Mac 回归。
- Mac 最新标签和 Release 为 `v0.6.0-macos`，仅保留 `轻阅-macOS-0.6.0` ZIP 和 `SHA256SUMS.txt` 两个附件；旧 Mac `v0.4.0-macos` Release 与标签已删除。Windows Release、标签和源码保持不动。
- GitHub ZIP 资产 `qingyue-macos-universal-0.6.0.zip` 服务端 SHA256 为 `c68464716d55d7349eab50366917cb5ffa8047c081eaa644a8d410595b784875`，与本地交付 ZIP 一致。
- 本机 `/Applications/轻阅.app` 已切换为 0.6.0 / 构建 16，universal（x86_64 + arm64）并已启动；本地只保留 `交付产品/轻阅-macOS-0.6.0/`、对应 ZIP 和 SHA256，`开发空间/build/` 已清理。

## 0.6.0 验证

- `bash 开发空间/scripts/test.sh` 全量通过：UIWorkflow 96 项、WorkspaceStore 22 组/106 项、LayoutParity 119 项，以及文件核心、搜索、Markdown、图片、Mermaid、复制、窗口和主题回归。
- `bash 开发空间/scripts/build.sh` 生成 0.6.0 / 构建 16 universal 产物。
- `bash 开发空间/scripts/check-artifact.sh` 通过 Info.plist、架构、ad-hoc 签名、ICNS 1024px 槽位、ZIP 解包和 SHA256 校验。
- 关闭语义、UUID tombstone、选区高亮性能、更新筛选和 Windows 交接契约见 [Mac 0.6.0 方案与验收](Mac0.6.0方案与验收.md) 与 [跨平台版本与功能对齐规则](跨平台版本与功能对齐规则.md)。

## Windows 边界

Windows 保留历史 `0.18.0` 线及既有 Release；本轮不修改 Windows 源码、版本、安装器或发布物。新文档自动保存、标签小 `×` 二次确认、正式保存清理草稿、同词弱高亮、复制和 Markdown 图展示等契约已写入 `main`，Windows 后续按[完整实现交接清单](Windows完整实现交接清单.md)独立实现和验收。

## 历史追溯

旧 Mac 构建、标签和 Release 已从当前交付入口清理，但全部实现提交仍保留在 Git 历史中。历史 Windows 发布物不因 Mac 整理而删除。
