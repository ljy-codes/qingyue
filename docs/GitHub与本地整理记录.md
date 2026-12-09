# GitHub 与本地整理记录

## 当前合同同步（2026-12-09）

- 长期分支为 `main`、`mac`、`windows`。Mac 当前参考 0.6.7 / 构建 31 / `1eda754a54ec3eb609269e55808fc375b2245629`，平台标签目标 `v0.6.7-macos`；发布和下载核验结果另见 [发行合同](releases/0.6.7-macos.md)。本文件不将待执行的远端发布写成已完成。
- main 修订为 WIN-REWRITE-3，同步显式续读时间、文件身份/旧位置失效、主题预览、TXT只读排版与Tab两列规则，并同步机器参考和CASE。
- Windows 已有 `2612b1dacb98aabc629a5c313ee86d0fd63701ed` 和 0.6.6 Release。本轮不修改 Windows 实现或发布物，针对当前合同的执行状态为 NOT_RUN。
- 本地只清可重建缓存、自有夹具和已归档旧交付；包含用户状态的升级备份先保留有效恢复份，不能整目录误删。用户文档及真实运行数据不提交。
- 以下均为当时记录。旧分支名、清空状态、预留版本和“当前”仅指各历史日期，不覆盖上述现状。


## 2026-12-03 关闭规则冻结

用户已明确所有小关闭方式对未命名脏文档都需二次确认，旧HOLD-CLOSE语义阻塞解除。main已写明确认才删同UUID草稿、取消保留并停止批量、窗口关闭/退出同步保存和正式文件不删除。Mac修复目标0.6.4/build20待验收；Windows仍无实现，85个用例全部NOT_RUN。本文历史提交/版本状态不改写为通过。


## 2026-12-02 Windows 从零重写准备

- main当前合同改为[Windows重写规格](windows/README.md)，参考Mac0.6.2/build18/a181c48；工具、模块、数据、界面、渲染、测试和发布规则固定。
- windows已正常提交清空旧实现，仅保留入口/约束/忽略文件；[清空记录](windows/分支清空记录.md)含旧SHA、清空提交和离线bundle校验。
- 当前Windows全部功能为待实现，预留0.21.0/build1，未生成新应用/安装器/Release；历史Windows发布物未删除。
- Mac当前源码/本机应用/Release保持原状，本轮不修改Mac实现。

以下是历史交付记录，版本和状态不作为当前Windows实现声明。


参考仓库：<https://github.com/ljy-codes/api-workbench>。

## 历史交付状态（2026-12-01）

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

## 历史Windows边界（2026-12-01）

Windows 保留历史 `0.18.0` 线及既有 Release；本轮不修改 Windows 源码、版本、安装器或发布物。新文档自动保存、标签小 `×` 二次确认、正式保存清理草稿、同词弱高亮、复制和 Markdown 图展示等契约已写入 `main`，Windows 后续按[完整实现交接清单](Windows完整实现交接清单.md)独立实现和验收。

## 历史追溯

旧 Mac 构建、标签和 Release 已从当前交付入口清理，但全部实现提交仍保留在 Git 历史中。历史 Windows 发布物不因 Mac 整理而删除。
