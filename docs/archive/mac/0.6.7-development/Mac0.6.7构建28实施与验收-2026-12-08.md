# 轻阅 Mac 0.6.7 / 构建 28：实施与验收

> 后续修复：同版本交付目录现已更新至构建 29，当前结果见 [浅色首页修复](Mac0.6.7构建29浅色首页修复-2026-12-08.md)。下文为构建 28 历史结果，其交付已备份至项目内 build 目录。

日期：2026-12-08；分支：`mac`。已完成本地实现、回归、universal 交付及 `/Applications/轻阅.app` 升级。

## 最终行为

- 主题保持 7 套；经典深色正文 `#3C3C3C`，窗口 `#2B2D31`、侧栏 `#34363B`，次级表面按定稿抬亮；经典浅色沿原令牌。
- 按用户最新反馈，经典卡片说明只显示“中性深灰”，不展示正文 / 侧栏十六进制色值；实际颜色保持既定方案。
- 设置使用原生浏览器页面式预览：浏览器栏、地址栏、阅读标题 / 正文 / 引用 / 离线圆角图片，以及真实 JSON 高亮；7 套主题、深浅外观同步刷新，文本区可滚动。
- 首页及最近阅读按最后明确打开 / 切换排序；固定仅影响管理清单。自动恢复 / 退出 / 位置同步保留选择时间；新增时间字段保留亚秒精度，兼容旧 ISO 日期。
- 点击、拖选及滚动更新源文锚点和行号。TXT / 编辑模式精确到源文行，Markdown 阅读沿现有源码块起点映射。返回首页、关窗和退出同步落盘。
- 区分首页自动 / 用户选择，保护异步恢复期间的新选择和位置。程序重建预览时屏蔽同步选区归零通知；没有位置变化时不反复标脏。
- 缺失文件静默跳过并清零；本地持久卷 UUID、inode 与可用创建时间识别关闭期间同路径重建。已有清单记录以清单锚点恢复，避免“清零清单已落盘、旧会话未写完”后旧位置复活。
- 自身原子保存刷新文件身份并保留位置；重新定位从第 1 行开始，保留管理状态、批注、书签、草稿与撤销历史。保存失败仍保留内存状态并阻止静默退出；重试在最后一次位置抓取后提交清单。
- 编译、测试夹具、截图与 ZIP 解包使用项目内目录；原有写死系统临时目录的测试输出已调整。运行数据仍使用原 Application Support 目录。

## 自动回归

`bash 开发空间/scripts/test.sh`：**45 套全部通过，退出码 0**。日志明确报告 11,766 项 checks，另有 FileCoreTests 的 38 组检查；不将组数混算为断言数。

| 重点 | 结果 |
|---|---|
| ThemeTests | 137 checks |
| AppearanceParityTests | 292 checks：14 种主题 / 外观、真实布局、高亮和滚动 |
| ReadingListStoreTests | 37 checks：旧字段、身份、缺失 / 替换、同秒选择时间精度 |
| WorkspaceStoreTests | 121 checks：缺失静默、失效活动标签、旧位置归零及既有草稿安全 |
| ReadingHomeWindowTests | 110 checks：自动 / 用户选择、固定排序、失效空态 |
| ReadingHomeWorkflowTests | 44 checks：真实协调器与元数据失败重试 |
| ReadingHomeStateTests | 246 checks：完成状态、重定位、各文件写入失败、别名与节奏 |
| ReaderPresentationWorkflowTests | 252 checks：MD / TXT / JSON、短文 / 长文、模式与布局 |
| ResumePositionWorkflowTests | 86 checks：点击不滚动直接退出、快速切标签、重启、Markdown 块、关标签、删除重建及跨文件提交中断窗口 |
| CloseSafetyWorkflowTests | 160 checks |

证据：[全量日志](../../../verification/Mac0.6.7-build28-full-2026-12-08.txt)、[构建日志](../../../verification/Mac0.6.7-build28-build-2026-12-08.txt)、[产物核验](../../../verification/Mac0.6.7-build28-artifact-2026-12-08.txt)、[源码 SHA256](../../../verification/Mac0.6.7-build28-source-sha256.json)。

## 原生应用检查

使用本机 `macos_automator` / System Events 操作打包应用，以项目内 `开发空间/build/native-smoke/Support` 隔离运行数据：

1. 实际打开 Markdown、JSON、TXT，确认对应原生文档窗口；最后打开 TXT 后，首页显示 TXT。
2. 点击切换 7 套主题，读取编辑预览内容确认同步；切换经典深浅外观，阅读示例、JSON 示例均有内容。安装后再次读取经典卡片帮助文本，确认为“中性深灰”。
3. 打包应用连续重启 3 次：首页均为最后 TXT，无恢复失败红字；三个文件的 `lastOpenedAt` 在重启 / 退出前后完全一致。
4. 令最后 TXT 路径失效后启动：首页静默回退 JSON，无红字。令全部三个路径失效后启动：首页显示“从一份好文字开始 / 还没有可继续阅读的记录”，仅显示首页窗口，无弹窗。
5. 检查清单中失效记录全部 `sourceAnchor == 0`、`lastLine == 1`；测试结束已恢复隔离夹具路径。精确点击 / 选区 / 滚动及重启位置由上表原生文本视图集成测试验证。

截图：[经典深色设置窗口](../../../screenshots/0.6.7-native/settings-window.png)、[经典浅色设置窗口](../../../screenshots/0.6.7-native/settings-window-light.png)、[续读首页](../../screenshots/0.6.7-build28/home-window.png)。截图按指定应用窗口采集；预览面板另有深浅单独截图。

## 交付与本机升级

- 版本：0.6.7 / 28；最低 macOS 13.0；架构 x86_64 + arm64；ad-hoc 签名校验通过。
- 交付目录：`交付产品/轻阅-macOS-0.6.7/`。
- ZIP：`交付产品/轻阅-macOS-0.6.7-交付.zip`。
- ZIP SHA256：`c6a455e0a7115b6a1b4cf77c7b8d5101daf8320203c351822c29a20fe3d6d531`。
- 可执行文件 SHA256：`054aa8ccd3f05eefdd1c7e787efd7c621223c4a02f39d1476a4e318d08b3f768`。
- `check-artifact.sh` 通过版本、构建号、双架构、图标、签名、SHA256 和 ZIP 内容检查。
- 旧应用通过正常退出完成状态写入；备份位于 `开发空间/build/upgrade-backup-2026-12-08/`，包含旧 app 与退出前 / 后运行数据。
- `/Applications/轻阅.app` 已更新，已核对其版本 / 构建号、签名和二进制哈希与交付物一致，并实际启动检查设置窗口。

## 已知边界

旧清单首次补文件身份保留原位置，无法追溯建立身份基线以前的替换；不支持持久身份元数据的文件系统使用兼容行为。外部原子替换产生不同身份时从第 1 行开始；轻阅自身保存保留位置。Markdown 阅读按块定位，不承诺块内精确字符恢复。

本机环境为 Intel Mac / macOS 13.7.8。arm64 已完成交叉编译与产物架构检查，未执行 Apple Silicon 实机运行；Developer ID 与公证未包含在本轮本地交付中。
