Mac 0.6.7 build39 正式参数隔离编译验收，2026-12-28。

结果：Intel 与 Apple Silicon 两个架构均成功编译，均为退出码 0、0 警告、0 错误；合并的通用二进制包含 `x86_64 arm64`，两个切片的最低系统均为 macOS 13.0、SDK 均为 13.3。产品源码和既有主程序的编译前后 SHA-256 均保持一致。本次仅验收、未修复产品。

| 架构 | 正式编译参数 | 用时 | 退出码 | 警告 / 错误 |
| --- | --- | ---: | ---: | ---: |
| x86_64 | `-O -whole-module-optimization -target x86_64-apple-macosx13.0` | 205.004 秒 | 0 | 0 / 0 |
| arm64 | `-O -whole-module-optimization -target arm64-apple-macosx13.0` | 179.261 秒 | 0 | 0 / 0 |

基线为分支 `mac`、提交 `7142a2759683a033408c0b28822d76196844ce6a`。环境为 Intel macOS 13.7.8（22H730）、Apple Swift 5.8.1、当前 SDK `/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk`（13.3）。顺序编译，开始于 23:02:41，编译及初次检查结束于 23:09:06（UTC+8）。

与 `开发空间/scripts/build.sh` 的 `build_reader_arch` 保持一致：使用全部 56 个 `Sources/*.swift`（包含 `main.swift`），链接 AppKit 与 CoreFoundation，两个架构分别使用隔离 module cache。没有执行原 `build.sh`，没有覆盖其 `build/LightReader` 或交付目录，没有签名、打包或启动本次编译产物；Apple Silicon 的结果为交叉编译验证，未声称在 ARM 硬件运行通过。

独立产物保存在 `本机验收/0.6.7-Mac构建39-strict/release-compile/`：

| 文件 | SHA-256 |
| --- | --- |
| `LightReader.x86_64` | `408b7aeaa5d898129b624c0943a64331d37eb0b6da20a53b0dfdb91fac33041c` |
| `LightReader.arm64` | `379f4a98852ccf751465d09e7b434de93025ef4ad82eb0bfa42b46878966b552` |
| `LightReader.universal`（7,791,902 字节） | `54a55eede764cdadbe3dd5a633b0dede98f8a54a2475701ebccf6e31e24cb258` |

通用二进制检查：`lipo -create`、`lipo -info`、`file`、两个架构各自的 `otool -l` 均退出 0。`LC_BUILD_VERSION` 的 `platform=1`、`minos=13.0`、`sdk=13.3` 对两个架构均成立。初次 `lipo -verify_arch` 因验收脚本把输入文件放在可变长架构列表之后而退出 1，属验收命令参数错误；已用 `lipo <universal路径> -verify_arch x86_64 arm64` 补验并退出 0，原始失败及补验输出完整保留，不计为产品缺陷。

原始记录包含展开的完整编译命令、编译器输出、退出码、Mach-O 检查和保护哈希：

- [Intel 原始编译日志](Mac0.6.7-build39-strict-release-compile-x86_64-2026-12-28.txt)
- [Apple Silicon 原始编译日志](Mac0.6.7-build39-strict-release-compile-arm64-2026-12-28.txt)
- [总日志及原始 Mach-O 输出](Mac0.6.7-build39-strict-release-compile-2026-12-28.txt)
- [结构化结果、完整命令、产物与保护哈希](Mac0.6.7-build39-strict-release-compile-2026-12-28.json)

原始执行脚本为本机验收目录下的 `run-release-compile.py`，保留了当时的命令。此次只证明正式优化参数下双架构编译与通用目标结构正确，功能问题仍按安全、渲染及主验收报告记录。
