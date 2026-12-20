# Windows 0.6.7 构建 5：源码对齐与验证

本轮 Windows 源码已按 Mac 构建 35 的格式化、表格编辑和主题行为对齐：

- TXT 多级数字标题识别、整理选项、续号和层级编辑；
- Markdown 表格网格编辑、显示宽度对齐、TSV 自动粘贴、Shift+Enter 单元格 `<br>`；
- 七套主题的明暗配色、语法色令牌和设置页选择；
- 格式化选项入口与只读/异步编辑保护。

本机验证：使用 .NET 10.0.405、`EnableWindowsTargeting=true` 完成 Windows 解决方案 Release 编译，0 警告、0 错误；`Qingyue.TextTests` 48 项中 47 项通过，唯一失败是 macOS 路径重解析保护在本机路径上的平台差异；文件、WPF UI、安装器和真实 EXE 操作需要 Windows 原生桌面继续执行。跨平台新增核心用例覆盖 TXT 标题、表格快照、表格 `<br>` 和表格规范化。

Windows 构建 5 的跨平台自包含目录 ZIP 已上传到 [v0.6.7-windows-build5](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-windows-build5)。
