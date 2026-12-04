# Mac 0.6.6 本机严格测试报告

> 本报告记录构建 22 的测试事实。后续构建 24 的修复与复测见 [首页修复与复测记录](Mac0.6.6构建24首页修复与复测-2026-12-04.md)，原有失败结论保留以便追溯。

- 测试日期：2026-12-04
- 测试对象：`/Applications/轻阅.app`
- 安装版本：0.6.6 / Mac 构建 22
- 安装二进制 SHA256：`92e3b5dfd18d4369084314014382b82a6b261961a764e5969a72a6e529356758`
- 交付目录：`交付产品/轻阅-macOS-0.6.6/`
- 交付 ZIP：`交付产品/轻阅-macOS-0.6.6-交付.zip`

## 总体结论

**核心 0.6.2/0.6.4 回归通过；0.6.6 新「浮光书房」首页不通过严格验收。**

安装包完整性和既有功能测试通过，但首页存在布局重叠、动作产生空白文档、主题不一致、缺失文件状态缺失、测试隔离不完整和新首页无自动化测试等 P1 问题。

当前 0.6.6 更适合作为本机预览版，不应直接作为可追溯交付或完整产品验收基线。

## 产物与安装检查

| 项目 | 结果 |
|---|---|
| Info.plist 版本 | 0.6.6 / 22 |
| 安装二进制 SHA256 | 与 `交付产品/轻阅-macOS-0.6.6` 一致 |
| `codesign --verify --deep --strict` | 通过 |
| `lipo -archs` | `x86_64 arm64` |
| `check-artifact.sh` | 通过 |
| ZIP 内版本/构建/架构/图标/SHA256 | 通过 |

`check-artifact.sh` 输出摘要：

```text
产物检查通过：轻阅 0.6.6（Mac 构建 22）
架构：x86_64 arm64
期望架构：universal
```

## 自动化回归

`bash 开发空间/scripts/test.sh` 全量退出码 0。

关键结果：

- `FileCoreTests`：32 组
- `TextFeatureTests`：101
- `TextSearchTests`：1050
- `InlineSVGTests`：81
- `WorkspaceStoreTests`：23 组 / 113
- `CloseSafetyWorkflowTests`：160
- `UIWorkflowTests`：97
- `WindowMenuBarTests`：27
- `ReaderMenusTests`：42
- `MacParityWorkflowTests`：33
- `AppearanceParityTests`：77
- `LayoutParityTests`：119
- `WorkspaceWindowTests`：8
- `ReadingListWindowTests`：23
- `AnnotationPanelWindowTests`：13

结论：既有核心、关闭安全、SVG、搜索、布局、复制及辅助窗口回归全部通过。

## 首页实测范围

使用 `QINGYUE_SUPPORT_DIRECTORY` 隔离数据目录，测试了：

- 首页有最近阅读记录；
- 首页空阅读清单；
- ReadingList 指向不存在的文件；
- 点击「继续阅读」打开测试 Markdown；
- 点击「打开文件」后取消；
- 点击「设置」；
- 深色系统外观下的首页布局；
- AX 可访问树与按钮位置；
- 安装/交付二进制校验。

> 注意：ReaderWindow 仍共用全局 `UserDefaults`，测试期间会把测试文件写入 `recent` 和 `positions`。本次已清理 `/tmp/qy-strict-doc.md` 相关条目；该隔离问题本身仍待修复。

## P1 问题

### P1-1 首页导航栏覆盖品牌标题

AX 实测：

- `今日` 按钮位置：`x=156, y=93`
- 品牌副标题 `READING CONSTELLATION`：`y=105`

`今日` 按钮直接压在品牌和副标题上，截图只能看到被遮挡的灰色「今日」。

根因：

- `ReadingHomeWindow.swift:121-124` 的 rail 顶部与品牌/日期区域重叠；
- rail 宽度 69，而「阅读清单」按钮实际宽度 79，按钮超出 rail。

### P1-2 首页动作会产生空白新文档

`main.swift:49-55` 的首页动作都先调用 `showReader()`，再执行实际动作：

```swift
self.showReader()
self.reader.openDocument(nil)
...
self.reader.showPreferences(nil)
```

`ReaderWindow.showWindow` 在 `tabs.isEmpty` 时会创建新文档（`ReaderWindow.swift:1118-1120`）。

