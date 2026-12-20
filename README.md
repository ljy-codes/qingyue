# 轻阅 Qingyue · Mac 旗舰版

本地文本阅读与编辑工具，当前发布为 **旗舰版 0.6.7 / Mac 构建 35**，macOS 13+，universal（x86_64 + arm64）。

- [Mac 使用说明](操作指导/使用说明.md) · [当前文档导航](docs/README.md) · [构建 35 格式化、表格与主题对齐](docs/Mac0.6.7构建35格式化表格主题对齐-2026-12-20.md)。
- [下载 Mac 构建 35](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos-build35) · [发布与清理记录](docs/发布与清理-2026-12-13.md)。每个平台仅保留一个当前安装交付附件。
- [下载 Windows 0.6.7 / 构建 4](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-windows) · [Windows 独立验收](https://github.com/ljy-codes/qingyue/blob/windows/docs/verification/Windows0.6.7构建4页面重构-2026-12-13.md)。

本轮更新 Mac 页面与操作层级，构建、测试和产物结果以[构建 35 记录](docs/Mac0.6.7构建35格式化表格主题对齐-2026-12-20.md)为准。历史构建的通过结果不作为本构建的验证证据；Mac 与 Windows 分别交付、分别验收。

## 构建 35 更新

书房、文件库与文档窗口共用导航，提供“书房、文件、摘录与批注、当前文档、设置、快速打开”。书房用紧凑续读卡和细线进度条呈现上次位置，下方显示最近 5 份文档；完整文件库统一浏览最近打开、已固定和工作区，支持名称或路径搜索、类型筛选，并保留筛选、选择和滚动位置。

阅读工具栏突出“目录、查找、Aa、更多”，编辑原文与保存随模式切换。复制、HTML 导出、书签与专注等进入“更多”；Markdown 分屏、写作和 JSON 结构继续按文档类型提供。应用命令使用 macOS 原生全局菜单。

设置分为“阅读排版、主题外观、应用图标”，一个只读预览通过“阅读 / JSON”切换。修改先预览，点击“应用”才保存，“取消”或关闭设置丢弃本次修改。阅读节奏移入排版设置；7 套明暗主题与 4 款图标继续使用原资源。窄窗可切换参数与预览，底部应用和取消保持可见。

续读仍依据最后明确打开或切换的文件，固定只影响清单排序。返回书房、切换页面或修改设置不改写续读目标。TXT 预览保留等宽字体、原有空行和缩进，预览保持只读。普通编辑按 Tab 输入两个空格，已有 Tab 按两列制表位显示；打开与预览保留原始 Tab 字符，Markdown 的列表和表格按其语法处理。

## 关闭规则

未命名且有内容的文档，通过标签小×、⌘W、菜单、右键关闭当前/其他/全部标签时都要二次确认。确认后丢弃该文档及同 UUID 草稿；取消完整保留并停止后续批量关闭。红色窗口关闭和⌘Q可按恢复策略保留未命名草稿；正式路径文件的未保存修改仍需按对应保存、保留草稿、放弃或取消流程处理。正式文件关闭绝不删除原文件。

## 功能与开发

支持多标签、文本编码/换行、阅读编辑与 Markdown 分屏、图片/表格/受限 SVG 和 Mermaid、搜索替换、工作区、批注、书签、阅读清单、图文复制和 HTML 导出。底层文件、会话、草稿与阅读记录服务继续由原生 AppKit 与系统文本引擎实现。

```bash
bash 开发空间/scripts/test.sh
bash 开发空间/scripts/build.sh
bash 开发空间/scripts/check-artifact.sh
```

长期分支为 `main`、`mac`、`windows`。`mac` 维护 Mac 源码与验收，`main` 维护[公共功能契约](https://github.com/ljy-codes/qingyue/blob/main/docs/windows/README.md)，`windows` 维护 Windows 实现与发布。跨平台差异见[功能对照表](docs/功能对照表.md)，Mac 测试结果不能替代 Windows 测试。

本机应用位置为 `/Applications/轻阅.app`，构建 35 交付位于 `交付产品/轻阅-macOS-0.6.7/轻阅.app` 与相邻交付 ZIP。用户文件和备份的保留范围见[本地文件说明](docs/本地文件说明.md)。

交付采用 ad-hoc 签名；Developer ID、公证和 Apple Silicon 实机不在本机自动回归的通过范围。
