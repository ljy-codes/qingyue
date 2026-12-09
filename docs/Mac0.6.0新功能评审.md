# Mac 0.6.0 新功能评审

> 历史背景记录：本文中的版本、清空状态和未来建议仅指当时，不覆盖当前WIN-REWRITE-3；当前Mac0.6.7/build31、Windows已有2612b1d与0.6.6发布，新增合同证据NOT_RUN。唯一执行入口见[当前合同](windows/README.md)。

> 2026-12-03关闭规则修订：本轮用户已确认所有小关闭入口统一二次确认，详见[问题记录与决议](issues/2026-12-02-macos-untitled-dirty-close-data-loss.md)。Mac修复目标0.6.4/build20待验收；本文保留旧版本的计划/失败/测试事实，不改写为通过，也不再作为“只有小×确认”的当前契约。


> 历史/背景资料：不能覆盖 [Windows 重写执行规格](windows/README.md)。Windows 当前分支已清空；本文件不表示新实现已完成，也不授权选择另一套技术或行为。

评审对象：`macos` 分支，0.6.0 / Mac 构建 16；已安装 `/Applications/轻阅.app` 为 universal（x86_64 + arm64）。重点检查本轮新增的 universal 升级、大文件搜索、自动保存未命名文档、@2x 图标、更新检查和产物检查。

## 总体结论

构建产物检查通过，universal 二进制和四个 @2x 图标资源齐全；大文件搜索的分块、进度与取消设计方向正确。但**自动保存未命名文档带来的关闭/退出路径存在明确的未保存正文丢失风险**，这是本轮最需要先修的问题。

## P0 · 关闭未命名脏标签会静默丢正文

证据：

- `ReaderWindow.swift:1001-1007`：只要 `file.url == nil && file.isDirty`，`closeTab` 直接调用 `workspace.removeDraftsAndWait(ids:)`，不弹保存/保留/取消确认。
- 同一路径也用于 `closeAllTabs`、右键“关闭此标签/关闭其他标签”。
- `UIWorkflowTests.swift` 新增测试文字直接写着“点击标签叉号后必须丢失”，说明测试把静默丢弃当成了预期。

影响：

- 用户新建文档、输入内容后误点标签叉号，正文和已自动保存的草稿同时消失。
- 自动保存反而制造了“已经保存过”的错觉，却没有恢复入口。

建议：

- 未命名脏标签至少弹出“保存 / 保留草稿并关闭 / 取消 / 丢弃”四选一；
- 若产品坚持不弹窗，应保留 UUID 草稿并把标签从会话移除，不能调用删除草稿；
- 关闭全部、关闭其他标签沿用同一安全策略。

## P0/P1 · 排除草稿的未命名文档在退出/关窗时可能丢失

证据：

- `ReaderWindow.swift:1021-1028`：`confirmDocumentsClosure(skipUntitled: recoveryEnabled)` 在全局恢复开启时跳过**所有**未命名脏标签。
- 跳过条件没有检查 `tab.recoverDraft`。
- 后续 `workspaceSnapshot` 只保存 `recoverDraft == true` 的草稿。

影响：

- 用户开启全局恢复，但对某份未命名文档点了“排除恢复草稿”；退出或关窗时既没有保存提示，也不会写草稿，正文丢失。
- 这是比普通关闭更隐蔽的数据丢失路径。

建议：

- `skipUntitled` 只在 `recoveryEnabled && tab.recoverDraft` 时成立；
- 排除草稿的未命名文档必须走保存/取消/不保存确认。

## P1 · 自动保存写入与关闭删除存在竞态

证据：

- `automaticSaveUntitledDocuments` 在 5 分钟定时器或测试入口中把 `saveDraftsOnly` 排入 `WorkspaceStore.queue`。
- `closeTab` 用 `removeDraftsAndWait` 在同一队列删除草稿。
- `generation` 只用来丢弃过期 UI 回调，不会阻止已经排队的自动保存写回。

竞态：

1. 定时器捕获未命名标签并排入 `saveDraftsOnly`；
2. 用户关闭该标签，`removeDraftsAndWait` 先执行并删除草稿；
3. 排队的 `saveDraftsOnly` 后执行，重新写入同一 UUID 草稿；
4. 下次启动把已关闭标签作为孤儿草稿恢复。

建议：

- 在 store 层维护本次进程的 tombstone/已删除 UUID 集合，`performSaveDraftsOnly` 跳过；
- 或在关闭时取消尚未执行的自动保存并等待队列收敛；
- 补真实竞态回归：暂停 store 队列 → 捕获 → 关闭 → 放行写入 → 重启检查。

## P1 · AppIcon.icns 仍从 512 PNG 放大，@2x 只修了 Dock 图标

证据：

