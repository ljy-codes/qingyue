# GitHub 与本地整理记录

项目仓库：[ljy-codes/qingyue](https://github.com/ljy-codes/qingyue)。

## 当前发布整理（2026-12-13）

Mac 0.6.7 / 构建32 与 Windows 0.6.7 / 构建4 已发布。当前下载、源码标签、服务端包哈希及本地／远端清理结果见[发布与清理记录](发布与清理-2026-12-13.md)。GitHub 每个平台仅保留一个当前安装交付附件；历史源码标签保留。Mac 旧构建31的三份重复 app 已删除，只留单份本机回滚 ZIP；验收证据迁入 `本机验收/`，构建缓存可重建。

以下是原日期的历史状态，不能当作当前版本或附件清单。

## 历史发布整理（2026-12-09）

已完成：`mac` 与 `main` 已推送；[Mac 0.6.7 Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos)及 ZIP / SHA256 已公开，服务器资产哈希与本地一致。本机缓存和旧产物已清理至约 78 MB，个人文件与一份恢复归档保留。详见[发布与整理结果](Mac0.6.7发布与整理-2026-12-09.md)。

- 长期分支为 `main`、`mac`、`windows`。Mac 当前交付为 **0.6.7 / 构建 31**，发布入口为 [v0.6.7-macos](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos)，官方附件名 `qingyue-macos-universal-0.6.7.zip`。
- 最终交付的 45 套全量回归全部通过：16,315 checks，另有文件核心 38 组，退出码 0。各轮专项、原生截图、产物检查及最终状态见[构建 31 记录](Mac0.6.7构建31Tab两空格-2026-12-09.md)与[文档导航](README.md)，不把旧构建的通过记录当作最终候选结果。
- Windows 分支公开提交 `2612b1d` 已有 [0.6.6 Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.6-windows)。本轮维护 Mac 及公共文档，未执行 Windows 构建、自动测试、安装或 GUI 验收；对齐要求见[公开交接](handoff/Windows公开交接.md)。
- 本机保留源码、测试和必要文档，当前 app / ZIP / SHA256，一份 `本机备份/` 归档，以及原用户测试文件、原私有交接文档和真实运行数据。用户文件、私有交接、运行数据、备份归档与可重建 build 缓存不提交；具体落位见[本地文件说明](本地文件说明.md)。旧产品与 build 缓存在发布核验后按该规则整理。

以下内容为原日期的历史记录，保留当时的分支名称、版本、测试范围与整理结果；不作为当前版本或当前平台状态。

## 2026-12-04 历史 Mac 交付

- 最新本地Mac为0.6.6/build24；默认启动进入浮光书房，首页复用阅读清单、工作区、摘录、设置和快速打开真实入口。
- 本轮只生成本地 universal ZIP 和 SHA256，尚未创建 GitHub Release 或标签；0.6.4 Release 保留为历史下载入口。
- 当前 LightReader SHA256：1ed26a2d53e0189437ff9655683473ce44fc5a7c243cc94e42bd05a979c9560c。
- 构建24完整回归分段通过，新增首页53项/流程44项/隔离18项，universal 构建和产物检查通过；`/Applications/轻阅.app` 已替换为0.6.6/build24，安装包与交付包可执行文件一致；已正常退出旧进程并重新启动，确认显示“轻阅 · 浮光书房”首页。
- main更新关闭决议并解除HOLD-CLOSE，Windows代码保持已清空，85个用例仍未执行。
- 构建24源码已纳入本地提交018fa64，交付附源码快照/BuildManifest和回归记录；本地保留0.6.6交付目录/ZIP与旧构建历史备份。用户cf.md未改写、未提交。


## 0.6.2 历史交付（2026-12-02）

- Mac 最新版本为 0.6.2 / 构建 18，修复正文内嵌 SVG 流程图显示为代码的问题；详情见 [修复与验收](archive/mac/legacy/Mac0.6.2内嵌SVG修复与验收.md)。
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
- 关闭语义、UUID tombstone、选区高亮性能、更新筛选和 Windows 交接契约见 [Mac 0.6.0 方案与验收](archive/mac/legacy/Mac0.6.0方案与验收.md) 与 [跨平台版本与功能对齐规则](跨平台版本与功能对齐规则.md)。

## Windows 历史边界（原 0.18.0 阶段）

此段记录旧 0.18.0 阶段的维护边界，当前 Windows 发布基线已是 0.6.6，见本页顶部。原阶段保留历史 `0.18.0` 线及既有 Release，当时未修改 Windows 源码、版本、安装器或发布物；新文档自动保存、标签小 `×` 二次确认、正式保存清理草稿、同词弱高亮、复制和 Markdown 图展示等契约写入 `main`，要求 Windows 按[完整实现交接清单](Windows完整实现交接清单.md)独立实现和验收。

## 历史追溯

旧 Mac 构建、标签和 Release 已从当前交付入口清理，但全部实现提交仍保留在 Git 历史中。历史 Windows 发布物不因 Mac 整理而删除。