实测：

- 从首页点击「设置」后，背景出现未保存的 `新文件 1.txt`；
- 从首页点击「打开文件」后取消，会停留在 ReaderWindow 和空白文档，而不是回到首页。

影响：首页导航动作会污染标签、自动保存和草稿状态。

### P1-3 首页主题与 ReaderWindow 设置不一致

设置窗口显示「墨蓝深色」，首页仍固定为青绿深墨。

根因：

- `ReadingHomeWindow.swift:180` 的 `HomeSurfaceView` 固定深色背景；
- 首页未读取 `readerThemeID`、`dark`、`followSystemAppearance`；
- 浅色模式下 `sideTitle` 使用 `labelColor`，会变成深色字配深色底；
- `sideStatus` 使用 `secondaryLabelColor`，同样存在对比度风险。

### P1-4 缺失文件的首页状态不明确

ReadingList 指向不存在文件时，首页显示：

- 文件名；
- 进度 50%；
- 「上次位置已保存」；
- 「继续阅读」禁用；
- 最近阅读仍显示 50%；
- 点击最近阅读条目无提示。

没有「文件不存在」「文件已移动」或移除入口。

根因：

- `ReadingHomeWindow.swift:146` 只禁用按钮，没有更新错误说明；
- `main.swift:24-28` 遇到缺失文件直接 `return`，用户无反馈。

### P1-5 测试隔离不完整

`QINGYUE_SUPPORT_DIRECTORY` 只隔离 WorkspaceStore/ReadingListStore。

ReaderWindow 的「最近打开」仍显示用户真实文件列表，并会把测试文件写入全局 `recent` 和 `positions`。

影响：

- 严格测试会污染用户数据；
- 不同数据根的实例仍共享 recent、positions、主题和阅读宽度；
- 自动化测试无法完全隔离。

### P1-6 新首页没有自动化测试，源码未提交

- `rg ReadingHomeWindow 开发空间/Tests` 无结果；
- 没有 `ReadingHomeWindowTests` 或首页 smoke UI test；
- `开发空间/Sources/ReadingHomeWindow.swift` 仍是未跟踪文件；
- `main.swift`、Info.plist、README、CHANGELOG 等仍为未提交修改。

当前 0.6.6 由本机未提交源码构建，不能作为可追溯交付基线。

## P2 问题

1. 原生首页与「浮光书房」原型差距较大：没有环形进度、青玉主按钮、摘录面板、章节星图、阅读节奏；当前是文本 rail + 原生灰色按钮 + 细进度条。
2. `heroMeta` 直接显示父目录绝对路径 `/tmp`，应显示友好文件夹名或「本机文档」。
3. 空态右侧「最近阅读」面板大面积空白，缺少空态 CTA。
4. 最小窗口 `860×620` 未做视觉验收；按当前 layout 代码，rail 与品牌重叠会更严重。
5. 「书库 / 摘录 / 阅读清单 / 设置」都先打开 ReaderWindow，设置窗口后面会留下空白文档，属于不必要的上下文切换。
6. `NSProgressIndicator` 没有可访问描述；rail 的选中状态在视觉上不可见。
7. `ReadingHomeWindow` 使用大量手写 frame，后续主题、字号和多语言变化容易再次重叠。

## 必须修复的顺序

1. 重排首页 rail：让「今日」位于品牌下方，改成窄图标轨，避免文字 pill 超出 rail。
2. 增加不创建空白文档的 Reader presentation：
   - 打开文件面板先成功，再切 ReaderWindow；
   - 取消打开回首页；
   - 设置/书库/摘录/阅读清单不留下未命名空白文档。
3. 首页接入 `ReaderThemeCatalog` 和 `followSystemAppearance`，统一深/浅主题 token。
4. 补齐缺失文件、空阅读清单、坏 ReadingList 的错误态和移除入口。
5. 隔离 `UserDefaults`，避免测试和不同数据根相互污染。
6. 提交 `ReadingHomeWindow.swift`，增加首页 UI 测试和 `860×620 / 1180×760`、深/浅主题截图验收。

## 最终判定

**核心旧功能通过；0.6.6 新首页不通过严格验收。**

在完成上述 P1 修复并重新安装复核前，建议将 0.6.6 保持为本机预览版，不创建正式 Release。
