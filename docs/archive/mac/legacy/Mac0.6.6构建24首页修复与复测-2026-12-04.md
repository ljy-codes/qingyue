# Mac 0.6.6 构建 24 首页修复与复测

- 日期：2026-12-04
- 版本保持 0.6.6，构建号由 22 递增为 24。
- 基线：[构建 22 严格测试报告](Mac0.6.6本机严格测试报告-2026-12-04.md)。旧报告保留失败事实，本记录独立说明修复。
- 执行环境：Intel Mac / macOS 13.7.8，Apple Swift 5.8.1，SDK 13.3。

## 报告逐项处理

| 原问题 | 实现与回归 |
| --- | --- |
| P1-1：导航覆盖品牌、按钮溢出 | Auto Layout 固定图标轨置于标题栏下方，内容使用滚动容器；实际 860×620 与 1180×760 校验，不靠自动撑宽满足断言。 |
| P1-2：首页辅助动作创建空白标签 | 新增与 AppDelegate 共用的 ReadingHomeCoordinator；ReaderWindow 的首页启动模式不创建初始文档。取消打开留在首页，辅助面板独立显示，只有成功打开/明确新建才切文档窗口。 |
| P1-3：主题不一致 | 首页和 ReaderWindow 共用 ReaderTheme、dark、followSystemAppearance 及同一 UserDefaults；深色主阅读卡与明暗副卡使用配套前景色。 |
| P1-4：缺失文件无说明 | 显示不存在/已移动/无权限原因，提供重新定位与移除阅读记录；重新定位保留 ID、固定、完成状态、进度、锚点与批注，拒绝覆盖已有目标记录。 |
| P1-5：测试隔离不完整 | ReaderDefaults 按数据根建立独立 suite，最近文件、位置、主题、字号、工作区收藏及窗口 frame 均隔离；测试清理自身 suite，验证真实 standard 偏好前后相同。 |
| P1-6：首页无测试、源码不可追溯 | 新增三套测试并接入 test.sh；源码与新增测试已纳入本地提交 018fa64，并保留源码快照与逐文件校验清单；GitHub 不推送。 |
| P2：与原型相差过大 | 加入真实整本环形进度、青玉主按钮、跨文档摘录、真实 Markdown 章节序列及静读/编织/纸感；没有章节时显示说明，不生成虚构章节。 |
| P2：原始绝对路径、空白面板 | 显示友好文件夹名，临时目录显示“本机文档”；空阅读列表和空摘录都有下一步入口。 |
| P2：进度无可访问说明、选中不可见 | 进度有“整本进度”描述，导航和节奏有可见选中状态；关键控件均有稳定标识。 |

## 额外修复

- 继续阅读显式传递 ReadingListItem.sourceAnchor；恢复会话的延迟排版不会覆盖新请求的锚点。
- 已打开的编辑标签进入继续阅读时，先保存编辑视图状态再切换阅读模式；别名路径指向同一标签时仍能消费请求锚点。
- 文件加载取消或失败会清理待处理的阅读标记与位置；启动路径失败会显示首页和错误信息。
- 首页保存失败保留共享存储中的改动并可重试，退出时检测尚未保存的清单/批注，失败则留在应用。
- 无文档首页下，新建、打开、设置、清单、工作区与搜索等菜单仍可用。
- “返回首页”使用工具栏入口和 ⌘⇧0；⌘K 打开文档/命令面板，不占用原有替换快捷键。

## 首页专项

- ReaderDefaultsTests：18 项，数据根隔离及 standard 偏好保护。
- ReadingHomeWindowTests：53 项，两尺寸、主题对比度、三种节奏、真实章节/摘录、空态、缺失文件、损坏清单和保存重试。
- ReadingHomeWorkflowTests：44 项，与 AppDelegate 相同的 Coordinator 路由、取消打开、辅助操作无空白标签、锚点恢复、保存失败阻止退出、重定位及目标冲突保护。

## 视觉验收

截图由隔离测试数据驱动的实际 AppKit 窗口导出，非 HTML 截图；对应像素尺寸为窗口内容的 2×。

- [深色 1180×760](../../screenshots/legacy/qingyue-home-fixed-dark-1180x760.png)
- [深色 860×620](../../screenshots/legacy/qingyue-home-fixed-dark-860x620.png)
- [浅色 1180×760](../../screenshots/legacy/qingyue-home-fixed-light-1180x760.png)
- [浅色 860×620](../../screenshots/legacy/qingyue-home-fixed-light-860x620.png)

1180 宽度下可同时显示主阅读卡、摘录与章节；最小宽度下通过纵向/章节横向滚动保留全部内容。品牌、导航及操作不互相覆盖。

## 最终交付验证

- 代码版本：`018fa64cac964410708003c2d4ddbc97fb3b8eec`（本地提交，未推送）。
- `test.sh` 全部套件分段完成并通过；最后一轮在 LayoutParityTests 通过后被会话中断，随后从 CurrentSyncWorkflowTests 继续，剩余六套全部通过。合并日志见 [完整回归记录](../../../verification/Mac0.6.6-build24-regression.txt)。
- 最终 LayoutParityTests：120 项通过；首页专项 53 项，导航流程 44 项，偏好隔离 18 项；另外 ModalSafetyTests 23 项通过，记录见 [窗口补充验证](../../../verification/Mac0.6.6-build24-ui-final.txt)。
- `build.sh` / `check-artifact.sh` 通过；交付与安装 App 均为 `0.6.6 / 24`，`x86_64 + arm64`，ad-hoc 签名与 Info.plist 校验通过。
- App 可执行文件 SHA256：`1ed26a2d53e0189437ff9655683473ce44fc5a7c243cc94e42bd05a979c9560c`；交付目录、ZIP 解包文件与 `/Applications/轻阅.app` 一致。
- 本机已正常退出旧进程并启动安装后的构建 24，进程路径是 `/Applications/轻阅.app/Contents/MacOS/LightReader`，确认显示浮光书房。
- 在实际安装 App 中操作“打开…”后取消：只留下首页；打开设置：只显示设置与首页，未创建空白文档。设置关闭后回到首页。
- 交付目录附 `BuildManifest.json`、`SourceSnapshot-0.6.6-build24.tar.gz`、测试记录与 SHA256SUMS，旧构建 22 的安装与交付包保留在历史备份。

## 验收范围

构建 22 报告列出的 P1 与 P2 已有对应修复和专项覆盖，本机切换完成。本轮是 Intel macOS 13.7.8 上的功能、布局和打包验收；Apple Silicon 已构建但未实机运行，Developer ID 与公证未执行。首页摘要/章节解析受现有内容预算限制，超预算文件仍可从阅读清单打开原文。
