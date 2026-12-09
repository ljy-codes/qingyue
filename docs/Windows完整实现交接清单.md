# Windows 实现对齐入口

唯一执行依据为 [Windows 对齐合同 WIN-REWRITE-3](windows/README.md)。当前 Windows 已有提交 `2612b1dacb98aabc629a5c313ee86d0fd63701ed` 及 0.6.6 Release，不能再按“分支当前已清空”描述现状。已有发布不表示本修订已经执行或通过。

依次读取 [技术方案](windows/技术栈与工程方案.md)、[功能行为](windows/功能行为契约.md)、[界面与渲染](windows/界面与渲染契约.md)、[测试与发布门禁](windows/测试与发布门禁.md)、[固定参考](windows/reference/baseline.json) 和 [验收状态](windows/验收状态.json)。

本轮仅把 Mac 0.6.7 / 构建 31 的已确认行为冻结为合同：显式选择续读、缺失/重建初始化、预览随主题、TXT 字面与只读预览、Tab 两列；Windows 新合同证据为 NOT_RUN。只有用户另行指派实现或发布，才修改 Windows 源码或发布物。

[2026-12-02 分支清空记录](windows/分支清空记录.md) 保留为历史，不能覆盖当前分支事实。
