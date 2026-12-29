本目录归档 2026-12-28 在 Intel macOS 13.7.8、提交 `7142a27` 上的隔离验收证据。未修改产品源码或已有产物。

在仓库根目录运行：

```sh
bash docs/verification/Mac0.6.7-build39-strict-safety-evidence-2026-12-28/reproduce.sh
```

脚本会编译原样产品源码与本目录探针，结果仅写入 `开发空间/build/strict-probes/safety/`。会生成约 50 MiB 的 UTF-16 测试文件；探针使用隔离偏好、工作目录和文档，不打开原生可见窗口，不修改系统剪贴板。完整编译命令见 `reproduce.sh`，首次原始编译脚本保留为 `run.sh`。其原始位置为 `开发空间/build/strict-probes/safety/run.sh`，该原始脚本不能直接从归档目录运行；重跑请使用 `reproduce.sh`。

| 文件 | 作用 |
| --- | --- |
| `StrictSafetyProbe.initial.swift`、`probe.initial.txt` | 首次三项动态确认的完整源码及未删改输出 |
| `StrictSafetyProbe.swift`、`probe.expanded.txt` | 补测 HTML 数据路径、源码保存、PDF 的完整源码及未删改输出 |
| `TailCodecProbe.initial.swift`、`tail-codec.initial.txt` | 首次编码/混合换行观察的完整源码及未删改输出 |
| `TailCodecProbe.swift`、`tail-codec.expanded.txt` | 4,102 字节 UTF-16 LE/BE 最小输入，以及 52,494,338 字节默认尾部预算的复测 |
| `PDFInspect.swift`、`pdf-inspect.txt` | 独立读取导出 PDF 的页数及 PDFKit 原始抽取结果 |
| `race-export.html` | 在陈旧缓存状态下，通过实际 HTML 序列化器生成的文件，含 ORIGINAL |
| `race-export.pdf` | 同状态下，实际 `ReaderWindow.exportPDFData()` 生成的文件 |
| `race-saved.md` | 同状态下，实际 `ReaderWindow.saveCurrent(chosenDestination:)` 保存的源文，含 MODIFIED |
| [`native-mixed-history/`](native-mixed-history/README.md) | S-05 安装版原生界面的完整脚本、原始结果、混合换行原件、0 份与 2 份历史截图、对照历史文件及归档哈希；保留自动化错误并说明输入法影响 |

`StrictSafetyProbe` 使用 `ReaderWindow.selectTab`、`toggleReading`、`textDidChange`、`refreshWritingStatsPanel`、`renderReading`、`saveCurrent`、`exportPDFData` 等实际方法。为稳定重现异步竞争，探针先用信号量暂停既有 `renderQueue`，在源文编辑后才释放；产品源码没有加钩子或改条件。HTML 补测调用 `preparedReading` 使用的 `renderReading` 缓存选择路径，再直接执行 `ReadingShare.exportHTML`；未运行会显示进度窗口和保存对话框的完整菜单动作，也未写入系统剪贴板。

PDFKit 抽取结果中没有直接命中 ORIGINAL / MODIFIED 的正序字符串，不能据此声称 PDF 缺少标题或使用旧缓存。独立原始抽取结果含 `DEIFIDOM`（MODIFIED 逆序），说明此 PDF 的文字输入来自修改后的源文；逐行抽取逆序的视觉影响由渲染专项另行核验。

`reproduce.sh` 仅重跑 S-01 至 S-04 的隔离探针。S-05 由主验收通过安装版文件菜单、真实混合换行确认框和本地历史面板验证；归档内 JXA 脚本包含当时的进程 ID、窗口状态和本机绝对路径，只作为原始操作证据，不能不经读取当前界面直接重放。混合保存缺少历史已动态确认；行边标记基线仍仅静态发现。原生输入法候选窗、未确认输入与脚本索引错误均按自动化状态记录，不作为产品缺陷。
