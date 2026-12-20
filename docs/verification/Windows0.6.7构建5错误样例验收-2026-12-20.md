# Windows 构建 5：`错误样例.md` 验收

样本：仓库根目录 `错误样例.md`，UTF-8，9,666 个字符，包含引用、链接、13 个标题、81 个列表项、2 个 Markdown 表格、代码片段、长表格和阶段说明。

在 Windows Core/Markdown 同一套代码上执行了以下检查：

- `ReadingModel.Build(..., TextKind.Markdown)` 完成，无异常；得到 111 个块：13 个标题、2 个引用、6 个分隔线、7 个段落、81 个列表项、2 个表格；
- 所有块的源范围合法，`bad-ranges=0`；
- 源偏移 → 显示偏移 → 源偏移抽样映射完成，`mapping=ok`；
- `TextServices.Format(..., TextKind.Markdown)` 完成，输出 9,666 字符，重复格式化结果一致（`idempotent=true`），没有改写复杂区块；
- 表格解析和 Markdown 结构解析均未把链接、代码片段或长表格误报为错误。

上述是 Windows 代码的无头核心验证。WPF 原生窗口、滚动、图片/字体实际渲染和安装后 EXE 操作仍需在远程 Windows 交互桌面执行；本次尝试连接登记的 `192.168.1.103` 时主机未响应（SSH/ICMP 超时），因此没有把这些项目标记为通过。
