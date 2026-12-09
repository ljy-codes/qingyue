# Mac 0.6.6 构建 24 独立严格复测

**结论：自动化与产物核验通过，首页严格验收仍未完全通过。确认 2 项 P2 功能问题，另有 1 项 P3 偏好恢复问题。**

本报告是对[构建 24 修复记录](Mac0.6.6构建24首页修复与复测-2026-12-04.md)的独立复测，保留原记录，不用既有通过结论代替本次执行。

## 测试基线

- 日期：2026-12-04，Asia/Shanghai；完整回归 20:25:31–20:37:47，保存面板补充验证 20:38:14 完成。
- 环境：Intel Mac，macOS 13.7.8，Apple Swift 5.8.1 / SDK 13.3。
- 工作区 HEAD：`93698d5`；产品实现及测试基线：`018fa64cac964410708003c2d4ddbc97fb3b8eec`。
- 实际安装：`/Applications/轻阅.app`，0.6.6 / 24；另用独立 `QINGYUE_SUPPORT_DIRECTORY` 启动同一安装二进制操作原生界面。
- 可执行 SHA256：`1ed26a2d53e0189437ff9655683473ce44fc5a7c243cc94e42bd05a979c9560c`。
- 本次未改产品源码，未重新构建、安装或发布；新增报告、复现程序、日志和截图。

## 已通过项目

| 验证项 | 本次结果 |
| --- | --- |
| 原始 `bash 开发空间/scripts/test.sh` | 一次连续运行完成，40/40 套，10,815 项检查，另含 FileCore 32 组，退出码 0 |
| 脚本外 `ModalSafetyTests` | 重新编译、运行真实 NSSavePanel/XPC，23 项，退出码 0 |
| 合计 | 41 套、10,838 项检查，另含 FileCore 32 组；无编译警告 |
| 首页及导航专项 | ReadingHomeWindow 53、ReadingHomeWorkflow 44、ReaderDefaults 18 项通过 |
| 既有高风险回归 | CloseSafety 160、UIWorkflow 97、LayoutParity 120、InlineSVG 81 项通过 |
| 安装与交付一致性 | 安装、交付目录、ZIP 内 App 全部 14 个文件逐字节一致；整个 ZIP 交付内容 21 文件一致 |
| 架构及签名 | 三份 App 均 0.6.6/24、x86_64 + arm64，`codesign --verify --deep --strict` 通过 |
| 源码可追溯 | Manifest 的 112 文件与工作区一致，源码快照与 Manifest 一致，102 个构建输入/测试与实现提交一致 |
| 签名前后构建核验 | 在临时副本对 build 二进制执行相同签名命令，精确复现交付二进制 SHA256 |

产物日志保留了签名前后二进制直接比较时的初始失败及排查过程；最终已通过精确复现签名产物排除不一致。

实际安装版另确认：取消打开文件后只留下首页；设置、阅读清单及全局摘录独立显示；快速打开取消后回到首页；成功继续阅读进入原有文档窗口；缺失文件有明确说明及重新定位入口。深浅外观、1180×760 内容区及实际最小 **860×620 外框**均留存截图，未发现原报告所述品牌/导航覆盖。

## P2-1：返回首页覆盖已读文件的 100% 进度

**安装版与独立源码复现均确认。**

复现：

1. 打开一个文档，在中间位置阅读。
2. 通过“视图 → 标记当前文档已读”标记完成。
3. 不滚动、不编辑，点击工具栏“首页”。

安装版持久化结果：

```text
标记后：completed=true, progress=1, sourceAnchor=1697
返回首页后：completed=true, progress=0.3524402907580478, sourceAnchor=1697
```

首页圆环变为 **35%**，同时显示“整本已读完 · 可重新打开”。单纯切换首页即覆盖了用户明确设置的完成进度。

根因：`开发空间/Sources/ReaderWindow.swift:2524` 的 `homeRecordCurrentReading()` 不检查完成状态，2528–2529 行始终按当前位置计算并写入进度。建议保留 completed 条目的 100% 进度，同时保存其阅读锚点，并补充“标记已读 → 返回首页 → 重启”的状态回归。

证据：[实际安装版截图](../../screenshots/legacy/qingyue-build24-retest-completed-progress-contradiction.png)、[独立边界输出](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-boundary-results.txt)。

