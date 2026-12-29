# Mac 0.6.7 构建 39 严格交付包核对

日期：2026-12-28。本次只做验收和记录；未修改已安装应用、交付目录、ZIP、产品源码或既有测试。

## 结论

本项通过。已安装应用、交付目录应用、ZIP 解压应用的全部 14 个常规文件内容一致；交付目录和 ZIP 解压目录的全部 16 个常规文件内容一致。没有缺失、多余或 SHA-256 不同的业务文件，文件权限位也一致。

| 比较对象 | 文件数 | 总字节 | 不同项 |
| --- | ---: | ---: | ---: |
| `/Applications/轻阅.app` 与交付目录内 `轻阅.app` | 各 14 | 各 9,893,113 | 0 |
| `/Applications/轻阅.app` 与 ZIP 解压内 `轻阅.app` | 各 14 | 各 9,893,113 | 0 |
| 交付目录与 ZIP 解压目录（含包外说明、包内校验清单） | 各 16 | 各 9,919,524 | 0 |

应用比较覆盖二进制、Info.plist、CodeResources、图标、8 个图标主题资源、内置示例和内置使用说明，未仅抽样比较可执行文件。

## ZIP 和签名

- 交付 ZIP：`交付产品/轻阅-macOS-0.6.7-交付.zip`，4,983,744 字节。
- ZIP SHA-256：`bf54d13df75b9c4d3acb931da47df4783b4d41f59b9513773339b0dd57461b25`，与顶层清单一致。
- `zipfile.testzip()` 检查全部条目，返回 `None`，未发现 CRC/解压错误。
- 使用本机 `/usr/bin/ditto -x -k` 解压到独立验收目录：`本机验收/0.6.7-Mac构建39-strict/zip-audit/extracted`。
- ZIP 原始条目 53 个：16 个业务常规文件、22 个 `__MACOSX` AppleDouble 元数据条目和 15 个目录。`ditto` 还原后业务目录内恰为 16 个常规文件。
- 三份应用分别执行 `/usr/bin/codesign --verify --deep --strict --verbose=4`，退出码全部为 0，均返回 `valid on disk` 和 `satisfies its Designated Requirement`。
- 三份应用的 CDHash 全部为 `6cbbc6d3f68c68bc82653125629c5ba8f2df2960`，标识符均为 `local.xiaoyu.LightReader`。
- 签名类型为 `adhoc`，`TeamIdentifier=not set`；这里确认的是当前签名和封存资源完整性，不代表 Developer ID 或公证验证。

## 使用说明和版本说明

源文 `操作指导/使用说明.md`、交付包外说明、交付应用内置说明、安装版内置说明、ZIP 包外说明和 ZIP 应用内置说明的 6 份文件均为 26,019 字节，SHA-256 全部为：

`2e18b0439b028c8b41e0a61daa3fadedd7ea7f74af52b0c72076d992e7255d8b`

顶层 `交付产品/README.md` 明确写明 `0.6.7 / Mac 构建 39`、universal（Intel + Apple Silicon）及 macOS 13+，与本次被验收包一致。没有发现资源或说明不同步。

## 本次补充的验收覆盖

现有 `开发空间/scripts/check-artifact.sh:78` 会校验交付目录应用签名，`:79` 校验短文件清单；`:94` 开始解压 ZIP 后只检查应用存在、Info.plist 中版本/构建号/名称/版本标记，没有逐文件比较 ZIP 与交付目录，也没有重新校验 ZIP 中应用的签名。本次独立补做这两项，结果均通过；此处作为覆盖说明，不计为交付缺陷。

完整路径、每份应用全部常规文件 SHA-256、模式位、比较空差异、ZIP 条目和三份签名命令的原始返回保存在同目录 `Mac0.6.7-build39-strict-package-2026-12-28.json`。