- `scripts/make-icon.swift:29` 仍读取 `Resources/IconThemes/Qingyue-sky.png`（512）。
- `Resources/IconThemes/` 已有 1024 `Qingyue-sky@2x.png`，但 ICNS 生成不使用它。
- `AppIconTheme.load` 优先加载 @2x，因此 Dock 的“天空蓝”是 1024，而 Finder/Launchpad 的 AppIcon 是 512 放大，两个入口清晰度不一致。
- `check-artifact.sh` 只检查四个 @2x 文件存在且为 1024，不检查 `AppIcon.icns` 内是否真的包含 1024 表示。

建议：

- `make-icon.swift` 优先使用 `Qingyue-sky@2x.png`，找不到再回退 512；
- 用 `iconutil`/`sips` 检查 ICNS 的 1024 槽位，不只检查源 PNG；
- 在 Dock、Finder、Launchpad 三处并排目检。

## P2 · 每次保存都同步等待完整会话/草稿写入

证据：

- `saveCurrent` 成功后调用 `writeRecoveryAndWait()`。
- `writeRecoveryAndWait` 在主线程调用 `workspace.saveAndWait(session:drafts:)`，会把当前所有标签和草稿编码后同步写入。
- 草稿总量上限 150 MB，标签上限 200 个。

影响：

- 大工作区/大草稿时，⌘S 可能在主线程阻塞明显；保存全部会重复等待多次。

建议：

- 显式保存原文件成功后，草稿清理由后台完成并显示“清理中”，不要阻塞 UI；
- 或只同步删除当前文件对应 UUID，不做全量会话重写。

## P2 · 自动保存定时器与既有 1.5 秒草稿写入重复

证据：

- `scheduleRecovery()` 在正文变化后 1.5 秒会调用 `writeRecovery()`，其中已包含未命名文档草稿。
- 新增的 5 分钟定时器 `automaticSaveUntitledDocuments` 又做一次 `saveDraftsOnly`。

影响：

- 多数情况下两者重复；自动保存的真实价值主要是“长时间无输入但进程崩溃”的兜底，而崩溃时还受 5 分钟窗口限制。

建议：

- 明确保留两条路径的理由，或合并为一个可取消、可观测的草稿调度器；
- 状态栏显示最近草稿写入时间，避免用户误以为已保存原文件。

## P2 · 更新检查可能推荐旧的 legacy 构建

证据：

- `UpdateService.swift:49-60`：先选语义版本更高的 `vX.Y.Z-macos`；如果没有，再选任何 `macos-build-*` 且 build > currentBuild 的发布。
- 对当前 `0.6.0 build16`，如果远端存在 legacy `macos-build-15`（0.1.0），会被当成“更新”。

影响：

- 长期分支迁移期间，可能把旧功能集推荐给新版本用户。

建议：

- legacy `macos-build-*` 只在当前产品版本本身就是 0.1.0 或没有可用语义版本时作为兜底；
- 增加“0.6.0 build16 + legacy build17”回归。

## P2 · 产物检查可进一步增强

- universal 检查只看 `lipo -archs` 是否包含 x86_64/arm64 子串，未排除多余架构。
- 校验 `SHA256SUMS.txt` 的是交付目录，不校验 ZIP 自身；ZIP 解包后只核对版本/构建号/可执行文件存在，没有重新 `codesign` 或校验架构。
- `QINGYUE_MACOS_TARGET` 校验允许 `13.` 这类不完整版本。
- CI 模板存在但未启用，README 已说明“本地执行”，不是隐性缺陷，但发布前应固定入口。

## P2 · 搜索与设置体验

- 搜索完成后自动选中第一个匹配（`pendingFind == nil && !matches.isEmpty { find(backward:false) }`），可能在用户继续输入时抢走阅读选区；建议只在用户按回车/下一个时跳转。
- `findCounter` 在 1 MB 分块时更新百分比，50 MB 文件约 50 次主线程更新，量可控，但应确保状态栏更新不触发额外全文重排。
- 设置窗口中的变更立即生效且没有“取消”回滚；主题卡与下拉框并存，操作路径略重复。属于体验问题，不是数据错误。

## 验证状态

- `check-artifact.sh` 通过：0.6.0 / 构建 16，架构 `x86_64 arm64`，签名和 SHA256 校验通过。
- 已有测试覆盖大文件搜索、进度、取消、@2x 资源和自动保存路径；但自动保存测试把“关闭标签丢弃正文”写成了预期，需要先改产品行为再改测试。
- 本轮只做评审，未修改代码。

---

# 2026-11-29 更新复核

复核基线：`macos` 分支，0.6.0 / Mac 构建 16；新增提交 `e36868f`、`f090a89`、`c8e4db0`、`69548f9`、`ba20edb`。

## 本轮已改善

