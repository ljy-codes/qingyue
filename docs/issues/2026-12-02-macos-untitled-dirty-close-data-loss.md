# Mac 0.6.2 未命名脏文档关闭时静默丢失正文

- 记录日期：2026-12-02
- 影响版本：Mac 0.6.0 / build 16、0.6.2 / build 18
- 参考提交：`a181c4856c6367726196164c4713794110fc496c`
- 严重级别：**P0（数据丢失）**
- 当前状态：**已在 Mac 0.6.4 / build 20 修复；本轮用户明确所有小关闭入口统一二次确认，原 HOLD-CLOSE 产品语义已解除，Windows仍需独立实现/验收**
- 相关入口：`⌘W`、文件菜单“关闭当前标签”、`⇧⌘W`“关闭全部标签”、标签右键“关闭此标签/关闭其他标签/关闭全部标签”

## 2026-12-03 修复与产品决议

本轮用户确认“这些小的关闭方式，应该有二次确认”。最终采用统一小关闭确认：标签×、⌘W、菜单、右键关闭当前/其他/全部，对未命名脏文档均显示“丢弃临时文档 / 取消”。确认后才清对应UUID草稿；取消保留正文/选区/dirty/草稿并停止剩余批量操作。红色关窗/退出仍同步保存临时草稿，正式文件不删除。

Mac 0.6.4/build20 已去掉 CloseOrigin 分叉，增加模态重入保护、取消时阅读选区保留、删除失败后的恢复资格保护和异常返回按取消处理。专项 CloseSafetyWorkflowTests 160 项、UIWorkflowTests 97 项、ModalSafetyTests 23 项、WorkspaceStoreTests 23组113项通过，Mac全量回归和universal构建/产物检查通过。详见[0.6.4修复与验收](../archive/mac/legacy/Mac0.6.4关闭安全修复与验收.md)。

以下为0.6.0/0.6.2的历史复现、代码证据与当时建议，不再是当前版本状态或未决规则。

## 摘要

新文档尚未保存且已有实际内容时，只要通过**标签小 `×` 以外的关闭入口**关闭，应用会直接关闭标签并删除对应的 UUID 恢复草稿，不弹“保存 / 取消 / 不保存”或“是否丢弃”的确认框。

用户已经输入的正文和自动保存的恢复草稿会同时消失，重启轻阅后也无法恢复。

同一个动作通过标签小 `×` 执行时，反而会弹出二次确认：

> 未保存的临时文档
>
> 这份新文档尚未保存。确定丢弃这份临时文档吗？
>
> 丢弃临时文档 / 取消

因此问题不是“产品决定静默丢弃”，而是**不同关闭入口的安全语义不一致**。

## 影响范围

只有同时满足以下条件的文档受影响：

- 没有正式文件路径（`file.url == nil`）；
- 处于脏状态（`file.isDirty`）；
- 有实际内容，或已有非自动生成的建议名称。

以下情况不受影响：

- 已保存到正式路径的文件：关闭时走“保存 / 取消 / 不保存”流程；
- 自动生成的空白新文档：不弹丢弃确认，也不会生成占位恢复草稿；
- 点击标签小 `×`：会弹“未保存的临时文档”确认；
- 红色窗口关闭、`⌘Q` / 进程退出：走会话与草稿同步保存流程；
- 标签小 `×` 之外的入口：**本问题所在路径**。

## 复现步骤

1. 启动 Mac 0.6.2 / build 18；
2. 按 `⌘N` 新建文档；
3. 输入一段内容，例如“重要内容”；
4. 按 `⌘W`；
5. 观察标签直接消失，没有确认框；
6. 重新启动轻阅，文档没有恢复。

也可以把第 4 步替换为：

- 文件菜单 →“关闭当前标签”；
- `⇧⌘W`“关闭全部标签”；
- 标签右键 →“关闭此标签”；
- 标签右键 →“关闭其他标签”；
- 标签右键 →“关闭全部标签”。

## 实际结果与预期

| 项目 | 实际结果 | 预期结果 |
|---|---|---|
| 关闭未命名脏文档 | 直接关闭标签 | 至少询问保存 / 取消 / 不保存，或保留可恢复草稿 |
| 恢复草稿 | 随标签一起删除 | 未经用户确认不得删除 |
| 重启恢复 | 无法恢复 | 未确认丢弃前应能恢复 |
| 标签小 `×` | 正确弹出二次确认 | 保持不变 |
| 批量关闭 | 逐项静默丢弃 | 遇到未命名脏文档时先暂停并给出安全选择 |

## 代码定位

### 1. 菜单与快捷键入口

- `开发空间/Sources/ReaderMenus.swift:59`：`关闭当前标签` → `closeCurrent:`，快捷键 `⌘W`
- `开发空间/Sources/ReaderMenus.swift:60`：`关闭全部标签` → `closeAllTabs:`，快捷键 `⇧⌘W`
- `开发空间/Sources/ReaderMenus.swift:157`：标签菜单 `关闭其他标签` → `closeOtherDocuments:`

### 2. 标签小 `×` 与命令入口分叉

`开发空间/Sources/ReaderWindow.swift:1022`：

```swift
@discardableResult private func closeTab(_ index: Int, origin: CloseOrigin = .command) -> Bool {
```

`closeTab` 默认 `origin` 是 `.command`。只有标签小 `×` 在 `ReaderWindow.swift:514` 传入 `.tabX`：

```swift
if let self = self, let i = self.tabs.firstIndex(where: { $0.file.id == id }) {
    self.closeTab(i, origin: .tabX)
}
```

