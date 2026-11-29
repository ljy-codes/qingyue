# 轻阅 Mac 0.4.0 新功能评审

- 评审日期：2026-11-29
- 评审对象：`macos` 分支，0.4.0 / Mac 构建 14
- 已安装版本：`/Applications/轻阅.app`，universal（x86_64 + arm64）
- 评审范围：universal 构建、@2x 图标、大文件搜索、未命名文档自动保存、设置窗口、选区重复高亮、更新检查、产物检查

## 结论

本轮修复了结构化工具栏空带和启动滚动锚点，新增的选区重复高亮功能基本可用；universal 产物检查也能通过。

但**未保存内容的关闭/退出路径仍存在明确的丢失风险**，这是当前最优先需要处理的问题。选区重复高亮在长文档上也存在明显的性能隐患。

## 优先级总表

| 优先级 | 问题 | 状态 |
|---|---|---|
| P0 | 关闭未命名脏标签静默删除草稿和正文 | 未解决 |
| P0/P1 | 排除恢复草稿的未命名文档在退出/关窗时丢失 | 未解决 |
| P1 | 自动保存写入与关闭删除存在竞态 | 未解决 |
| P1 | AppIcon.icns 仍从 512 PNG 放大 | 未解决 |
| P1 | 选区重复高亮在长文档上复制全文并扫描全文 | 新增问题 |
| P2 | 每次显式保存同步全量写会话/草稿 | 未解决 |
| P2 | 更新检查可能推荐旧 legacy 构建 | 未解决 |
| P2 | 产物检查未校验 ZIP 内签名/架构 | 未解决 |
| P2 | 选区重复高亮对单字符/标点产生大量匹配 | 新增问题 |

## 已改善

### 结构化工具栏空带

- `f090a89`：`toolsContainer` 改用编辑器底色，避免结构化文档只显示少量操作时出现整条蓝色空带。
- `e36868f`：非 Markdown 文档隐藏 `presentationHint`，布局测试增加断言。

### 启动滚动锚点

- `c8e4db0`：工作区恢复后延迟到布局完成，再重新 `scrollToSource(anchor)`，减少正文被工具栏遮挡。
- 建议补一条真实启动恢复的 UI 回归，而不只靠静态布局检查。

### 选区重复高亮

- `69548f9`：选中单词/短片段后，其他相同片段显示弱高亮，主选区保持系统原生样式。
- `UIWorkflowTests` 覆盖了高亮出现和清空。
- 搜索高亮优先于重复高亮，复制仍只作用于主选区。

## P0：关闭未命名脏标签会静默丢正文

代码位置：`开发空间/Sources/ReaderWindow.swift:1018-1024`

当前逻辑：

- 只要 `file.url == nil && file.isDirty`，直接调用 `workspace.removeDraftsAndWait(ids:)` 删除草稿并关闭标签。
- 不弹“保存 / 保留草稿 / 取消 / 丢弃”确认。
- `closeAllTabs`、右键“关闭此标签”“关闭其他标签”复用同一路径。
- `UIWorkflowTests` 中的测试文字目前是“点击标签叉号后必须丢失”，把丢失行为写成了预期。

影响：

- 用户新建文档、输入内容后误点关闭，正文和自动保存草稿同时消失。
- 自动保存会制造“已经保存过”的错觉，但没有恢复入口。

建议：

1. 未命名脏标签至少提供“保存 / 保留草稿并关闭 / 取消 / 丢弃”。
2. 若产品坚持无弹窗，必须保留 UUID 草稿并从会话移除标签，不能删除草稿。
3. 关闭全部、关闭其他标签使用同一安全策略。
4. 修改测试预期，增加“关闭前有草稿、关闭后仍可恢复”的真实回归。

## P0/P1：排除草稿的未命名文档退出时丢失

代码位置：`开发空间/Sources/ReaderWindow.swift:1042-1048`

当前逻辑：

- `confirmDocumentsClosure(skipUntitled: recoveryEnabled)` 在全局恢复开启时跳过所有未命名脏标签。
- 跳过条件没有检查 `tab.recoverDraft`。
- 后续 `workspaceSnapshot` 只保存 `recoverDraft == true` 的草稿。

影响：

- 全局恢复开启，但某份未命名文档被用户排除草稿时，退出/关窗既不提示保存，也不写草稿，正文丢失。

建议：

- `skipUntitled` 只在 `recoveryEnabled && tab.recoverDraft` 时成立。
- 排除草稿的未命名文档必须走保存/取消/不保存确认。
- 增加“全局恢复开 + 当前文档排除 + 未命名脏文档 + 退出”的回归。

