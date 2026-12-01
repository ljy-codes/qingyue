# GitHub 与本地整理记录

参考仓库：<https://github.com/ljy-codes/api-workbench>。

## 当前状态（2026-12-01）

- 长期分支为 `main`、`macos`、`windows`；`main` 只保存功能契约和发布记录，Mac/Windows 源码分别留在对应平台分支。
- Mac 已升级为 `0.6.0` / 构建 `16`，`macos` 分支已推送并通过全量 Mac 回归。
- Mac 最新标签和 Release 为 `v0.6.0-macos`，仅保留 `轻阅-macOS-0.6.0` ZIP 和 `SHA256SUMS.txt` 两个附件；旧 Mac `v0.4.0-macos` Release 与标签已删除。Windows Release、标签和源码保持不动。
- GitHub ZIP 资产 `qingyue-macos-universal-0.6.0.zip` 服务端 SHA256 为 `9bc6c0e11c2267bc49194ac77d4126fc4b2225bc729f76b52a72aac85f4981ba`，与本地交付 ZIP 一致。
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