而以下入口都没有传 `.tabX`，因此使用默认 `.command`：

- `ReaderWindow.swift:978` `closeCurrent`
- `ReaderWindow.swift:1000-1007` `closeAllTabs`
- `ReaderWindow.swift:1117-1122` `closeOtherTabs`
- `ReaderWindow.swift:1342-1344` `closeOtherDocuments`
- `ReaderWindow.swift:1116` `closeContextTab`

### 3. 未命名脏文档的直接丢弃路径

`开发空间/Sources/ReaderWindow.swift:1026-1037`：

```swift
let isUntitledDirty = tabs[index].file.url == nil && tabs[index].file.isDirty
    && (!tabs[index].file.text.isEmpty || (tabs[index].file.suggestedName != nil && !tabs[index].automaticallyNamed))
if isUntitledDirty {
    if origin == .tabX {
        let result = alert("未保存的临时文档", "这份新文档尚未保存。确定丢弃这份临时文档吗？", buttons: ["丢弃临时文档", "取消"])
        if result != .alertFirstButtonReturn { return false }
    }
    if let error = workspace.removeDraftsAndWait(ids: [tabID]) {
        showError(error)
        return false
    }
}
```

关键点：`.command` 分支没有确认，直接进入 `removeDraftsAndWait`，删除该 UUID 的恢复草稿，然后移除标签。

### 4. 安全路径对照

以下路径是安全的，说明产品已有正确的安全流程，只是没有覆盖标签命令入口：

- `ReaderWindow.swift:1085-1103` `windowShouldClose`：关闭前同步保存会话和草稿，失败则拒绝关闭；
- `ReaderWindow.swift:1069-1083` `confirmQuit`：退出前完成最终快照，写入成功才退出；
- `ReaderWindow.swift:1050-1067` `confirmDocumentsClosure`：对脏文档执行保存 / 取消 / 不保存或保留草稿。

## 根因

1. 关闭入口被分成两套语义：
   - `.tabX`：有二次确认；
   - `.command`：无确认，直接删除草稿。
2. `.command` 分支没有复用 `confirmDocumentsClosure` 的安全流程。
3. 批量关闭逐项调用 `closeTab(i)`，每一项都可能在没有提示的情况下丢弃未命名脏文档。
4. 自动保存制造了“内容已保存过”的错觉，但关闭时删除的正是同一份恢复草稿。

## 为什么是 P0

- 用户已输入正文；
- 触发的是最常见关闭方式（`⌘W`、菜单、右键）；
- 没有确认；
- 正文、草稿、恢复入口同时消失；
- 重启无法找回；
- 不是界面瑕疵，而是直接的数据丢失。

`docs/Mac0.6.0全覆盖验收-2026-12-01.md` 已把该问题标为“未保存正文关闭安全：不通过（P0）”。0.6.2 只修复内嵌 SVG，没有改变关闭状态机。

## 修复建议

### 方案 A（推荐）

所有关闭入口统一走同一安全状态机：

- 标签小 `×`、`⌘W`、菜单、右键、批量关闭都调用同一“关闭文档”服务；
- 未命名脏文档必须出现“保存 / 取消 / 不保存”或“丢弃临时文档 / 取消”的明确确认；
- 未经确认不得调用 `removeDraftsAndWait`；
- 批量关闭遇到未命名脏文档时先暂停，取消后不得执行剩余破坏性动作。

### 方案 B

如果产品决定某些命令不弹确认：

- 至少保留该 UUID 草稿并把标签从会话移除；
- 不能调用 `removeDraftsAndWait`；
- 需要提供恢复入口，并在界面明确说明“已保留草稿”。

不建议继续保留当前“小 × 弹确认、其他入口静默删除”的不一致行为。

## 回归测试建议

1. `⌘N` → 输入 → `⌘W` → 取消 / 不保存 / 保存，分别验证正文、草稿、dirty、恢复状态；
2. 文件菜单与右键“关闭此标签”走同一路径；
3. “关闭其他标签”“关闭全部标签”混合包含未命名脏文档、正式脏文件、干净文件；
4. 批量关闭中用户取消后，后续标签不得继续关闭；
5. 关闭后立即重启，验证已确认丢弃的 UUID 不复活、未确认丢弃的草稿仍可恢复；
6. 自动保存队列挂起时执行关闭，验证排队写入不能复活或误删草稿；
7. 标签小 `×` 行为保持不变；
8. 红色窗口关闭、`⌘Q`、进程退出仍保持同步保存草稿的行为。

## 与 Windows 契约的关系

main 的 `docs/windows/功能行为契约.md` F06 已将该入口标记为 `HOLD-CLOSE`：

- Windows 不得自行选择“静默丢弃”“额外确认”或“自动保留”；
- 该分支保持未实现 / HOLD；
- 在 main 明确最终决议并完成 Mac/Windows 共同验收前，不能宣称完整对齐版本。

因此该问题不仅是 Mac 缺陷，也阻断了 Windows 的 P7 完整回归和“完整对齐”发布。

## 相关文件

- `开发空间/Sources/ReaderWindow.swift`
- `开发空间/Sources/ReaderMenus.swift`
- `开发空间/Sources/WorkspaceStore.swift`
- `开发空间/Tests/UIWorkflowTests.swift`
- `docs/Mac0.6.0全覆盖验收-2026-12-01.md`
- main：`docs/windows/功能行为契约.md` F06 / `HOLD-CLOSE`
