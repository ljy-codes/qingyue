# 轻阅 · Windows

本地文本阅读与编辑工具，当前版本 **0.6.8 / Windows 构建 12**。基于 .NET 10 + WPF，本次修复 TXT 自动标题中光标显示在末字左侧的问题。

- [下载 Windows x64 安装器及校验文件](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.8-windows-build12)
- [构建 12 验证记录与 Windows 实测图](docs/verification/Windows0.6.8构建12.md)
- [构建 11 验证记录与 Windows 实测图](docs/verification/Windows0.6.8构建11.md)
- [构建 10 验证记录与 Windows 实测图](docs/verification/Windows0.6.7构建10.md)
- [Windows 使用说明](操作指导/Windows使用说明.md)
- [构建、测试与安装器](开发空间/Windows/README.md)
- [Windows 构建 5 实机验收与交付](docs/verification/Windows0.6.7构建5实机验收与交付-2026-12-20.md)
- [Windows 构建 5 源码对齐与验证](docs/verification/Windows0.6.7构建5源码对齐-2026-12-20.md)
- [构建 3 续读修复验收](docs/verification/Windows0.6.7构建3续读修复-2026-12-13.md)
- [构建 2 界面与图片验收](docs/verification/Windows0.6.7构建2-2026-12-12.md)

## 构建 11

Markdown 选区可设置七种文字颜色，用 Ctrl+Alt+B 切换加粗。阅读、编辑和分屏模式都能从选区发起网页搜索。TXT 可分别设置自动标题化和输入光标，关闭标题化后仍可使用目录。

![Markdown 选区颜色](docs/screenshots/windows-build11/palette.png)

![网页搜索与 AI 入口](docs/screenshots/windows-build11/search.png)

## 构建 10

Markdown 默认采用 680 DIP 版心。短文自动收起目录，长文跟随阅读位置。支持脚注跳转、任务框、代码复制和图表放大。TXT 增加专注写作、章节统计、每日目标与本地历史版本。

![Windows Markdown 阅读](docs/screenshots/windows-build10/01-typography.png)

![Windows TXT 专注写作](docs/screenshots/windows-build10/06-focus.png)

## 构建 9

新增四套明暗主题与历史配置迁移、快速打开与章节跳转、批注筛选、Markdown 双向滚动、离线图表和 CSV 表格预览。TXT 支持选区整理、范围替换、上下文续号、行操作及空白符显示。超过 50 MiB 的文件仅打开尾部 8 MiB，超过 300 MiB 拒绝读取。

本地自包含程序位于 `交付产品/轻阅-Windows-x64/Qingyue.exe`，正式安装器为 `轻阅-0.6.7-Windows构建9-x64-setup.exe`（`45,017,955` 字节，SHA256：`49EB0129894647B8956F1CEC6A512809E416E937166E7ADBBCE50716BF3BE49A`，未代码签名）。直接导出 PDF 使用本机 Microsoft Edge。完整测试、SHA256 与实机截图见[构建 9 验证记录](docs/verification/Windows0.6.7构建9.md)。

## 构建 4 页面重构

统一左侧导航与紧凑工具栏，书房采用续读卡和最近文件，文件页统一最近、固定与工作区；阅读页收拢低频操作，侧栏改为单一内容选择器，设置改为分组与单一大预览。沿用构建 3 的续读记录规则，支持高 DPI、小窗口与原图查看。

## 构建 3 续读修复

修复旧会话文件漏登阅读清单、重新打开已有文件时仍显示旧首页，以及关闭标签自动回退抢占续读的问题。新建 TXT、JSON 和 Markdown 保存后也可续读；选择、快速打开或外部打开旧标签都会补登记。

## 构建 5 历史变化

- 修复 `cf.md` 中含空行、深缩进的多行 SVG 被拆成普通段落和代码块的问题；整张流程图按阅读宽度等比显示，保留文字、箭头和配色，并接入图文复制与 HTML 内嵌导出。
- 保留 7 套主题及明暗外观，经典深色正文改为 `#3C3C3C`；首页使用当前主题的背景与强调色。设置提供随选项变化的真实阅读/编辑预览，四套应用图标使用 Mac 的 1024px 原图。
- 首页按最后明确打开或切换的文件续读；固定仅影响清单排序。保存点击/滚动位置，返回首页及退出时同步；缺失文件跳过，同路径重建后不套用旧位置。
- TXT 预览保留空行、缩进、行尾空格和原有 Tab，使用编辑器等宽字体与同字号；预览中的整理命令保持只读。普通编辑按 Tab 插入两个空格，选中多行时整行缩进，Shift+Tab 回退缩进；Markdown 列表与表格优先使用其结构命令。

**已知平台差异：** 原有字面 Tab 字符的可视宽度仍采用 Windows 原生排版，尚未实现 Mac 的两列制表位。两端数据与实现独立，本次更新不表示全部行为完全相同。

## 构建 5 历史验收

最终候选构建在 Windows 11 真实交互桌面（Session 1，200% 缩放）完成全量回归：19 个测试程序全部退出 0；实际发布 `Qingyue.exe` 43 项生命周期与三次重启续读测试退出 0；`错误样例.md`（正文、13 项层级目录、归一化四列表格、滚动与设置预览）及 `cf.md` 实机打开与关闭通过；安装器契约（14 项）、目录选择、主题（19 项）与集成（25 项）测试全部通过。正式静默安装退出 0，265 个载荷文件逐个一致，安装后 `D:\专用工具\轻阅\应用\Qingyue.exe` 实机冒烟通过，真实用户数据零改动。完整范围、SHA256 与未实测项见[构建 5 实机验收与交付](docs/verification/Windows0.6.7构建5实机验收与交付-2026-12-20.md)。安装包未代码签名。

构建 5 Release 的 x64 安装器 `qingyue-windows-0.6.7-build5-x64-setup.exe`；SHA256 为 `754cf6ec4b6f5be774c7f5623ef493183a10ef9d4b6303d30ffcdd24b50547e0`。