## P2-2：重新定位未同步隐藏标签，旧失效记录会复活

**安装版与独立源码复现均确认。**

复现：

1. 打开 A.md，返回首页，保留隐藏的文档标签。
2. 在文件系统把 A.md 移到 B.md。
3. 首页点击“今日”刷新，确认文件缺失，再通过“重新定位”选择 B.md。
4. 再执行“视图 → 浮光书房首页”。

安装版持久化结果：

```text
重新定位后：ReadingList 仅有 B.md；批注也已迁到 B.md
再次进入首页后：ReadingList 同时存在 B.md 和已不存在的 A.md
```

源码复现进一步确认：Reader 的 representedURL 仍是 A.md；继续打开 B.md 后标签数变成 2。旧路径会再次进入阅读清单，并形成同一文档的旧、新缓冲区。

根因：`开发空间/Sources/ReaderWindow.swift:2538` 的 `homeRelocateReading()` 只迁移清单/批注，未同步已打开标签的文件路径；随后 `homeRecordCurrentReading()` 又按旧标签路径 upsert。建议同步迁移活动及隐藏标签的文档身份、相关路径状态，并定义目标标签已打开时的合并/冲突行为。

证据：[安装版旧记录复活截图](../../screenshots/legacy/qingyue-build24-retest-relocation-old-record-returned.png)、[可重复边界程序](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-boundary-repro.swift)。

本轮未观察到原文被改写；测试文档迁移前后 SHA256 完全相同。

## P3：阅读节奏偏好写入但不恢复

独立复现：选择纸感后，当前 `rhythm=ink`、偏好 `homeRhythm=ink`；使用相同 defaults 构造新首页，仍得到 `rhythm=still`。`ReadingHomeWindow.swift:93` 固定初始化静读，`ReaderWindow.swift:2601` 写入该偏好，但源码没有对应读取。建议恢复最后节奏，或明确该选择仅在本次会话生效。

## 自动化覆盖的实际边界

现有首页控件测试验证了回调，Coordinator 测试覆盖了未打开旧文档的重新定位；未覆盖“隐藏标签仍打开时迁移”及“已读文件返回首页”这两个组合。因此本轮 41 套全部通过与上述失败事实同时成立，不能据自动化通过直接判定首页完整验收通过。

## 数据隔离与收尾

- 实际界面验证使用独立支持目录和 scoped defaults，生产应用进程保留运行。
- 生产 recent、positions、主题、字体、工作区、恢复设置等应用偏好前后相同。
- 真实系统打开面板仍由 AppKit 向应用标准偏好域写入 `NSNavLastRootDirectory` 和 `NSWindow Frame GoToSheet`。本轮检测到后仅恢复这两项；最终整个生产偏好域与测试前基线相同。不能把 scoped defaults 描述成系统面板也完全不写标准域。
- 测试实例正常退出；验证文件、日志与截图保存在仓库，产品源码没有修改。
- Foundation 对 `/tmp` 与 `/private/tmp` 的 canonical path 都使用 `/tmp`；预配置隔离域应沿用 ReaderDefaults 的算法，不能以 Python realpath 替代。

隔离证据：[比较结果](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-installed-isolation.json)、[原生操作记录](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-installed-ui.json)。

## 本轮证据

- [完整连续回归日志](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-full.txt)
- [保存面板补充验证](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-modal.txt)
- [产物与源码完整性核验](../../../verification/Mac0.6.6-build24-strict-retest-2026-12-04-artifact.txt)
- [深色 1180×760 内容区](../../screenshots/legacy/qingyue-build24-retest-home-dark-1180.png)
- [深色 860×620 实际最小外框](../../screenshots/legacy/qingyue-build24-retest-home-dark-minimum.png)
- [浅色 1180×760 内容区](../../screenshots/legacy/qingyue-build24-retest-home-light-1180.png)
- [浅色 860×620 实际最小外框](../../screenshots/legacy/qingyue-build24-retest-home-light-minimum.png)

结论仅覆盖本机 Intel / macOS 13.7.8。Apple Silicon 已核验架构但未实机运行，Windows、Developer ID 与公证不属于本轮验收。修复以上两项 P2 并增加相应状态组合回归后，再重新判定首页验收结果。
