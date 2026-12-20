# Windows 0.6.7 构建 5：进度记录

记录时间：2026-12-20。用户要求暂停远程 Windows 操作后，当前状态如下。

## 已完成

- Mac 分支 `1b96ada` 已推送；Mac 构建 35 Release：<https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos-build35>。
- Windows 分支 `e9fc46e` 已推送；Windows 构建 5 Release：<https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-windows-build5>。
- `main` 已指向 Mac 构建 35 与 Windows 构建 5 下载入口。
- Windows 代码已完成 .NET 10 Release 交叉编译：0 警告、0 错误；核心文本回归 47/48 通过，剩余失败是 macOS 路径重解析保护在本机路径上的平台差异。
- `错误样例.md` 已用 Windows Core/Markdown 同一套代码检查：9,666 字符、111 个块、13 个标题、81 个列表项、2 个表格；源范围合法、偏移映射完成、Markdown 格式化幂等，无解析异常。详见[错误样例验收](Windows0.6.7构建5错误样例验收-2026-12-20.md)。

## 远程 Windows 状态

- 远程主机：`192.168.1.104`，账号：`nb-liuxinsheng`；SSH 已验证登录，系统 Windows 11，PowerShell 5.1，.NET SDK 10.0.400，Git 2.54.0。
- 已将 Windows 源码压缩包和 `错误样例.md` 传到远程用户目录。
- 首次 ZIP 解压在 Windows PowerShell 中出现 UTF-8 中文目录名乱码，因此没有继续用该目录构建。
- 随后启动从 GitHub `windows` 分支直接克隆到远程机，以保留 UTF-8 文件名；用户要求暂停时该克隆仍在进行，已发送中断并停止后续命令。
- 因暂停，远程 Windows 原生 WPF 窗口、安装器、实际 EXE 启动以及 `错误样例.md` 的桌面渲染尚未标记为通过。

恢复时应从远程 Git 克隆目录继续，优先执行 `scripts/test.ps1`，再用真实交互桌面打开 `错误样例.md`，检查正文预览、标题目录、引用、表格、代码块、滚动和窗口关闭；不要把本机无头结果替代远程 Windows GUI 结果。
