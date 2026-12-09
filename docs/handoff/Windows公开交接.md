# Windows 公开交接

日期：2026-12-09。本页汇总公共仓库事实与跨平台核对入口。

## 公开基线

| 项目 | 入口与状态 |
|---|---|
| 公共契约 | [`main/docs/windows/README.md`](https://github.com/ljy-codes/qingyue/blob/main/docs/windows/README.md) |
| Windows 实现 | [`windows` 分支](https://github.com/ljy-codes/qingyue/tree/windows)，已知公开提交 `2612b1d` |
| Windows 已发布基线 | [0.6.6 / Windows 构建 1](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.6-windows) |
| Mac 参考 | [`mac` 分支](https://github.com/ljy-codes/qingyue/tree/mac)，0.6.7 / 构建 31；[发布入口](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos) |

本轮 Mac 0.6.7 准备发布，最终候选的 45 套全量回归待核验。Windows 本轮未执行构建、自动回归、安装或 GUI 验收，不能继承 Mac 的测试结果。

## 后续核对范围

以[功能对照表](../功能对照表.md)和[跨平台规则](../跨平台版本与功能对齐规则.md)逐项比较现有 Windows 实现，明确“已有且核验”“待补齐”“未核验”的状态。重点核对 Mac 0.6.7 的以下行为：

- 经典中性深灰、7 套主题及首页和设置预览的深浅一致性。
- 最后明确选择的续读排序，点击/滚动源锚点、退出同步、缺失文件静默和同路径重建。
- TXT 字面预览、等宽同字号、空白/UTF-16 位置保留及预览只读保护。
- 两列 Tab 的编辑与显示；显式整理和导出的范围；Markdown 列表/表格的语法边界。
- 已冻结的关闭、取消、草稿保存与正式文件保留契约。

执行方法与证据标准以 [Windows 分支 README](https://github.com/ljy-codes/qingyue/blob/windows/README.md)和主契约为准。每个平台应记录实际源码提交、构建版本、测试结果及原生桌面验收；未执行项保持未核验状态。

Mac 本轮各阶段记录与最终入口见[文档导航](../README.md)。
