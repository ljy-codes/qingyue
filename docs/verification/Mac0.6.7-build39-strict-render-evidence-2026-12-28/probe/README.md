# 渲染验收小型探针归档

日期：2026-12-28。原运行目录为仓库内 `开发空间/build/strict-probes/render-audit/`，源码基线为 `7142a2759683a033408c0b28822d76196844ce6a`。本目录保留当时的 5 个 Swift 复现源文件、原样 `run.sh`、产品源文件哈希 `manifest.json` 和 4 份原始结果 JSON；未归档编译二进制、ModuleCache 或 PDF 渲染图片的重复副本。

对应结论与证据边界见[渲染专项报告](../../Mac0.6.7-build39-strict-render-audit-2026-12-28.md)，原始标准输出见[运行日志](../../Mac0.6.7-build39-strict-render-probe-2026-12-28.txt)。本探针不替代报告中的安装版原生界面与菜单导出证据。

重跑依赖：macOS、AppKit、已配置的 Xcode Command Line Tools（本次环境为 macOS 13.7.8 Intel、Swift 5.8.1/SDK 13.3），以及同一仓库的 `开发空间/Sources/` 产品文件。`manifest.json` 记录本次摘取所依据的产品源文件哈希；`run.sh` 还直接编译 MarkdownLinks、MermaidFlowchart、MermaidSequence 等产品核心文件，重跑前应确认提交和源码一致。

`run.sh` 按自身位置向上三级寻找 `开发空间`，因此请勿直接在本归档目录执行。可从仓库根目录将本目录复制到隔离的 `开发空间/build/strict-probes/render-audit-replay/`，再执行：

```zsh
zsh 开发空间/build/strict-probes/render-audit-replay/run.sh
```

脚本在该重跑目录生成 `RenderAuditProbe` 和 4 份结果 JSON，并使用 `开发空间/build/strict-probes/ModuleCache`；不要将重跑输出覆盖本归档。探针使用 `.prohibited` 激活策略，不创建 NSWindow。图表/打印目标方法及 ReadingTextView 从产品原样摘取到独立容器；打印容器只替换最小 ReaderTab 与纸色主题，真实排版、SVG、图像附件和打印分支保留。SupplementalProbe 的打印宽度和浮层结果写到标准输出，4 份 JSON 对应 normal、nested-literal、longer-close、unknown-language 图表输入。
