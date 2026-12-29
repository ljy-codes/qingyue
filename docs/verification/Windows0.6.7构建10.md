# 轻阅 Windows 0.6.7 构建 10 验证记录

2026-12-29 · Windows x64 · .NET 10 WPF · 文件版本 `0.6.7.10`

应用与测试提交为 `8b9c6efc7c71eee64e5b94d1771a0c13ded4f66f`。参考 [Mac 构建 39 固定版本图集](https://github.com/ljy-codes/qingyue/tree/7142a2759683a033408c0b28822d76196844ce6a/docs/screenshots/0.6.7-build39)。构建 38 的宽表、内嵌 SVG 和反斜杠处理沿用 Windows 既有实现。

## 验证结果

| 检查 | 退出码 | 实测结果 |
|---|---:|---|
| Release 全量 `scripts/test.ps1` | 0 | 19 个程序，含 WPF 527 项、Markdown 53 项、阅读 80 项、复制 61 项，阅读指针审计 0 失败 |
| Edge 中文分页 PDF | 0 | 随全量运行，开启 `QINGYUE_TEST_PDF=1`。等待文件写入结束后再交付 |
| 自包含发布、NSIS Solid32 | 0 / 0 | 265 个载荷文件，共 140,924,380 字节 |
| 安装器契约、目录、主题 | 0 / 0 / 0 | 14、10、19 项通过 |
| 安装器首屏 | 0 | 可直接选择路径及开始安装 |
| 隔离安装及清理 | 0 / 0 | 25 项安装集成、10 项独立清理，覆盖升级、防降级、文件占用、关联、保留数据卸载及清理边界 |
| 发布版进程生命周期 | 0 | 43 项通过。文件页、快速打开、二进程转发、续读与连续三次重启，4 份合成原件哈希不变 |

最初两次进程测试中，前台模拟按键分别在文件页和切换阅读时超时。最终脚本改用 Windows UI Automation 选择目标进程中的控件，直接验证可见文档、阅读进度和持久化结果。键盘快捷键未在该轮进程测试中重测。

## 产物

- 安装包 `qingyue-windows-0.6.7-build10-x64-setup.exe`，45,030,738 字节，未签名。
- 安装包 SHA256 `3B71F3AD4E0F493619CE05B331CD5E97BE462BAD2178E238644607B114C6A1AB`
- Qingyue.exe SHA256 `57A1E059E934BCB3586CE0EE31137B38FCA61793E0D2FC2113E0F1A5B48127FF`

## 本机切换

原应用正常退出。管理员授权尚未完成时，先备份并替换原目录中有差异的四个文件。应用文件版本为 `0.6.7.10`，265 个文件逐一核对 SHA256 全部相符。本机应用再次运行同一套隔离生命周期检查，43 项通过，退出码 0。此时系统卸载登记仍为构建 9，机器级登记以管理员运行正式安装器为准。

## 边界

Windows 保留原生菜单、窗口边框、访问键、字体回退和滚动条。截图逐项对照版心、颜色、层级、位置与交互状态，未做跨平台逐像素等同性验收。快照按路径隔离，明文保存在本机，最多 50 份。长文超出差异算法预算时使用全文视图。

NOT_RUN 项包括卸载向导手动勾选彻底清理、真实用户草稿恢复、连续等待五分钟验证自动计时触发和签名信任链。自动快照存储、去重、恢复不写盘和撤销使用合成数据验证。

## Windows 界面证据

前 11 张由 WPF 窗口使用合成样例渲染，最后一张由正式发布程序的桌面窗口采集。

### 经典深色排版

![经典深色排版](../screenshots/windows-build10/01-typography.png)

### 时序图

![时序图](../screenshots/windows-build10/02-sequence.png)

### 暖纸书页

![暖纸书页](../screenshots/windows-build10/03-coffee.png)

### 短文目录

![短文目录](../screenshots/windows-build10/04-short.png)

### TXT写作

![TXT写作](../screenshots/windows-build10/05-writing.png)

### 专注与打字机

![专注与打字机](../screenshots/windows-build10/06-focus.png)

### 写作统计

![写作统计](../screenshots/windows-build10/07-stats.png)

### 历史对比

![历史对比](../screenshots/windows-build10/08-history.png)

### 书房

![书房](../screenshots/windows-build10/09-home.png)

### 设置

![设置](../screenshots/windows-build10/10-preferences.png)

### 任务脚注与代码卡片

![任务脚注与代码卡片](../screenshots/windows-build10/11-tasks.png)

### 发布程序桌面窗口

![发布程序桌面窗口](../screenshots/windows-build10/12-desktop.png)
