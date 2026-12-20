# 轻阅 Qingyue

本地文本阅读与编辑工具。Mac 使用 Swift/AppKit，Windows 使用 C#/.NET/WPF；`main` 保存公共合同、参考数据与发布索引。

| 平台 | 当前交付 | 下载入口 | 验收记录 |
|---|---|---|---|
| Mac | **0.6.7 / 构建 32**，macOS 13+，universal | [Mac 构建 35](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos-build35) | [Mac 页面重构验收](https://github.com/ljy-codes/qingyue/blob/bfb30eaa6c16e9da2b585d2f4f40b77d85abe12d/docs/Mac0.6.7构建32页面重构-2026-12-13.md) |
| Windows | **0.6.7 / 构建 5**，x64 自包含安装器 | [Windows 构建 5](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-windows-build5) | [Windows 页面重构验收](https://github.com/ljy-codes/qingyue/blob/4b8bbfdf1fe0828b30ee97383390b9bd414d0397/docs/verification/Windows0.6.7构建4页面重构-2026-12-13.md) |

两个 Release 已正式公开，服务端附件大小与 SHA256 均与已验收安装包一致。两平台分别验证；下载文件、校验值、实际执行范围与限制见[当前交付记录](docs/releases/2026-12-13-current.md)及[机器索引](docs/releases/current.json)。两个当前 Release 各有一个安装包，GitHub 历史附件已清理，源码标签继续保留用于追溯。

## 本轮页面与续读

共享导航连接书房、文件、批注、当前文档、设置与快速打开。书房使用紧凑续读卡和线性进度；文件页统一最近、固定和工作区；阅读工具栏收拢为目录、查找、Aa 与更多。设置按阅读排版、主题、图标分组，一个预览切换阅读/JSON，点击应用才保存，取消保留原设置。

沿用 7 套主题及明暗外观、4 款原始图标。续读依据最后明确打开或切换的文件，位置保存、固定和自动恢复不抢占选择；原始 cf.md 的 SVG 图片经过实际平台验证。关闭、草稿和原文件保护继续沿用既有规则。

## 分支与合同边界

| 分支 | 内容 |
|---|---|
| main | 功能/技术合同、合成样本、固定参考数据、验收登记与发布索引 |
| mac | Swift/AppKit 实现、测试与 Mac 交付 |
| windows | C#/.NET/WPF 实现、测试与 Windows 交付 |

[Windows 唯一执行合同](docs/windows/README.md) · [功能状态](docs/功能对照表.md) · [跨平台规则](docs/跨平台版本与功能对齐规则.md)

`WIN-REWRITE-3` 与其 97 个 CASE 保留 2026-12-09 的冻结输入和逐项登记；本轮两平台的独立测试结果没有自动改写为全部 CASE 通过。该合同的 Mac 构建 31 基线与历史报告继续追溯，当前下载使用上表的新入口。Windows 字面 Tab 的可视宽度仍采用原生排版，与 Mac 两列制表位存在已知差异；其他 DPI 与第二显示器等未执行范围见平台报告。
