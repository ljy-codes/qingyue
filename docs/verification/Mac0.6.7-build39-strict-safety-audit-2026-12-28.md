Mac 0.6.7 build39 安全与工作流严格审查记录，2026-12-28。基线为分支 `mac`、提交 `7142a27`，审查构建 36–39 的差异，重点覆盖文件保存、超大文件尾部只读、关闭安全、历史恢复、写作统计与异步阅读切换。环境为 Intel macOS 13.7.8。遵从“发现问题不要先修复”，未修改产品源码或已有发布产物。

本专项有 5 项动态确认的问题：1 项 P1，4 项 P2。S-05 的缺少手动保存历史已由主验收通过安装版原生界面确认，行边标记基线遗漏仍仅为静态发现。既有全套测试由并行验收执行，本专项没有重复运行全套，也未抢占原生 UI；S-05 归档主验收提供的原生证据。所有探针、编译脚本、原始输出及实际导出文件归档于 [完整证据目录](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/README.md)，其中 `reproduce.sh` 可从产品原样源码重跑隔离探针，原生界面证据另有操作记录。

| 编号 | 级别 | 结论 | 影响 |
| --- | --- | --- | --- |
| S-01 | P1 | 动态确认 | 旧异步 Markdown 排版结果覆盖新正文缓存，阅读显示旧文；HTML 数据路径亦输出旧文 |
| S-02 | P2 | 动态确认 | 超过 30 万 UTF-16 单元的文档删到阈值以内，会把现有正文计为今日新增写作 |
| S-03 | P2 | 动态确认 | Markdown 阅读态选中字数使用源文坐标，4 个中文字误报为 1 字 |
| S-04 | P2 | 动态确认 | 合法 UTF-16 LE/BE 文本在指定编码尾部读取时仍被错误拒绝为二进制 |
| S-05 | P2 | 原生 UI 动态确认 | 混合换行选择统一后保存成功，却没有创建手动历史快照；行边标记基线仍仅静态发现 |

1. **S-01 — 异步旧排版结果会重新进入当前文档缓存（P1，build39 引入）。**

   位置：`开发空间/Sources/ReaderWindow.swift:2156` 开始异步构建；`:2184` 回调只检查全局 generation 与当前 tab，`:2185` 直接安装旧结果。切回编辑在 `:1938–1944`，编辑内容变更在 `:1442–1455`，二者仅释放排版缓存，没有推进 `presentationGeneration`。缓存 key（`:2151`）不含正文或正文版本。`git blame` 确认本次异步路径出自 `7142a27`。

   最小复现：构造大于 24,000 UTF-16 单元的 Markdown，如 `# ORIGINAL\n\n` 加 4,100 次 `正文内容。\n\n`（本次 28,712 单元）；开始阅读排版、仍在“正在排版”时切换编辑，将 ORIGINAL 改成 MODIFIED；等最初排版任务结束，再进入阅读。探针用队列前置的信号量确定性放大这个正常竞争窗口，未修改任何产品逻辑。

   实测：编辑后源文含 MODIFIED 且缓存为空，旧任务完成后即使当前已是编辑态，缓存又含 ORIGINAL、不含 MODIFIED；再次阅读仍显示 ORIGINAL，源文仍是 MODIFIED。继续调用 `renderReading` 再将所选缓存交给实际 `ReadingShare.exportHTML`，生成 HTML 也含 ORIGINAL、不含 MODIFIED。完整 HTML 菜单会显示进度窗/保存面板，本专项未运行该完整 UI 动作；静态调用链 `ReaderWindow+DiagramsAndExport.swift:226–247,265–276` 证实它选择的正是这份缓存。复制全文亦使用同一 preparedReading 输入，但未写系统剪贴板做端到端确认。

   保存边界：实际调用 `reader.saveCurrent(chosenDestination:)`，落盘 Markdown 与 MODIFIED 新源文逐字相等，本次没有证明源文保存丢失。实际 `exportPDFData()` 重新从源文构建，独立 PDFKit 抽取出现 `DEIFIDOM`（MODIFIED 逆序），没有把该问题扩大为 PDF 使用旧缓存。渲染专项随后用本探针 PDF 与安装版实际文件菜单导出的 PDF，均确认字形上下翻转；独立 PDF 缺陷与安装版端到端截图见[渲染报告](Mac0.6.7-build39-strict-render-audit-2026-12-28.md)及[实际导出第 1 页](Mac0.6.7-build39-strict-render-evidence-2026-12-28/native-export-01.png)，由渲染报告统一计数。

   原始证据：[首次输出](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.initial.txt)、[扩展输出](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.expanded.txt)、[错误 HTML](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/race-export.html)、[正确保存的新源文](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/race-saved.md)。关键原始输出：

   ```text
   RACE afterEdit reading=false, generation=2, sourceHasModified=true, cacheEmpty=true
   RACE lateCompletion cacheHasOriginal=true, cacheHasModified=false, reading=false
   RACE reopenReading previewHasOriginal=true, previewHasModified=false, sourceHasModified=true
   RACE htmlDataPath hasOriginal=true, hasModified=false, sourceHasModified=true
   RACE sourceSave result=true, hasOriginal=false, hasModified=true, exact=true
   ```