## P1：自动保存与关闭删除存在竞态

代码位置：

- `ReaderWindow.swift:1945`：自动保存排队 `saveDraftsOnly`
- `ReaderWindow.swift:1024`：关闭标签同步 `removeDraftsAndWait`
- `WorkspaceStore.swift:187`：`performSaveDraftsOnly`

竞态：

1. 定时器捕获未命名标签并排队写入草稿。
2. 用户关闭标签，删除操作先执行。
3. 排队的自动保存后执行，重新写回同一 UUID 草稿。
4. 下次启动把已关闭标签作为孤儿草稿恢复。

建议：

- store 层维护本次进程的 tombstone/已删除 UUID 集合，自动保存跳过。
- 或关闭时取消尚未执行的自动保存并等待队列收敛。
- 补真实竞态回归：暂停队列 → 捕获 → 关闭 → 放行写入 → 重启检查。

## P1：AppIcon.icns 仍从 512 PNG 放大

代码位置：`开发空间/scripts/make-icon.swift:29`

现状：

- ICNS 仍读取 `Resources/IconThemes/Qingyue-sky.png`（512）。
- 仓库已有 `Qingyue-sky@2x.png`（1024），但只被 `AppIconTheme.load` 用于 Dock 图标。
- Finder / Launchpad 仍显示 512 放大的 AppIcon，与 Dock 的 1024 图标清晰度不一致。
- `check-artifact.sh` 只检查 @2x 文件存在且为 1024，不检查 ICNS 内部是否有 1024 表示。

建议：

- `make-icon.swift` 优先使用 `Qingyue-sky@2x.png`。
- 用 `iconutil`/`sips` 检查 ICNS 的 1024 槽位。
- 在 Dock、Finder、Launchpad 三处并排目检。

## P1：选区重复高亮在长文档上有性能风险

代码位置：`开发空间/Sources/ReaderWindow.swift:1784-1820`

问题：

- 120ms 防抖之前就执行 `let source = view.string`，50 MiB 文档每次拖选都会复制整篇文本。
- 随后 `paintSearchMatches()` 会遍历 editor/preview，移除整篇临时背景，并重跑最多 500 条批注的锚点修复。
- 单字符/标点选择最多生成 100,000 个 `SearchMatch`，最终只绘制前 3,000 个。
- 选中 `cat` 会高亮 `category`，因为没有全词限制。
- 选区重复搜索与正式查找共用 `searchQueue`，可能互相延迟。

建议：

- 防抖后再读取选区和必要文本，不要每次复制全文。
- 至少要求 2–3 个字符；单字符/标点默认不启用。
- 限制最大匹配数或按可见范围绘制。
- 选区提示使用独立低优先级队列。
- 清理旧标记时只清理旧范围，不清全文。

## P2：其他遗留

### 显式保存阻塞主线程

`ReaderWindow.swift:1994` 的 `writeRecoveryAndWait` 在每次保存后同步写完整会话和草稿；大工作区可能让 ⌘S 卡顿。建议原文件保存成功后，把草稿清理放后台，或只同步删除当前 UUID。

### 更新检查可能推荐旧构建

`UpdateService.swift:49-60` 在找不到更高语义版本时，会回退到任意 `macos-build-*` 且 build > currentBuild 的发布。对 0.4.0 build14 用户，legacy build15 也可能被当作更新。

### 产物检查可加强

- universal 检查只做 `lipo -archs` 子串匹配，未排除多余架构。
- SHA256SUMS 校验的是交付目录，ZIP 解包后只核对版本/文件存在，没有重新 `codesign` 或校验架构。
- `QINGYUE_MACOS_TARGET` 允许 `13.` 这类不完整版本。

## 建议修复顺序

1. 关闭未命名脏标签不再静默丢正文。
2. 排除草稿的未命名文档退出必须确认。
3. 自动保存与关闭删除增加 tombstone，消除竞态。
4. AppIcon.icns 使用 1024 源图。
5. 选区重复高亮增加最小长度和文档规模限制，避免长文档滞后。
6. 处理保存阻塞、legacy 更新回退和产物检查缺口。

## 验证状态

- `check-artifact.sh` 通过：0.4.0 / 构建 14，架构 `x86_64 arm64`，签名和 SHA256 校验通过。
- 已有测试覆盖大文件搜索、进度/取消、@2x 资源和选区重复高亮。
- 自动保存测试目前把“关闭标签丢弃正文”写成了预期，需要先改产品行为再改测试。
- 本轮只做评审与记录，未修改 app 代码。
