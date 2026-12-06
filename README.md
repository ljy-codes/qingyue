# 轻阅旗舰版 · Windows

轻量的本地文本阅读与编辑工具，Windows 旗舰版。当前 **0.6.6 / Windows 构建 1（旗舰版，7 套阅读主题）**，此前另有 `v0.6.4-windows` 旗舰基线。，基于本项目既有 .NET 10 + WPF 原生实现构建与验收。

本分支为 Windows 旗舰版发布线：`v0.6.4-windows`（品牌基线）与 `v0.6.6-windows`（7 套阅读主题）。

## 构建与测试（Windows，需 .NET 10 SDK）

```powershell
# 构建全部工程
dotnet build 开发空间/Windows/Qingyue.Windows.slnx -c Release --nologo

# 全量测试（部分为 WPF，需在登录桌面 Session 1 运行）
# 详细步骤见 开发空间/Windows/scripts/test.ps1
```

- 入口工程：`开发空间/Windows/src/Qingyue.Windows`（WPF）与 `开发空间/Windows/src/Qingyue.Core`。
- 测试工程：`开发空间/Windows/tests/*`（21 个，含 UI/WPF 与核心逻辑）。
- 安装器脚本：`开发空间/Windows/installer`（NSIS）。

## 验收原则

- 每个发布版本都必须基于最终候选构建跑通全量测试并在 Windows 登录桌面做 GUI 证据。
- 测试使用隔离数据目录，不读写用户真实文件或凭据。
- 编译通过、测试数量或截图不能替代整体验收；未执行项如实记录。
