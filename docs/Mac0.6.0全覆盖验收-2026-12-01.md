# 轻阅 0.6.0 全覆盖测试与验收

> 2026-12-03关闭规则修订：本轮用户已确认所有小关闭入口统一二次确认，详见[问题记录与决议](issues/2026-12-02-macos-untitled-dirty-close-data-loss.md)。Mac修复目标0.6.4/build20待验收；本文保留旧版本的计划/失败/测试事实，不改写为通过，也不再作为“只有小×确认”的当前契约。


- 验收日期：2026-12-01
- 验收对象：`macos` 分支，0.6.0 / Mac 构建 16
- 本机安装：`/Applications/轻阅.app`，0.6.0 / 16，universal（x86_64 + arm64）
- 交付目录：`交付产品/轻阅-macOS-0.6.0/`
- 验收性质：本机全覆盖自动测试 + 构建/产物检查 + 已有版本的人工冒烟

## 结论

**自动测试、构建、签名、架构、校验和和设置窗口冒烟均通过。**

但人工验收发现 **`⌘W`、菜单/右键“关闭当前标签”对未命名脏文档仍会静默丢弃**，只有标签小 `×` 会弹二次确认。这是未保存正文丢失风险，因此本次产品验收不能判定为“全部通过”，应判定为 **条件不通过（P0 阻断）**。

另外，`docs/Mac构建16验收.md` 仍有旧构建号和旧测试数量，需要同步修正。

## 一、自动测试

执行命令：

```bash
bash 开发空间/scripts/test.sh
```

退出码 0，全部通过：

| 套件 | 结果 |
|---|---|
| FileCoreTests | 32 组 |
| TextFeatureTests | 98 |
| ReadingDocumentTests | 331 |
| LineIndexTests | 6147 |
| TextSearchTests | 1050 |
| ThemeTests | 135 |
| TextAnchorMapperTests | 5 |
| BookmarkStoreTests | 15 |
| AnnotationStoreTests | 31 |
| WorkspaceParityTests | 24 |
| MarkdownLinksTests | 5 |
| MarkdownLinkRenderingTests | 41 |
| UpdateServiceTests | 38 |
| MarkdownTableEditingTests | 205 |
| MarkdownAssetWriterTests | 9 |
| ReadingMediaCacheTests | 4 |
| MarkdownListEditingTests | 150 |
| MermaidFlowchartTests | 61 |
| TextEditingTests | 1086 |
| WorkspaceStoreTests | 22 组 / 106 |
| QuickOpenTests | 35 |
| MermaidSequenceTests | 74 |
| FormattingParityTests | 192 |
| RichReadingTests | 93 |
| MarkdownBreakTests | 58 |
| UIWorkflowTests | 96 |
| WindowMenuBarTests | 27 |
| ReaderMenusTests | 42 |
| MacParityWorkflowTests | 33 |
| AppearanceParityTests | 77 |
| LayoutParityTests | 119 |
| CurrentSyncWorkflowTests | 16 |
| WorkspaceWindowTests | 8 |
| ReadingListWindowTests | 23 |
| AnnotationPanelWindowTests | 13 |

特别确认：

- `Discard tombstones prevent a queued automatic save from resurrecting a draft` 通过。
- `UIWorkflowTests` 覆盖了红色窗口关闭、退出自动保存和显式保存清理。
- `TextSearchTests` 覆盖大文件分块、进度、取消和非 ASCII 边界。
- `ThemeTests` 覆盖主题 token、对比度和设置序列化。

## 二、构建与产物

执行命令：

```bash
bash 开发空间/scripts/build.sh
bash 开发空间/scripts/check-artifact.sh
```

结果：

