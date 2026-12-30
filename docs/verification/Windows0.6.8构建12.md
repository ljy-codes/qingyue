# Windows 0.6.8 构建 12 验证记录

2026-12-30，Windows x64。安装包基于应用提交 e0b88b017942e59d5af2c4f6897549cdce6a6ffe 构建。测试使用隔离配置与合成文档。

## [问题 #2](https://github.com/ljy-codes/qingyue/issues/2)

开启 TXT 自动标题化，在写作模式的中英文、数字混排标题上按 End。原生编辑框的插入位置已到行尾，但粗体绘制使末字越过光标。改用原字重叠绘强调后，在复现样例中，当前行字形末端与光标的水平偏差从 17.74 DIP 降至 0.00 DIP。回归测试同时检查鼠标定位和行尾输入。

## 验证结果

- 启用 QINGYUE_TEST_PDF=1，运行开发空间/Windows/scripts/test.ps1 的 Release 测试。19 个测试程序退出码均为 0，编译无警告或错误。WPF 通过 553 项，编辑通过 145 项，指针审计无失败。
- 安装器契约 14 项、目录检查、主题 19 项、隔离升级 25 项、首屏和清理 10 项均通过。
- 发布目录和安装目录分别运行 test-resume-lifecycle.ps1，各通过 43 项，退出码均为 0。三次重启后续读状态正确，四份原件字节未变。
- 正式覆盖安装退出码为 0。程序版本 0.6.8.12，系统卸载登记为构建 12。安装目录 265 个文件与发布目录逐一核对 SHA256，全部一致。
- 未使用个人文档和日常配置复测。不同机器的字体回退及显示缩放组合未逐一覆盖。

## 安装器

qingyue-windows-0.6.8-build12-x64-setup.exe，45,046,744 字节，未签名。

SHA256 为 95C12CE07B5BEE969391F2441EAFD349B76896CB2B3E495651D90FAAA19D7E71。

## 桌面实测图

以下截图展示标题和安装后重启界面。行尾偏差由 WPF 测试读取 GlyphRun 与编辑框坐标计算。

![TXT 自动标题](../screenshots/windows-build12/headings.png)

![安装后重启](../screenshots/windows-build12/installed.png)
