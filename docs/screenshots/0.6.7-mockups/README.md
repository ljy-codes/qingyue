# 轻阅 0.6.7 效果图（方案预览）

本目录是按总方案制作的 HTML/CSS 方案效果图，不是应用运行截图；用于确认主题、首页续读和设置预览的视觉方向。

注意：原方案（01–04）只把正文/预览框中间区域改为 `#3C3C3C`，外围保持经典近黑色；柔和方案（05–08）按用户反馈把外围抬亮到 `#2B2D31` / `#34363B`，与正文色差从 36 降到约 8。

- `01-home.png`：经典主题 + 深灰阅读底首页；主卡片显示“上次选择”，并显示“上次读到第 18 行”。
- `02-reading.png`：经典主题 + 深灰阅读底阅读页；正文区精确使用 `#3C3C3C`，并展示最后点击行的记录。
- `03-settings.png`：7 套主题卡片；选中「经典」；阅读/编辑预览改为迷你 Google Chrome 页面式。
- `04-preview-detail.png`：两个浏览器页面式预览框的放大细节（无蓝色装饰线）。
- `home.html` / `reading.html` / `settings.html` / `preview-detail.html` / `mock.css`：可重新渲染的源文件。

重新渲染示例：

```bash
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
  --headless=new --disable-gpu --hide-scrollbars \
  --force-device-scale-factor=2 --window-size=1500,950 \
  --screenshot="$PWD/docs/screenshots/0.6.7-mockups/01-home.png" \
  "file://$PWD/docs/screenshots/0.6.7-mockups/home.html"
```

## 柔和深灰外围（2026-12-07 修订，待确认）

- `05-soft-reading.png`：正文 `#3C3C3C`，侧栏 `#34363B`，窗口 `#2B2D31`。
- `06-soft-settings.png`：设置弹窗与主题卡片同步抬亮，正文/预览仍为 `#3C3C3C`。
- `07-soft-compare.png`：上为原方案（近黑外围），下为抬亮外围后的边界对比。
- `08-soft-home.png`：首页同色阶效果。

对应源文件：`home-soft.html`、`reading-soft.html`、`settings-soft.html`、`preview-detail-soft.html`、`mock-soft.css`。
