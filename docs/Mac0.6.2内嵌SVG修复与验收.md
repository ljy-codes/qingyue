# Mac 0.6.2 内嵌 SVG 修复与验收

日期：2026-12-02。版本：0.6.2 / Mac 构建 18。此轮只修复 Mac Markdown 内嵌 SVG 图表，跨平台质量分析继续暂停。

## 问题与实现

Markdown 文件在正文中使用 `<div class="flow-wrap">` 包裹 `<svg>` 流程图。旧渲染器只逐行处理 Markdown，把 HTML 行显示为正文、把 SVG 缩进行显示为代码，因此流程图不可阅读。

修复将独立 SVG 或只含 SVG 的 div 块识别为一个有完整源文映射的静态图形。先用 XML 白名单解析、规范属性并重新序列化，再交给 macOS 原生 SVG 解码器栅格化。Mac 13 原生解码器忽略的 `text-anchor` 和 M/L/H/V 路径的终点 marker 做静态展开；兼容导出文档中的小写 viewbox、markerwidth、refx。缺少页面 CSS 时为 diagram-boundary、diagram-note、diagram-call、diagram-arrow 提供可读默认配色。

SVG 块单独标识，不复用会在复制时删除 Mermaid 预览的类型。图文复制/HTML 导出内嵌 PNG，纯文本使用 title 作为替代说明。源文编辑和源文复制保持原始 SVG，不另存第二份文档。窗口宽度/分屏复用现有图片等比缩放与图表查看器。

## 边界

- 仅支持静态 SVG 的 svg/title/desc/defs/marker/g/path/rect/circle/ellipse/line/polyline/polygon/text/tspan 及白名单属性。
- 只接受本地 `url(#id)` marker；脚本、事件、外链、image/use/foreignObject、任意 CSS、DTD/ENTITY、处理指令不执行。少量安全内联呈现属性可以转换为 SVG 属性。
- 单图输入最多 256,000 字节、2,000 节点、32 层、最长边 4096、栅格 400 万像素；每篇最多 12 图、总栅格 1600 万像素。
- 代码围栏/四空格缩进保持字面代码；不支持、损坏或超限时显示提示并保留源码，不吞掉相邻正文。
- 当前支持有限 SVG 子集，不宣称通用 HTML/CSS 或完整 SVG 浏览器能力。

## 验证入口

```bash
bash 开发空间/scripts/test.sh
开发空间/build/tests/InlineSVGTests /绝对路径/本地样本.md
bash 开发空间/scripts/build.sh
bash 开发空间/scripts/check-artifact.sh
```

专项测试使用合成数据，覆盖箭头像素、文字/形状、默认配色、复制 PNG/alt、源文映射、前后正文、代码语义和异常样本。实际用户样本只在本机读取；不提交客户业务正文到 GitHub。

全量、构建、产物和本机窗口验证结果见本次提交及交付记录；外部 Apple Silicon 实机、Developer ID、公证不在此轮新增验收范围内。

## 2026-12-02 实测结果

- `scripts/test.sh` 全套退出码 0：TextFeatureTests 101、InlineSVGTests 81、ReadingDocumentTests 331、RichReadingTests 93、MarkdownBreakTests 58、UIWorkflowTests 96、LayoutParityTests 119 等全部通过。
- InlineSVGTests 对本机实际样本运行 83 项通过；2200×1000 栅格图已目视确认文字居中、流程框、连接线和箭头。
- `build.sh` / `check-artifact.sh` 通过，版本 0.6.2 / 构建 18，架构 x86_64 + arm64。
- `/Applications/轻阅.app` 已切换并启动；真实窗口的 cf.md 2.5 节显示图形，前后正文保留。已检查窗口宽度变化和切换阅读/分屏。
- 实际文档的 SHA256 修复前后均为 `0178d5e5e4f7ac97747137c11f15aa04571a42d35a12d36e4ab86ef7f20bb3d4`，未改写用户文档。
- Windows 源码、跨平台质量分析文档未在此轮继续修改。
