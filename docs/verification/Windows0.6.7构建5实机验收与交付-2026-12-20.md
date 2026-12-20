# Windows 0.6.7 / 构建 5：实机验收与交付

记录时间：2026-12-20。远程实机：`LIUXINSHENG`（`192.168.1.104`，Windows 11，.NET SDK 10.0.400，200% 系统缩放，Session 1 交互桌面）。

## 本轮实机发现并修复的问题

1. **主题强调色对比度与资源回归（`ReaderTheme.cs`）**：
   - Session 1 运行 `Qingyue.UITests` 时发现 `classic-dark` 继续阅读按钮对比度未达到 4.5；根因为 `448f5af` 重写 `ReaderTheme.cs` 时将 `AccentForeground` 阈值改为 `luminance > 0.45`，并遗漏 `AccentForegroundBrush` / `AccentHoverBrush` 注册及 `SyntaxValueBrush` 映射。
   - 同时在 `Qingyue.ReadingOutcomeTests` 中捕获迁移枚举值（`Dark` / `Light` / `WarmPaper`）在 `Build` 中未保留传入 `Theme` 与明暗标志的问题。
   - 修复后 7 套主题 × 明暗 14 组配色对比度均达到 4.75–12.63，悬停变色、图标哈希与设置预览全部通过。
2. **Markdown 多列表格末列被挤压（`MarkdownPreview.cs`）**：
   - 在真实 Windows 桌面打开 `错误样例.md` 并截屏检查时，发现 4 列 Markdown 表格（`世界图集` 表格）的第 4 列被压缩至单字符宽并逐字竖排换行。
   - 根因为 WPF `FlowDocument.Table` 对 `TableColumn` 的 `GridUnitType.Star` 权重按 100% 累计分配，原始列宽权重合计超过 100（约 127）时前三列占满约 96%，末列仅余约 4%。
   - 修复为按比例归一化至 `100*`，保持各列相对比例与 `ReaderTableWindow` 展开比例不变；复验截图确认四列比例均衡、右侧边框完整、内容自然换行。

## 最终候选构建全量验证

- **编译**：`Qingyue.Windows.slnx`（21 个项目）Release 编译通过，**0 警告、0 错误**；产物文件版本 `0.6.7.5`（产品版本 `0.6.7+windows-build.5`）。
- **全量回归（Session 1 交互桌面）**：`test.ps1` 所列 **19/19 个测试程序全部退出 0**（含 `Qingyue.UITests`、`Qingyue.MarkdownTests`、`Qingyue.EditingTests`、`Qingyue.ImageTests`、`Qingyue.ClipboardTests`、`Qingyue.InstanceTests`、`Qingyue.ExternalChangesTests`、`Qingyue.NavigationTests`、`Qingyue.RecoveryTests`、`Qingyue.ReadingOutcomeTests`、`TextPositionTests`、`WpfAudit` 等）。
- **真实发布 EXE 生命周期（Session 1）**：`test-resume-lifecycle.ps1` 全部 **43 项检查退出 0**（含三次正常退出重启续读、二进程打开及原始文档字节未变校验）。
- **真实桌面样例渲染（Session 1，隔离数据目录）**：
  - `错误样例.md`：正文、引用、代码片段、13 项层级文档目录、四列表格、滚动、设置模态窗与书房页均正常显示，正常关闭退出码 0。
  - `cf.md`：正常打开与渲染，正常关闭退出码 0。
- **安装器验证**：
  - `test-installer-contract.ps1`：14/14 通过；
  - `test-installer-directory.ps1`：通过；
  - `test-installer-theme.ps1`（Session 1 私密桌面）：19/19 通过，0 失败；
  - `test-installer.ps1`（隔离 `QingyueInstallerTest`）：25/25 通过，测试夹具已卸载清理。
- **未实测项（NOT_RUN）**：系统级 100% / 125% / 150% 缩放切换、物理第二显示器跨屏迁移、安装包代码签名（`NotSigned`）。

## 正式安装切换与保留安装包

- **正式安装目录**：`D:\专用工具\轻阅\应用`（静默安装退出码 `0`）。
- **文件与版本核验**：`Qingyue.exe` 文件版本 `0.6.7.5`（SHA256：`E77B4909F50E13F0A89EEDB2F4390B6CE3952B70199C6590C53CA205682E953C`）；发布载荷 **265/265 个文件逐字节 SHA256 一致**（0 失配）；系统卸载登记为 `0.6.7 (Windows 构建 5)` / `0.6.7.5`。
- **用户数据与样本保护**：真实数据目录 `%LOCALAPPDATA%\Qingyue`（10 个文件，20,164 字节）安装与冒烟前后逐文件 SHA256 完全一致；`D:\专用工具\轻阅\cf.md`（SHA256：`0178D5E5E4F7AC97747137C11F15AA04571A42D35A12D36E4AB86EF7F20BB3D4`）原样保留。
- **安装后冒烟（Session 1）**：直接运行已安装的 `D:\专用工具\轻阅\应用\Qingyue.exe`（隔离配置）打开 `错误样例.md`，文档目录与正文正常呈现，正常退出码 `0`。
- **保留安装包**：`D:\专用工具\轻阅\轻阅-0.6.7-Windows构建5-x64-setup.exe`（`44,995,201` 字节），SHA256：`754cf6ec4b6f5be774c7f5623ef493183a10ef9d4b6303d30ffcdd24b50547e0`。旧构建 4 安装包已移除，远程根目录仅保留 `应用`、`轻阅-0.6.7-Windows构建5-x64-setup.exe` 与 `cf.md`。

## 实机截图

![已安装版本打开错误样例与目录](Windows0.6.7-build5-images/installed-exe-smoke.png)

![错误样例表格列宽修复后实机渲染](Windows0.6.7-build5-images/error-sample-scrolled.png)

![阅读外观与经典主题预览](Windows0.6.7-build5-images/error-sample-settings.png)

![书房续读卡与强调色按钮](Windows0.6.7-build5-images/error-sample-home.png)

![cf.md 实机预览](Windows0.6.7-build5-images/cf-preview.png)

机器摘要：[Windows0.6.7-build5-results.json](Windows0.6.7-build5-results.json)。
