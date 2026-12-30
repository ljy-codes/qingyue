# Windows 0.6.8 构建 11 验证记录

2026-12-30，Windows x64。对照 Mac 构建 40（e5158ce），正式安装器基于应用提交 101848a 构建。后续提交 acd301c 将安装器测试的文件关联移至独立注册表子树，并补齐测试清理，不改变正式安装逻辑。

## 验证结果

- 设置 QINGYUE_TEST_PDF=1，运行开发空间/Windows/scripts/test.ps1 的 Release 测试。19 个测试程序全部正常退出，构建无警告或错误。WPF 通过 549 项，其中新增 22 项。指针审计无失败。
- 使用 Edge 导出合成中文分页文档和彩色表格 PDF。提取的 49 个字符方向正常，正文“初夏”为蓝色粗体，表格内蓝字保持常规字重。
- 通过安装器契约 14 项、目录 10 项、主题 19 项、隔离安装升级 25 项、首屏检查和清理 10 项。
- 发布目录程序通过 43 项界面自动化检查，经过三次重启，四个合成原件的哈希未变。
- 正式安装器共 45,044,156 字节。覆盖升级退出码为 0，程序和系统卸载登记均为 0.6.8.11。安装目录 265 个文件的 SHA256 与发布目录逐一一致，安装后隔离复测 43 项通过。
- 未向第三方搜索网站实际提交内容，未实测物理打印。

## 桌面实测图

![阅读](../screenshots/windows-build11/reading.png)

![颜色菜单](../screenshots/windows-build11/palette.png)

![网页搜索](../screenshots/windows-build11/search.png)

![TXT 标题](../screenshots/windows-build11/headings.png)

![安装后续读](../screenshots/windows-build11/installed.png)

## Windows x64 更新内容

- Markdown 选区支持七种文字颜色和 Ctrl+Alt+B 加粗切换。多行操作保留缩进和空行，支持撤销。表格正文的样式可在预览、HTML 和 PDF 中显示。
- 阅读、编辑和分屏模式均支持选区搜索。可选择 Google、维基百科、百度、夸克或自定义网页。网址不含占位符时会复制完整选区并打开网页，由你决定是否粘贴提交。
- TXT 改进中文章节和短标题识别，可分别设置自动标题化与输入光标。关闭标题化后保留目录。Markdown 阅读选区按可见正文计数。

## 安装与校验

下载 qingyue-windows-0.6.8-build11-x64-setup.exe 和同名 .sha256 文件。安装器未做代码签名。运行前可用 PowerShell 的 Get-FileHash 核对 SHA256。

    E9412F1D2CAC4719D10622117F58D9B62028A635BF9FA2830595DDB8236FC69B

直接导出 PDF 需要本机 Microsoft Edge。使用网页搜索前，请确认所选内容可分享给对应网站。
