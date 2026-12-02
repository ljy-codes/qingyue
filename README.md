# 轻阅 Windows — 已清空，等待按规格重写

2026-12-02，按用户明确要求清空本分支全部旧实现。当前只有本 README、AGENTS.md 和 .gitignore；没有 Windows 源码、测试实现、资源、安装器或构建脚本，不能构建、安装或宣称功能已实现。

唯一执行入口：[main / Windows 重写执行规格](https://github.com/ljy-codes/qingyue/blob/main/docs/windows/README.md)。新功能先在 Mac 验收，再由 main 冻结；Windows 必须执行冻结规格，不能自主改产品行为、技术栈、资源上限或验收规则。

旧实现的最后提交为 `ec26a0973134eafaea5f5e714f0770690106f8dd`（源码版本 0.19.0 / 构建 3），可从 Git 历史追溯。清空使用正常后续提交，不重写历史。旧 Windows Release 是历史产品，不代表本分支现状。

后续预留版本 0.21.0 / 构建 1；只是规划，尚无应用或发布包。历史 Windows 分支代码不得整批恢复后冒充重写成果。
