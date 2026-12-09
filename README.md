# 轻阅 Qingyue

本地文本阅读与编辑工具。`mac` 负责 Mac 实现与验收，`main` 固定功能、技术、参考资源和验收合同，`windows` 负责 Windows 实现。

- Mac 当前参考：**0.6.7 / 构建 31**，提交 `1eda754a54ec3eb609269e55808fc375b2245629`。[发行合同](docs/releases/0.6.7-macos.md) · [Mac Release 目标入口](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.7-macos)。
- Windows 已有实现：`2612b1dacb98aabc629a5c313ee86d0fd63701ed`，已有 [0.6.6 Release](https://github.com/ljy-codes/qingyue/releases/tag/v0.6.6-windows)。本轮没有重建、替换或验收 Windows 发布物。
- 当前合同修订：**WIN-REWRITE-3**。新增及受影响的 Windows 合同验证为 **NOT_RUN**，不得将 Mac 通过结果或既有 Windows Release 当作本修订已通过。

## 分支职责

| 分支 | 内容 |
|---|---|
| main | 功能/技术合同、合成样本、固定参考数据、验收状态与发布记录 |
| mac | Swift/AppKit 实现、测试、构建与 Mac 交付 |
| windows | C#/.NET/WPF 实现、测试与 Windows 交付；与本修订的对齐需独立证据 |

[Windows 唯一执行合同](docs/windows/README.md) · [功能状态](docs/功能对照表.md) · [跨平台规则](docs/跨平台版本与功能对齐规则.md) · [历史清空记录](docs/windows/分支清空记录.md)

## 当前冻结行为

- 七套主题保持不变；经典深色正文 `#3C3C3C`、窗口 `#2B2D31`、侧栏 `#34363B`。首页、阅读和设置预览均随当前主题与深浅外观。
- 首页按最后明确打开或切换的文档续读；固定只影响阅读清单排序。自动恢复、回退、位置保存、返回首页和退出不刷新最后选择时间。
- TXT/编辑模式记录精确源文位置；Markdown 阅读按源码块起点。缺失文件静默跳过并清零，文件身份变化同时使旧阅读清单和会话位置失效。
- TXT 预览保持与编辑区相同字号、等宽、零额外行/段距及全宽；预览不能执行格式化。普通 Tab 输入两空格，真实 Tab 按两列制表位显示，Markdown 解析语义及表格导航保留。
- 所有小关闭入口对未命名有实际内容的脏文档统一确认“丢弃临时文档 / 取消”；取消保留全部状态并停止批量关闭。窗口关闭和退出同步保存允许恢复的草稿，正式文件不删除。

技术栈继续固定 **C#14 / .NET10 / WPF**，其工具版本、模块、数据安全和发布门禁见执行合同。文档、代码存在、自动化通过、人工通过和发布通过分别记录，不能互相替代。
