# 轻阅 Qingyue

轻量的本地文本阅读与编辑工具。仓库把功能契约、平台实现和发布记录分开维护。

## 当前版本

- Mac：0.6.0 / 构建 16，universal（x86_64 + arm64），预览版。
- Windows：历史 0.18.0；本轮不重新验收、不改写历史版本。
- Mac 最新 Release：[v0.6.0-macos](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.0-macos)。

## 分支职责

- `main`：只记录功能需求、功能对照、平台规则、验收结论和发布说明。
- `macos`：Swift/AppKit Mac 实现、Mac 测试、构建脚本和 Mac 交付记录。
- `windows`：C#/WPF Windows 实现、Windows 测试、安装器和 Windows 交付记录。

两端保持同一功能契约，系统菜单、文本组件、剪贴板、文件对话框、签名和安装器使用各自平台实现。新增功能先记录在 `main`，再分别在 `macos` 和 `windows` 实现与验收。本轮只完成 Mac 0.6.0；Windows 源码不改。

## 功能契约

- TXT、Markdown、JSON/JSONC、YAML、INI/CONF、XML 等文本阅读与编辑。
- 多标签、阅读/编辑模式、Markdown 分屏、目录、图片、表格、有限 Mermaid。
- 搜索替换、工作区、阅读清单、书签、批注、阅读简报、会话恢复和新文档自动保存。
- 未命名临时文档每 5 分钟、窗口关闭和进程退出时保存恢复草稿；标签小 `×` 二次确认后丢弃；正式保存清理对应 UUID 草稿；正式路径关闭不得删除原文件。
- 选区重复项提示：当前选中词的其他相同片段显示弱高亮，复制仍只取主选区。

完整功能契约见[功能对照表](docs/功能对照表.md)、[轻阅 0.5–1.0 升级建议](docs/轻阅0.5-1.0界面与系统升级建议.md)和[Windows 完整实现交接清单](docs/Windows完整实现交接清单.md)。

## 文档

- [Mac 0.6.0 方案与验收](docs/Mac0.6.0方案与验收.md)
- [Mac 构建 16 验收](docs/Mac构建16验收.md)
- [Mac 0.6.0 新功能评审](docs/Mac0.6.0新功能评审.md)
- [Mac / Windows 功能对照](docs/功能对照表.md)
- [跨平台版本与功能对齐规则](docs/跨平台版本与功能对齐规则.md)
- [GitHub 与本地整理记录](docs/GitHub与本地整理记录.md)
- [Mac 使用说明](操作指导/使用说明.md)
- [Windows 使用说明](操作指导/Windows使用说明.md)

## 本地目录

`main` 不包含平台实现源码和构建缓存。需要构建 Mac 时切换到 `macos`；需要构建 Windows 时切换到 `windows`。生成的 App、ZIP 和 `build/` 缓存只保留在对应平台本地，不提交到 Git。