- **结构化工具栏空带**：`f090a89` 将 `toolsContainer` 改为编辑器底色，并在 `e36868f` 中隐藏非 Markdown 的 `presentationHint`；布局测试补了一条断言。
- **启动滚动锚点**：`c8e4db0` 在布局完成后再次 `scrollToSource(anchor)`，避免启动时正文被工具栏遮挡。
- **选区重复项提示**：`69548f9` 实现选中单词/短片段后异步高亮同文其他相同片段，主选区不变；`UIWorkflowTests` 覆盖高亮出现与清理。

## 仍然未解决的高优先级问题

### P0：关闭未命名脏标签仍会静默丢正文

`ReaderWindow.swift:1018-1024` 仍是原逻辑：未命名且 dirty 的标签直接 `removeDraftsAndWait` 后关闭，不询问保存/保留/取消。`closeAllTabs`、右键关闭也复用该路径。测试仍以“点击标签叉号后必须丢失”为预期。

### P0/P1：排除草稿的未命名文档退出时仍可能丢失

`ReaderWindow.swift:1042-1048` 的 `skipUntitled` 仍只判断 `tab.file.url == nil`，没有判断 `tab.recoverDraft`。全局恢复开启但当前文档排除草稿时，退出/关窗既不提示也不写草稿。

### P1：自动保存与关闭删除竞态仍在

`automaticSaveUntitledDocuments`（`ReaderWindow.swift:1945`）排队 `saveDraftsOnly`，`closeTab` 使用 `removeDraftsAndWait` 删除草稿；`persistenceGeneration` 只过滤 UI 回调，不阻止已排队的写回。已关闭标签的草稿仍可能在关闭后被重新写回，并在下次启动作为孤儿草稿出现。

### P1：AppIcon.icns 仍从 512 PNG 放大

`开发空间/scripts/make-icon.swift:29` 仍使用 `Qingyue-sky.png`，没有优先使用 `Qingyue-sky@2x.png`。新增 @2x 只改善了 Dock 的 `AppIconTheme.load`，Finder/Launchpad 仍是 512 放大。`check-artifact.sh` 只校验 @2x 文件存在，不校验 ICNS 内是否有 1024 槽位。

### P2：`writeRecoveryAndWait` 仍阻塞主线程

`ReaderWindow.swift:1994` 在每次显式保存后同步调用全量 `saveAndWait`；大工作区/大草稿时 ⌘S 可能明显卡顿。

### P2：更新检查仍可能推荐 legacy 构建

`UpdateService.swift:49-60` 在找不到更高语义版本时，会回退到任意 `macos-build-*` 且 build > currentBuild 的发布；对 0.6.0 build16 用户，legacy build15 也会被当作更新。

## 新增功能：选区重复高亮的评审

实现位置：`ReaderWindow.swift:1784-1820`。

### P1：大文档下每次选区变化可能阻塞/抖动

- `scheduleSelectionHighlight` 在 120ms 防抖**之前**就执行 `let source = view.string`，对 50 MiB 文档每次拖选/移动选区都会复制整篇文本。
- 进入搜索前还会调用 `paintSearchMatches()`，它会遍历 editor/preview，移除整篇文本的临时背景，并重跑 `paintAnnotationMatches()`（最多 500 条批注的锚点修复）。在长文档 + 多批注下，光标移动也会触发明显开销。
- 建议：防抖后只取选区和必要范围；对超大文档限制或关闭重复提示；把清标记限制在旧标记范围，不要每次清全文。

### P2：单字符/标点选择可能产生大量无意义匹配

- 目前只拒绝空白和换行，不限制最小长度；选中 `e`、`.`、`的` 等常见字符时，最多会生成 100,000 个 `SearchMatch`，最终只绘制前 3,000 个。
- 选中 `cat` 会高亮 `category`，因为没有全词限制。
- 建议：至少要求 2–3 个字符；对单字符/标点默认不启用；考虑提供全词匹配开关。

### P2：重复高亮与查找共用队列、可能互相延迟

`searchQueue` 同时承载正式查找和选区重复搜索；选中常见词时，正式 ⌘F 查找可能排在重复搜索之后。建议为选区提示使用独立低优先级队列，或让正式查找优先。

### P2：高亮闪烁与清理时序

每次选区变化先清空旧标记，再异步搜索；快速拖选时会出现“先闪一下旧高亮消失、再重新出现”的视觉抖动。可在旧结果仍有效时保留到新结果到达，或使用更短的防抖。

## 建议顺序

1. 先修关闭未命名标签/排除草稿的静默丢失（P0）。
2. 修自动保存与删除草稿的竞态。
3. 修 AppIcon 512 → 1024 ICNS。
4. 限制选区重复高亮的最小长度和文档规模，避免长文档滞后。
5. 处理更新检查的 legacy 版本回退和保存时的全量阻塞。
