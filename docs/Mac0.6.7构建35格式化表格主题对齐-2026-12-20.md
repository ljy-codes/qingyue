# Mac 0.6.7 构建 35：格式化、表格与主题对齐

本构建在 0.6.7 构建 32 的页面基础上补齐格式化与编辑行为：

- TXT 多级数字标题识别、章节间距、续号和层级编辑；
- Markdown 表格网格编辑、显示宽度对齐、TSV 粘贴和单元格 `<br>`；
- Markdown/JSON/XML 格式化选项与只读预览保护；
- 经典主题冻结及六套明暗配色，设置预览随主题刷新。

验证：`bash 开发空间/scripts/test.sh` 全量通过；`bash 开发空间/scripts/build.sh` 构建 universal 产物；`bash 开发空间/scripts/check-artifact.sh` 通过，产物为 macOS 13+ 的 x86_64 + arm64 应用。
