# 轻阅 Qingyue · Mac

本地文本阅读与编辑工具，当前 **0.6.6 / Mac 构建24**，macOS13+，universal（x86_64 + arm64）。

- [已发布的Mac Release（0.6.4）](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.4-macos)；0.6.6 为本地升级，尚未发布。
- 本机安装：`/Applications/轻阅.app`；交付目录：`交付产品/轻阅-macOS-0.6.6/`。
- [Mac使用说明](操作指导/使用说明.md) · [关闭安全修复与验收](docs/Mac0.6.4关闭安全修复与验收.md)
- [0.6.2 SVG修复记录](docs/Mac0.6.2内嵌SVG修复与验收.md)

## 关闭规则

未命名且有内容的文档，通过标签小×、⌘W、菜单、右键关闭当前/其他/全部标签时都要二次确认。确认后丢弃该文档及同UUID草稿；取消完整保留并停止后续批量关闭。红色窗口关闭和⌘Q仍同步保存草稿，不逐份要求选路径。正式文件关闭绝不删除原文件。

## 功能与开发

支持多标签、文本编码/换行、阅读编辑与Markdown分屏、图片/表格/受限SVG和Mermaid、搜索替换、工作区、批注、书签、阅读清单、图文复制和HTML导出。

默认启动进入“浮光书房”阅读首页：从本机阅读清单恢复整本进度与上次位置；打开文件后进入原有 ReaderWindow。首页的书库、摘录、阅读清单、设置和快速打开入口复用现有原生功能。

```bash
bash 开发空间/scripts/test.sh
bash 开发空间/scripts/build.sh
bash 开发空间/scripts/check-artifact.sh
```

新功能在macos实现并验收，main记录冻结设计；Windows分支已清空，后续按[main的重写规格](https://github.com/ljy-codes/qingyue/blob/main/docs/windows/README.md)执行。Mac和Windows测试结果分别记录，不能互相代替。

交付采用ad-hoc签名；Developer ID、公证和Apple Silicon实机不在本机自动回归的通过范围。
