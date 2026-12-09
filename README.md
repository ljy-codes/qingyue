# 轻阅 Qingyue · Mac 旗舰版

本地文本阅读与编辑工具，当前 **旗舰版 0.6.7 / Mac 构建 31**，macOS13+，universal（x86_64 + arm64）。

- [Mac 0.6.7 Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos) · [universal ZIP](https://github.com/ljy-codes/qingyue/releases/download/v0.6.7-macos/qingyue-macos-universal-0.6.7.zip)。
- [Mac 使用说明](操作指导/使用说明.md) · [当前文档导航](docs/README.md) · [构建 31 修复与验收](docs/Mac0.6.7构建31Tab两空格-2026-12-09.md)。
- Windows 当前发布基线：[0.6.6 / Windows 构建 1](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.6-windows)。

本次 Mac 0.6.7 正在准备发布；最终候选的 45 套全量回归待核验，发布状态以 Release 页和验收记录为准。本轮未执行 Windows 验证。

## 0.6.7 更新

主题仍为 7 套：经典深色正文改为 `#3C3C3C`，窗口 / 侧栏抬亮为 `#2B2D31` / `#34363B`。设置以浏览器页面式卡片实时预览阅读和编辑效果。首页按最后明确打开或切换的文件续读，固定只影响阅读清单排序。点击和滚动位置在返回首页、关窗及退出时同步；缺失文件静默跳过，同路径重建按文件身份使旧位置失效。

首页主卡随主题切换深浅外观。TXT 预览保留编辑区同字号的等宽字体、原有空行和缩进，预览保持只读。普通编辑按 Tab 输入两个空格，已有 Tab 按两列制表位显示；打开与预览保留原始 Tab 字符，Markdown 的列表和表格按其语法处理。

## 关闭规则

未命名且有内容的文档，通过标签小×、⌘W、菜单、右键关闭当前/其他/全部标签时都要二次确认。确认后丢弃该文档及同 UUID 草稿；取消完整保留并停止后续批量关闭。红色窗口关闭和⌘Q可按恢复策略保留未命名草稿；正式路径文件的未保存修改仍需按对应保存、保留草稿、放弃或取消流程处理。正式文件关闭绝不删除原文件。

## 功能与开发

支持多标签、文本编码/换行、阅读编辑与Markdown分屏、图片/表格/受限SVG和Mermaid、搜索替换、工作区、批注、书签、阅读清单、图文复制和HTML导出。

默认启动进入“浮光书房”阅读首页：从本机阅读清单恢复整本进度与上次位置；打开文件后进入原有 ReaderWindow。首页的书库、摘录、阅读清单、设置和快速打开入口复用现有原生功能。

```bash
bash 开发空间/scripts/test.sh
bash 开发空间/scripts/build.sh
bash 开发空间/scripts/check-artifact.sh
```

长期分支为 `main`、`mac`、`windows`。`mac` 维护 Mac 源码与验收，`main` 维护[公共功能契约](https://github.com/ljy-codes/qingyue/blob/main/docs/windows/README.md)，`windows` 维护 Windows 实现与发布。Windows 分支已有 0.6.6，需按[功能对照表](docs/功能对照表.md)独立核对后续 Mac 变更；Mac 测试结果不能替代 Windows 测试。

本机安装为 `/Applications/轻阅.app`。本地当前交付、用户文件和备份的保留范围见[本地文件说明](docs/本地文件说明.md)；下载以官方 Release 附件为准。

交付采用ad-hoc签名；Developer ID、公证和Apple Silicon实机不在本机自动回归的通过范围。
