# 轻阅 main 契约维护约束

- main 只放设计/规格/参考数据/合成样本/验收证据，不放Mac或Windows实现工程。
- 新功能先在Mac设计、实现、测试和人工验收；Windows严格执行docs/windows，不自行改变用户可见行为或技术栈。
- 当前Mac基线0.6.2 build18；Windows已明确清空，不能把历史代码/历史Release写成当前已实现。
- 修改Windows契约先读docs/windows/README.md、技术方案、行为、渲染和测试门禁；不得只改一段旧说明造成多个权威版本冲突。
- 固定数据和样本变更要更新SHA256、规格修订和对应CASE。缺证据写NOT_RUN或HOLD，不用测试数量代替质量。
- 处理HOLD-CLOSE遵守用户“只有临时标签小×二次确认”的明确指令，不用审核意见擅自覆盖用户语义。
- 只有用户另行指派Windows实现任务才写Windows源码；本次是清空与规格，不是开始重写。
