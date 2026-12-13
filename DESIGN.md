# 轻阅 Windows 界面规范

本轮采用 UI Atlas 的知识库与阅读布局规则，并沿用 .NET 10 / WPF 原生窗口、主题资源及文件服务。

## 页面与动作

- 持久导航：书房、文件、摘录与批注、当前文档、设置；窄窗口收起文字并保留辅助名称。
- 书房：自适应续读卡、线性进度、最近文件列表；标题、进度与继续按钮来自同一条续读记录。
- 文件：最近／固定／工作区共享列表，名称目录搜索、类型筛选、选择与滚动位置恢复；打开通过既有 OpenPathsAsync。
- 阅读：目录、查找、Aa 排版、更多与编辑；低频复制、导出、书签和专注归入更多。目录可通过同一按钮收起与展开。
- 上下文侧栏：单一选择器，一次显示一个真实页面，默认显示文档目录；可拖动调整宽度。
- 设置：阅读排版、主题、图标分组；单一阅读／JSON 预览；仅应用提交，取消返回。
- 编辑：保存为主要动作；编写工具按模式显示。编码与换行在宽窗口状态区或文件信息对话框中调整。

## 视觉与键盘

主标题 22–26 DIP、分组 15–16 DIP、控件 13 DIP，正文尊重用户设置。界面使用现有 7 套明暗主题、4 套原始图标及语义资源；实际按钮前景根据强调色选择对比度。默认、悬停、焦点、选中和禁用状态完整，焦点边框独立可见。

快速打开 Ctrl+Shift+P；文内查找 Ctrl+F；Markdown 链接 Ctrl+K。原生菜单访问键保留。窗口最小尺寸及初始尺寸跟随可用工作区，以真实 DIP 验证；布局使用设备像素取整。

## 状态边界

页面切换、文件筛选、主题预览、自动恢复和关闭回退不能改写最后明确阅读顺序。所有明确选择复用构建 3 的登记规则，不维护第二份页面历史。文件固定和移除仅调整元数据；移除记录不删除文档。

Markdown 图片、SVG 与 Mermaid 适配阅读栏；受支持图片可使用统一的独立原图查看窗口。图形配色来自内容，外围界面跟随主题。TXT 保留原换行、缩进和 Tab，预览不执行格式化。

## 参考

- [UI Atlas：知识库与资源导航](https://github.com/ljy-codes/ui-atlas/blob/main/recipes/knowledge-library.md)
- [LAY-03 资源库](https://github.com/ljy-codes/ui-atlas/blob/main/ideas/layout/searchable-library.md)
- [LAY-06 阅读详情](https://github.com/ljy-codes/ui-atlas/blob/main/ideas/layout/content-detail.md)
- [INT-03 命令搜索](https://github.com/ljy-codes/ui-atlas/blob/main/ideas/interaction/command-search.md)
- [VIS-01 语义配色](https://github.com/ljy-codes/ui-atlas/blob/main/ideas/visual/visual-palette.md)
- [VIS-02 密度](https://github.com/ljy-codes/ui-atlas/blob/main/ideas/visual/type-density.md)
- [VIS-04 操作层级](https://github.com/ljy-codes/ui-atlas/blob/main/ideas/visual/action-hierarchy.md)