- 构建：0.6.0 / Mac 构建 16，universal。
- 产物：`交付产品/轻阅-macOS-0.6.0/轻阅.app`（约 6.6 MB）。
- 交付 ZIP：`交付产品/轻阅-macOS-0.6.0-交付.zip`（约 3.6 MB）。
- `lipo -archs`：`x86_64 arm64`。
- `codesign --verify --deep --strict`：通过。
- SHA256：`交付产品` 与 `/Applications` 的 `LightReader` 一致：`096a004a51faad6c9b0e84130cfb42279c5ca4813b3d58369f9a64f1d8af0782`。
- `check-artifact.sh`：版本、构建号、架构、签名、SHA256 和 ZIP 解包检查通过。
- `git diff --check`：无空白错误。

## 三、人工冒烟

### 通过

- `/Applications/轻阅.app` 关于窗口显示：**版本 0.6.0 · Mac 构建 16 (16)**。
- 主窗口存在“设置”按钮；打开设置窗口成功。
- 设置窗口读取到：
  - 7 套主题：经典、咖色暖读、青瓷古色、海盐蓝、烟雨紫、墨蓝深色、纸白极简；
  - 4 个图标：天空蓝、樱花紫、薄荷珊瑚、蜜桃紫；
  - 字号、阅读字体、阅读行距、段间距、阅读版心控件均可访问。

### 不通过：`⌘W` 关闭未命名脏文档静默丢弃

复现：

1. 启动 `0.6.0 / 16`。
2. `⌘N` 新建文档，输入内容。
3. 按 `⌘W`。
4. 新标签直接消失，没有“保存 / 保留草稿 / 取消 / 丢弃”提示。

代码证据：

- `ReaderWindow.swift:1022` `closeTab(_:origin:)` 默认参数是 `.command`。
- `closeCurrent` 调用 `closeTab(current)`，未指定 `.tabX`。
- 只有标签小 `×` 传入 `origin: .tabX` 才会弹“确定丢弃这份临时文档吗？”。
- `closeAllTabs`、右键“关闭此标签/关闭其他标签”同样使用默认 `.command`。

影响：

- 键盘关闭、菜单关闭和右键关闭仍可能让用户丢失未命名正文。
- 自动保存没有挽救这一点，因为关闭路径会删除对应 UUID 草稿。

建议：

- 所有关闭入口都走同一“未命名脏文档”确认；
- 或至少把 `.command` 也按 `.tabX` 处理；
- 增加 UI 回归：`⌘N → 输入 → ⌘W → 取消/丢弃 → 草稿状态与正文状态正确`。

## 四、文档一致性

`docs/Mac构建16验收.md` 存在过期内容：

- 文件标题是“Mac 构建 16”，但正文写“目标构建号：**14**”。
- 自动检查仍写 `UIWorkflow 95`、`WorkspaceStore 102`，本次实际为 `96`、`22 组 / 106`。
- 建议把验收结果更新为本次实际数字，并写明构建号 16。

## 五、风险与未覆盖项

- `AppIcon.icns` 虽然有 1024 槽位，但 `make-icon.swift` 仍从 512 的 `Qingyue-sky.png` 生成；Finder/Launchpad 的图标细节可能是放大结果，建议用 @2x 1024 源图重生成。
- 选区重复高亮已限制查询长度和匹配预算，但尚未覆盖超长文档下连续拖选的性能验收。
- 外部项目未做：Apple Silicon 实机启动/性能、Developer ID 签名、公证、Gatekeeper、多显示器/缩放、真实系统剪贴板。
- `check-artifact.sh` 通过不等于这些外部条件通过。

## 六、验收判定

| 项目 | 判定 |
|---|---|
| 自动测试 | 通过 |
| 构建/架构/签名/校验和 | 通过 |
| 启动与设置冒烟 | 通过 |
| 未保存正文关闭安全 | **不通过（P0）** |
| 文档一致性 | **需修正** |
| 外部 Apple Silicon/公证/多屏/剪贴板 | 未执行 |

**最终判定：自动测试与产物验收通过，但产品验收不通过。阻断项是 `⌘W`/菜单/右键关闭未命名脏文档仍静默丢弃正文。**