2. **S-02 — 只删除字符也会凭空增加 30 万今日写作字数（P2，build39 新增统计路径）。**

   位置：`开发空间/Sources/ReaderWindow.swift:43` 对超过 300,000 UTF-16 单元的初始文档把 `lastTrackedWordCount` 设为 0；`:1447–1452` 文档缩小到阈值内后，用完整新字数减去 0，全部计入 `WritingStatsStore`。该统计保存在偏好中，影响今日累计和目标完成状态。

   最小复现：打开 300,001 个“中”的普通文本，仅删除 1 字，正文剩 300,000 字；不执行插入。探针直接通过真实 `textDidChange` 更新路径触发，隔离偏好初始今日字数为 0。预期今日新增仍为 0，实际变为 300,000。

   原始证据：[扩展输出](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.expanded.txt)。关键输出：

   ```text
   DAILY initialLength=300001, initialLastTracked=0, todayBefore=0
   DAILY afterDeleteLength=300000, todayAfter=300000, delta=300000, expectedDelta=0
   ```

3. **S-03 — 阅读态选中字数没有转换显示坐标（P2，build39 新增统计面板）。**

   位置：`开发空间/Sources/ReaderWindow+WritingAndHistory.swift:170–175`，统计阅读态源文，却直接把 `displayedTextView.selectedRange()` 用来切源文。Markdown 链接、标记被隐藏后，显示字符偏移与源文不一致。

   最小复现：打开 `[甲](https://example.org/this/is/a/very/long/link)\n\n乙丙丁戊\n`，在阅读态选中“乙丙丁戊”，查看写作统计面板。实际显示文本是 `甲\n乙丙丁戊\n`，选区 `{2,4}`；代码切到的源文却是 `](ht`。真实面板刷新结果是“选区 1 字”，预期可见选中的 4 个中文字应计为 4 字。

   原始证据：[扩展输出](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/probe.expanded.txt)。

   ```text
   SELECTION display="甲\n乙丙丁戊\n", selected={2, 4}, visibleSelected=乙丙丁戊, expectedWords=4
   SELECTION rawSliceAtDisplayRange="](ht", panel=全文 14 字  ·  选区 1 字  ·  预计阅读 1 分钟
   ```

4. **S-04 — 指定 UTF-16 的合法尾部文本也被原始 0 字节检查拒绝（P2，build36 引入）。**

   位置：`开发空间/Sources/TextFile.swift:314` 在使用指定编码解码前，直接拒绝任何含 0 字节的原始切片；指定编码直到 `:325–326` 才处理。UTF-16 中 ASCII 字符和普通换行本来就含 0 字节。此拒绝发生在切行和续字节对齐之前。文档 `操作指导/使用说明.md:150` 并列声明大文件尾部浏览与 UTF-16 LE/BE 支持，未说明尾部只支持单字节/UTF-8 编码。

   最小隔离输入：`A\n` 重复 1,025 次，分别编码为带 BOM 的 UTF-16 LE 和 BE，共 4,102 字节；调用 `TextFile.openTail(url,maxBytes:4096,codec:.utf16LE/.utf16BE)`。完整打开对两者都逐字正确，尾部打开都报“包含二进制内容，或使用尚不支持的编码”，即使明确指定编码亦失败。起始 offset 为 6，是偶数字节，切片从完整字符 `A` 开始，排除了恰好切到 UTF-16 代码单元中间的原因。

   同时构造了 52,494,338 字节 UTF-16 LE 日志，超过 50 MiB，使用生产默认 8 MiB 尾部预算和显式 UTF-16 LE，同样失败；起始 offset 仍为偶数。输入由源码生成，不依赖外部文件。

   原始证据：[编码扩展输出](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/tail-codec.expanded.txt)。

   ```text
   MINIMUM utf16LE bytes=4102, startOffset=6, alignedUTF16=true, slicePrefix=41 00 0A 00 41 00 0A 00, fullOpenExact=true
   MINIMUM utf16LE explicitTail=failure error=此文件包含二进制内容，或使用尚不支持的编码。请选择文本文件，或手动指定编码重新打开。
   MINIMUM utf16BE bytes=4102, startOffset=6, alignedUTF16=true, slicePrefix=00 41 00 0A 00 41 00 0A, fullOpenExact=true
   MINIMUM utf16BE explicitTail=failure error=此文件包含二进制内容，或使用尚不支持的编码。请选择文本文件，或手动指定编码重新打开。
   PRODUCTION utf16LE bytes=52494338, exceedsMaximum=true, defaultTailBytes=8388608, alignedUTF16=true
   PRODUCTION utf16LE explicitDefaultTail=failure error=此文件包含二进制内容，或使用尚不支持的编码。请选择文本文件，或手动指定编码重新打开。
   ```

