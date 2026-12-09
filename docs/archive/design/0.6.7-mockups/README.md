# 轻阅 0.6.7 设计历史（已确认）

本目录保留最终确认的柔和深灰外围方案及可复现 HTML/CSS 源文件。它们是方案效果图，不是当前原生运行图。实际当前界面见 docs 文档导航和构建 31 验收。

- `05-soft-reading.png`：深灰正文与抬亮外围。
- `06-soft-settings.png`：7 主题与浏览器式预览方向。
- `07-soft-compare.png`：近黑与抬亮外围对比。
- `08-soft-home.png`：首页同色阶方向。

已作废的 01–04 图和旧 HTML/CSS 从当前目录精简，原件保留在 [整理前的 Git 提交](https://github.com/ljy-codes/qingyue/tree/cc49f6aac604b3947fee2dd9ceca358b9f9c5048/docs/screenshots/0.6.7-mockups)。模拟文件名仅用于设计示意。

复现示例（项目根目录执行）：

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars \
  --force-device-scale-factor=2 --window-size=1500,950 \
  --screenshot="$PWD/docs/archive/design/0.6.7-mockups/05-soft-reading.png" \
  "file://$PWD/docs/archive/design/0.6.7-mockups/reading-soft.html"
```
