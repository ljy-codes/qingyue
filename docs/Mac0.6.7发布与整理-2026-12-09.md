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