5. **S-05 — 混合换行统一后保存成功，却没有创建手动历史快照（P2，原生 UI 动态确认）。**

   位置：`开发空间/Sources/ReaderWindow.swift:1307–1308` 的普通保存成功路径更新 `tab.savedText`、执行 `updateChangeMarks()`、记录 `manual` 本地历史；`:1316–1323` 捕获混合换行、用户选择 LF/CRLF 后，内层成功路径没有这三步。build39 的 `CHANGELOG.md:8` 明确声明手动保存会留本地历史。

   最小操作与原生结果：打开 [48 字节混合换行样例](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/mixed-newlines-before.txt)（2 个 CRLF、1 个单独 LF），编辑正文后从实际文件菜单保存，在“文件包含混合换行”弹框选择“统一为 LF”。主验收核对磁盘已正确写入 LF，界面显示“已保存”；立即打开本地历史，实际显示“暂无本地历史版本”“共 0 份本地快照”，当时隔离支持目录没有 History 文件。此处只确认缺少历史快照，没有声称保存正文失败。

   普通保存对照：对同一文件后续已统一 LF 的内容执行两次普通保存，历史面板出现 23:10:10、23:11:06 两份“手动保存”；隔离 `support/History` 产生两个正文 txt 和 `index.json`，索引的 `trigger` 均为 `manual`。同一个已启用历史的环境中，差异与混合换行成功分支遗漏 `recordLocalHistory` 一致。

   自动化边界：原始脚本通过 `keystroke` 输入时受到中文输入法影响，实际正文标记为 `STRICT a EDIT a MARKER`；第一次普通保存已执行，但后续读取窗口因候选窗成为窗口索引目标而报 `无效的索引。(-1719)`。之后 ESC 取消未确认输入，第二次普通保存的实际内容为 baseline。原始失败脚本、错误输出、后续候选窗口树及最终成功结果全部保留；这些自动化输入/窗口状态不判为应用缺陷，也不依据期望输入文字推断保存丢字。行边标记基线的遗漏仍仅由源码确认，未提升为已完成的 UI 验证；“统一为 CRLF”未单独走原生复现。

   证据：[原生归档说明与时间线](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/README.md)、[混合保存后 0 份历史](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/mixed-history-empty.png)、[普通保存两份历史](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/mixed-history-normal-control.png)、[普通保存成功原始输出](Mac0.6.7-build39-strict-safety-evidence-2026-12-28/native-mixed-history/ui-normal-save-history-result.json)。

其他观察与未成立项：

- 无 BOM 的 Big5 样例自动识别为 GB18030，出现乱码；显式指定 Big5 完全正确。两种编码的字节可同时合法，自动判断具有歧义；现有文档只承诺编码读写，未找到自动识别对所有此类输入准确的契约。因此仅归档观察，不作为确认缺陷或验收阻断项。
- 尾部混合换行片段直接保存会得到 `mixedLineEndings`，上层保存 UI 有明确 LF/CRLF 选择处理；这条底层拒绝本身不判 bug，S-05 针对的是成功分支后续遗漏。
- 历史恢复回调有源路径检查、只读保护，并通过可撤销编辑路径恢复；关闭流程可见模态/恢复中保护与持久化失败留存逻辑。本专项没有找出可证实的原文误覆盖或关闭丢失复现，亦不把静态阅读等同于这些工作流全部通过。
- 现有 build39 测试覆盖统计计算器/存储、历史记录去重/载入/差异、样式与章节等正常路径，未覆盖本次阈值跨越、渲染坐标统计及异步退出阅读后再编辑。build36 尾部回归样例为 UTF-8 日志，不能证明多字节编码尾部兼容。

本次所有确认项均只记录，未提交修复。产品源码无改动，新增内容仅为验收文档与证据归档。
