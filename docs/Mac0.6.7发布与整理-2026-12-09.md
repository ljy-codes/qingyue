# Mac 0.6.7 / 构建 31：GitHub 发布与本机整理

日期：2026-12-09。功能与构建号维持已经验收的 0.6.7 / 31；本轮整理维护文档、补最终全量回归并重打包使用说明。

## 最终结果

- Mac 源码与测试在 `mac`，公共合同在 `main`，Windows 实现与已有 Release 在 `windows` 独立维护。
- [Mac 0.6.7 Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos)，附件为 `qingyue-macos-universal-0.6.7.zip` 与 `SHA256SUMS.txt`。
- 当前功能：7 主题的经典中性深灰、设置真实预览与明暗一致；最后明确选择与源文续读；缺失文件静默和替换身份识别；TXT 字面只读预览；两列 Tab 输入、显示、整理与导出。
- 使用说明与各平台当前事实已统一，历史方案/旧验收/旧截图移入 `docs/archive/`；作废及重复生成物从当前目录精简，原件可从 Git 历史追溯。

## 最终验证

`bash 开发空间/scripts/test.sh`：**45 套通过，16,315 项 checks，另有 FileCoreTests 38 组，退出码 0**。这是最终源码的独立全量结果，不以旧构建专项替代。

[全量日志](verification/Mac0.6.7-build31-release-full-2026-12-09.txt) · [构建](verification/Mac0.6.7-build31-release-build-2026-12-09.txt) · [产物核验](verification/Mac0.6.7-build31-release-artifact-2026-12-09.txt) · [源码及打包输入哈希](verification/Mac0.6.7-build31-release-source-sha256.json)。

- 版本 0.6.7 / 31、universal（x86_64 + arm64）、最低 macOS 13.0、ad-hoc 签名、四款图标、SHA256、ZIP 内容通过检查。
- ZIP SHA256：`1dd6cb48ce9bdf9f035172a2cc3c55a846c7bee85bc2e4cb203055a6a2d6e743`。
- 可执行 SHA256：`3a9272a88959dd3d7158a6fd2400e04aff570e56054f2ad1de3258efb21d8598`。
- 对原生界面、续读和两列 Tab 的专项及截图详见[当前构建记录](Mac0.6.7构建31Tab两空格-2026-12-09.md)。
- 本机执行环境为 Intel Mac / macOS 13.7.8；未执行 Apple Silicon 实机、Developer ID、公证或 Windows 本轮验证。

## 本机保留范围

源码、测试、资源、构建脚本、当前维护说明及历史证据保留；当前交付目录/ZIP/SHA256 与已安装应用保留。`自我测试.txt`、原私有交接文档和 `本机备份/` 只留本机，由 Git 忽略。

真实应用数据仍位于 `~/Library/Application Support/LightReader`。历次升级前的运行数据/偏好备份已合成一个私有归档并逐文件核对；清理对象为发布核验后的 build 缓存、测试临时目录和旧产品，保留结果与远端核对写在本页末尾。

## 发布完成与清理核对

- `mac` 发布源码提交：`1eda754a54ec3eb609269e55808fc375b2245629`，标签 `v0.6.7-macos`；`main` 契约提交：`85da249e9a8beabd6d064beac295f30f13a16ae2`。后续 Mac 提交仅补充本次发布和清理证明。
- 正式 Release 已公开（非 draft / prerelease），ZIP 和校验文件已上传；GitHub 服务端 asset digest 与本地 ZIP SHA256 完全一致。现有 Windows 引用和发布物保持原状。
- 本机 CDN 回下载较慢，45 秒重试只接收了部分数据，未把回下载记为成功；远端完整性使用 GitHub 服务端 SHA256 验证。
- 本地清理前逻辑大小约 1768.0 MiB，清理后约 72.5 MiB（磁盘占用约 78 MB）；移除约 1695.5 MiB 的缓存、测试临时目录、旧 app 和旧 ZIP。
- 私有恢复归档保留 13 组历史运行数据 / 偏好备份，34 个文件在归档前已逐一核对 SHA256；真实 Application Support 数据和活动 Windows 工作区未删除。
- `/Applications/轻阅.app` 与当前 Release 的可执行文件及使用说明一致，签名复核通过并已重新启动。

证明：[远端引用与资产](verification/Mac0.6.7-release-remote-2026-12-09.json)、[本机清理](verification/local-cleanup-2026-12-09.json)。
