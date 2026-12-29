S-05 安装版原生界面证据，来自主验收目录 `本机验收/0.6.7-Mac构建39-strict/`。26 个文件按原字节复制，来源、长度与 SHA-256 见 [manifest.json](manifest.json)。未修改产品源码。时间均为 2026-12-28、UTC+8。

确认结论：混合 LF/CRLF 文本编辑后保存，选择“统一为 LF”，磁盘正确保存且界面显示已保存，但本地历史为 0 份；随后对同一已统一 LF 的文档普通保存，两次均创建手动历史。只将缺少历史快照认定为动态确认，行边标记基线仍仅静态发现，CRLF 选择未另作原生复现。

| 时间 / 文件 | 原始观察 |
| --- | --- |
| `mixed-newlines-before.txt` | 48 字节，`FIRST baseline\r\nSECOND baseline\nTHIRD baseline\r\n`，2 个 CRLF、1 个单独 LF |
| 23:04:33，`ui-open-mixed-result.json` | 打开脚本中途出现 `无效的索引。(-1719)`；原始脚本和错误输出未删除 |
| 23:05:08–23:05:21，`ui-mixed-current-result.json`、`ui-mixed-confirm-result.json` | 重新读取实际打开对话框及主窗状态，确认混合文件已打开 |
| 23:06:03，`ui-mixed-edit-save-result.json` | 编辑后保存，真实弹框显示“文件包含混合换行”，按钮为“统一为 LF”“统一为 CRLF”“取消” |
| 23:06:49，`ui-mixed-choose-lf-result.json`、`mixed-saved-lf.png` | 选择统一 LF，主窗显示“已保存”，编辑正文实际含 `STRICT a EDIT a MARKER`；主验收同时核对磁盘 LF 已正确写入、History 尚无文件 |
| 23:08:06，`ui-history-empty-result.json`、`mixed-history-empty.png` | 历史窗口原文为“暂无本地历史版本”“共 0 份本地快照” |
| 23:10:09 起，`ui-history-normal-control-result.json` | 普通保存已在脚本前段执行，后续因输入法候选窗成为窗口索引目标报 `无效的索引。(-1719)`；不得将整个脚本记为成功 |
| 23:10:52，`ui-after-history-close-result.json` | 原始窗口树含输入法候选按钮，编辑正文实际为 `STRICT a EDIT a MARKERNORMALCONTROL`；证明窗口索引与期望文本受到输入法状态影响 |
| 23:11:06，`ui-normal-save-history-result.json`、`mixed-history-normal-control.png` | 后续 ESC 取消未确认输入后普通保存，实际 `savedText` 为 baseline；历史面板有 23:10:10 与 23:11:06 两份“手动保存” |
| `History/*/index.json` 及两个 txt | 索引两项 `trigger` 均为 `manual`，创建时间分别为 `2026-12-28T15:10:10Z`、`2026-12-28T15:11:06Z`，正文分别为 81 与 46 字节 |
| `mixed-newlines-after-normal-control.txt` | 归档时的最终磁盘对照，46 字节 baseline，3 个 LF、无 CR；此文件不是混合保存后尚含标记时的中间磁盘快照 |

每组 `ui-*.js` 与 `ui-*-result.json` 均保留原脚本/原始工具返回，包括失败。脚本中的进程 ID 8485、本机路径和窗口索引仅适用于当时会话，不是可直接重放的通用测试程序。重新人工验证应先读取当前原生界面状态，再从新的混合换行副本执行保存并查看本地历史。

中文输入法影响、候选窗口及 ESC 取消未确认输入均为本次自动化状态，不判为应用输入或保存丢字。缺少历史的证据来自混合保存后的真实历史窗口及后续普通保存对照，不依赖自动化原本期望输入的标记。
