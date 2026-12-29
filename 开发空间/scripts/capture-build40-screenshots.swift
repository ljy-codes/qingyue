import AppKit
import Foundation
import PDFKit

/// Renders deterministic, high-DPI (2x) native AppKit screenshots for Mac 0.6.8 (Build 40)
/// covering all new features and Build 39 strict-audit fixes.
@main
struct Build40ScreenshotCapturer {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let fm = FileManager.default
        let outputDir: URL = {
            if CommandLine.arguments.count > 1 {
                return URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            }
            return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("docs/screenshots/0.6.8-build40", isDirectory: true)
        }()
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let tempRoot = fm.temporaryDirectory.appendingPathComponent("qingyue-b40-shots-\(UUID().uuidString)", isDirectory: true)
        let workspaceDir = tempRoot.appendingPathComponent("Build40示例", isDirectory: true)
        let supportDir = tempRoot.appendingPathComponent("Support", isDirectory: true)
        try fm.createDirectory(at: workspaceDir, withIntermediateDirectories: true)
        let defaults = ReaderDefaults.make(supportDirectory: supportDir)
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defaults.set("classic", forKey: "readerThemeID")
        defaults.set(true, forKey: "documentSidebarVisible")
        defaults.set(true, forKey: "documentSidebarOutline")
        defaults.set(15.0, forKey: "fontSize")
        defaults.set(680.0, forKey: "readingWidth")
        defaults.set(true, forKey: "autoHeadingStyling")
        defaults.set(true, forKey: "showInsertionCursor")
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            ReaderDefaults.removeIsolatedDomain(for: supportDir)
            try? fm.removeItem(at: tempRoot)
        }

        // Sample 1: Rich Markdown showcasing curated inline colors, bold, table, Mermaid, and code block
        let mdURL = workspaceDir.appendingPathComponent("轻阅0.6.8功能演进.md")
        let mdContent = """
        # 轻阅 0.6.8 · 排版、样式与搜索升级

        支持对 Markdown 选中文本一键 **加粗**（`⌘⌥B`）以及通过紧凑常用色板着色：
        <span style="color:#C0392B">**砖红重点提示**</span>、
        <span style="color:#C86D18">琥珀橙风险说明</span>、
        <span style="color:#217A4B">森绿通过结论</span>、
        <span style="color:#2563EB">靛蓝核心概念</span> 与
        <span style="color:#7C3AED">绛紫延展备注</span>。

        ## 核心能力一览

        | 功能模块 | 0.6.8 行为说明 | 状态 |
        | :--- | :--- | :---: |
        | **选区加粗与常用色** | 写入 `**...**` 与安全 `<span style="color:#HEX">`，不污染纯文本 TXT | 已验证 |
        | **多引擎与 AI 搜索** | 内置谷歌（默认）、维基百科、百度、夸克，支持自定义 AI 入口 | 已验证 |
        | **表格内右键选区** | 在表格单元格选中文字后右键保留选区，搜索与加粗直接生效 | 已修复 |

        ## 离线 Mermaid 流程图与正向 PDF 导出

        ```mermaid
        flowchart LR
        A[选中文本] --> B{选择操作}
        B -->|加粗 / 常用色| C[写入 Markdown 语法]
        B -->|右键搜索| D[谷歌 / 维基 / 自定义 AI]
        ```

        ## 分屏滚动与代码复制浮层

        ```swift
        // Build 40：分屏预览滚动时同步刷新代码块语言与复制浮层
        func renderPreview(autoHeadingStyling: Bool) -> ReadingDocument {
            ReadingDocument.build(text: source, kind: .markdown, palette: palette, fontSize: 15,
                                  readingFontName: "PingFang SC", lineSpacing: 6,
                                  autoHeadingStyling: autoHeadingStyling)
        }
        ```
        """
        try Data(mdContent.utf8).write(to: mdURL)

        // Sample 2: TXT document demonstrating enhanced auto-heading styling ON vs OFF (outline preserved)
        let txtURL = workspaceDir.appendingPathComponent("长篇笔记与章节示例.txt")
        let txtContent = """
        第一章  版本演进与设计原则

        1  视觉清晰与零干扰阅读
        轻阅专注本机文本阅读与编辑，不引入 WebView 与重型运行时，让纯文本与 Markdown 都能瞬间打开。

        1.1  TXT 自动标题化增强
        开启自动标题化时，章节标题、数字大纲与中文短标题会显著拉开字号、字重与段前留白，阅读结构一目了然。

        1.2  关闭自动标题化仅去放大变色
        如果你偏好原汁原味的纯文本平铺视图，可以在「设置 → 阅读排版」或「视图」菜单中关闭自动标题化，正文恢复统一字号与颜色，左侧文档目录依然保留。

        一、自定义多引擎与 AI 搜索
        右键选中任意段落，即可一键通过默认引擎（谷歌）搜索，或切换维基百科、百度、夸克以及自定义 AI 链接；无占位符的 AI 网址会原样复制多行与代码结构。

        二、输入光标（竖线）开关
        在编辑区阅读长文时，可随时通过「显示输入光标（竖线）」开关隐藏闪烁竖线，获得更纯粹的沉浸阅读体验。

        第二章  严格验收修复摘要

        1  PDF 正向朝向与纸宽约束
        导出 A4 矢量 PDF 时，正文、页眉页脚、彩色文字与 Mermaid 图表全部正向呈现。
        """
        try Data(txtContent.utf8).write(to: txtURL)

        let reader = ReaderWindow(supportDirectory: supportDir, defaults: defaults, createsInitialDocument: false)
        reader.window?.setFrame(NSRect(x: 60, y: 60, width: 1180, height: 780), display: true)
        reader.showWindow(nil)

        // 1. Markdown reading view with curated inline colors, bold, table, and Mermaid diagram (Dark Classic)
        reader.openURLs([mdURL])
        try wait { reader.active?.file.url?.lastPathComponent == mdURL.lastPathComponent && reader.reading }
        pump(0.35)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        try capture(window: reader.window!, to: outputDir.appendingPathComponent("01-markdown-inline-color-bold-reading.png"), dark: true, chromeColor: reader.theme.panel)

        // 2. Compact curated color picker panel (no spectrum)
        let colorPanel = MarkdownColorPickerPanel(sampleText: "砖红重点提示 · 选中文本颜色预览", initialHex: "#C0392B", theme: reader.theme)
        colorPanel.showWindow(nil)
        colorPanel.window?.setFrameOrigin(NSPoint(x: 160, y: 180))
        colorPanel.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.15)
        try capture(window: colorPanel.window!, to: outputDir.appendingPathComponent("02-markdown-color-picker-panel.png"), dark: true, chromeColor: reader.theme.panel)
        colorPanel.window?.orderOut(nil)

        // 3. Markdown split preview with balanced 50/50 panes + visible SWIFT copy overlay on right pane
        reader.toggleSidebar(nil)
        if reader.reading { reader.toggleReading(nil) }
        reader.toggleSplitPreview(nil)
        pump(0.25)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        reader.documentSplit.setPosition(floor(reader.documentSplit.bounds.width * 0.5), ofDividerAt: 0)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.15)
        // Scroll right preview to show Mermaid diagram + Swift code block header overlay ("SWIFT 复制")
        let previewNS = reader.preview.string as NSString
        let targetRange = previewNS.range(of: "分屏滚动与代码复制浮层")
        if targetRange.location != NSNotFound, let lm = reader.preview.layoutManager {
            let glyph = lm.glyphIndexForCharacter(at: targetRange.location)
            let lineRect = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let targetY = max(0, lineRect.minY + reader.preview.textContainerOrigin.y - 260)
            reader.previewScroll.contentView.scroll(to: NSPoint(x: 0, y: targetY))
            reader.previewScroll.reflectScrolledClipView(reader.previewScroll.contentView)
            reader.scrolled(Notification(name: NSView.boundsDidChangeNotification, object: reader.previewScroll.contentView))
        }
        pump(0.2)
        try capture(window: reader.window!, to: outputDir.appendingPathComponent("03-markdown-split-color-table-overlay.png"), dark: true, chromeColor: reader.theme.panel)
        reader.toggleSplitPreview(nil)
        reader.toggleSidebar(nil)

        // 4. Preferences -> Web Search section (4 built-in engines, Google default, custom AI entry)
        var searchPrefs = reader.preferencesState
        searchPrefs.webSearchConfig.engines.append(
            WebSearchEngine(id: "custom-ai-demo", name: "Perplexity AI", urlTemplate: "https://www.perplexity.ai/search?q={query}", enabled: true, isBuiltIn: false)
        )
        let prefsController = PreferencesWindowController(state: searchPrefs)
        prefsController.showWindow(nil)
        prefsController.window?.setFrame(NSRect(x: 100, y: 100, width: 960, height: 660), display: true)
        prefsController.selectSection(3)
        prefsController.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.2)
        try capture(window: prefsController.window!, to: outputDir.appendingPathComponent("04-preferences-web-search-engines.png"), dark: true, chromeColor: reader.theme.panel)

        // 5. Preferences -> Reading Typography section (TXT auto-heading toggle + insertion cursor toggle)
        prefsController.selectSection(0)
        prefsController.window?.contentView?.layoutSubtreeIfNeeded()
        // Scroll parameter list to bottom so the new checkboxes are clearly visible
        if let scrollView = findScrollView(id: "preferences-parameters-scroll", in: prefsController.window?.contentView) {
            let docHeight = scrollView.documentView?.frame.height ?? 0
            let clipHeight = scrollView.contentView.bounds.height
            scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, docHeight - clipHeight)))
            scrollView.reflectScrolledClipView(scrollView.contentView)
        }
        pump(0.15)
        try capture(window: prefsController.window!, to: outputDir.appendingPathComponent("05-preferences-reading-heading-cursor.png"), dark: true, chromeColor: reader.theme.panel)
        prefsController.window?.orderOut(nil)

        // 6. TXT auto-heading ON (enhanced hierarchy + outline sidebar)
        reader.openURLs([txtURL])
        try wait { reader.active?.file.url?.lastPathComponent == txtURL.lastPathComponent }
        if !reader.reading { reader.toggleReading(nil) }
        reader.setSidebarOutline(true)
        var onPrefs = reader.preferencesState
        onPrefs.autoHeadingStyling = true
        onPrefs.themeID = .coffee
        onPrefs.dark = false
        onPrefs.followSystem = false
        reader.applyPreferences(onPrefs)
        pump(0.25)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        try capture(window: reader.window!, to: outputDir.appendingPathComponent("06-txt-auto-heading-on.png"), dark: false, chromeColor: reader.theme.panel)

        // 7. TXT auto-heading OFF (plain uniform text, sidebar outline preserved)
        var offPrefs = reader.preferencesState
        offPrefs.autoHeadingStyling = false
        reader.applyPreferences(offPrefs)
        pump(0.25)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        try capture(window: reader.window!, to: outputDir.appendingPathComponent("07-txt-auto-heading-off-keep-outline.png"), dark: false, chromeColor: reader.theme.panel)

        // 8. Exported PDF Page 1 rendered upright (proves R-06 fix + color/bold/Mermaid preservation)
        reader.openURLs([mdURL])
        try wait { reader.active?.file.url?.lastPathComponent == mdURL.lastPathComponent }
        pump(0.2)
        let pdfData = try reader.exportPDFData()
        guard let pdfDoc = PDFDocument(data: pdfData), let page1 = pdfDoc.page(at: 0) else {
            throw NSError(domain: "Build40ScreenshotCapturer", code: 10, userInfo: [NSLocalizedDescriptionKey: "Failed to render PDF page 1"])
        }
        let thumb = page1.thumbnail(of: NSSize(width: 1190, height: 1684), for: .mediaBox)
        guard let tiff = thumb.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Build40ScreenshotCapturer", code: 11)
        }
        try png.write(to: outputDir.appendingPathComponent("08-pdf-export-upright-page1.png"), options: .atomic)
        if pdfDoc.pageCount >= 2, let page2 = pdfDoc.page(at: 1) {
            let thumb2 = page2.thumbnail(of: NSSize(width: 1190, height: 1684), for: .mediaBox)
            if let tiff2 = thumb2.tiffRepresentation,
               let rep2 = NSBitmapImageRep(data: tiff2),
               let png2 = rep2.representation(using: .png, properties: [:]) {
                try png2.write(to: outputDir.appendingPathComponent("09-pdf-export-upright-page2-mermaid.png"), options: .atomic)
            }
        }

        print("Build40ScreenshotCapturer: captured screenshots to \(outputDir.path)")
    }

    private static func findScrollView(id: String, in view: NSView?) -> NSScrollView? {
        guard let view else { return nil }
        if let sv = view as? NSScrollView, sv.accessibilityIdentifier() == id { return sv }
        for sub in view.subviews {
            if let found = findScrollView(id: id, in: sub) { return found }
        }
        return nil
    }

    private static func capture(window: NSWindow, to url: URL, dark: Bool, chromeColor: NSColor) throws {
        window.displayIfNeeded()
        guard let content = window.contentView else {
            throw NSError(domain: "Build40ScreenshotCapturer", code: 1)
        }
        let bounds = content.bounds
        guard let contentRep = content.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw NSError(domain: "Build40ScreenshotCapturer", code: 2)
        }
        content.cacheDisplay(in: bounds, to: contentRep)

        let titleBarHeight: CGFloat = 32
        let totalW = Int(bounds.width)
        let totalH = Int(bounds.height + titleBarHeight)
        let scale = 2
        guard let outRep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: totalW * scale,
            pixelsHigh: totalH * scale,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .calibratedRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            throw NSError(domain: "Build40ScreenshotCapturer", code: 3)
        }
        outRep.size = NSSize(width: CGFloat(totalW), height: CGFloat(totalH))

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: outRep)
        let fullRect = NSRect(x: 0, y: 0, width: CGFloat(totalW), height: CGFloat(totalH))
        let clip = NSBezierPath(roundedRect: fullRect, xRadius: 10, yRadius: 10)
        clip.addClip()

        chromeColor.setFill()
        fullRect.fill()

        let contentImage = NSImage(size: bounds.size)
        contentImage.addRepresentation(contentRep)
        contentImage.draw(in: NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height),
                          from: .zero, operation: .sourceOver, fraction: 1)

        let barRect = NSRect(x: 0, y: bounds.height, width: bounds.width, height: titleBarHeight)
        chromeColor.setFill()
        barRect.fill()
        let sepColor = dark ? NSColor(calibratedWhite: 1, alpha: 0.08) : NSColor(calibratedWhite: 0, alpha: 0.10)
        sepColor.setFill()
        NSRect(x: 0, y: bounds.height, width: bounds.width, height: 1).fill()

        let dots: [(CGFloat, NSColor)] = [
            (16, NSColor(srgbRed: 1.0, green: 0.37, blue: 0.34, alpha: 1)),
            (36, NSColor(srgbRed: 1.0, green: 0.74, blue: 0.18, alpha: 1)),
            (56, NSColor(srgbRed: 0.16, green: 0.78, blue: 0.25, alpha: 1))
        ]
        for (x, c) in dots {
            c.setFill()
            NSBezierPath(ovalIn: NSRect(x: x, y: bounds.height + 10, width: 12, height: 12)).fill()
        }
        let titleStyle = NSMutableParagraphStyle(); titleStyle.alignment = .center; titleStyle.lineBreakMode = .byTruncatingMiddle
        let titleColor = dark ? NSColor(calibratedWhite: 0.85, alpha: 1) : NSColor(calibratedWhite: 0.22, alpha: 1)
        (window.title as NSString).draw(
            in: NSRect(x: 90, y: bounds.height + 7, width: max(60, bounds.width - 180), height: 18),
            withAttributes: [.font: NSFont.systemFont(ofSize: 12.5, weight: .medium), .foregroundColor: titleColor, .paragraphStyle: titleStyle]
        )
        let border = NSBezierPath(roundedRect: fullRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10)
        sepColor.setStroke(); border.lineWidth = 1; border.stroke()

        NSGraphicsContext.restoreGraphicsState()
        guard let png = outRep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Build40ScreenshotCapturer", code: 4)
        }
        try png.write(to: url, options: .atomic)
    }

    private static func pump(_ seconds: TimeInterval) {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }

    private static func wait(until condition: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 8)
        while !condition() {
            guard Date() < deadline else {
                throw NSError(domain: "Build40ScreenshotCapturer", code: 5, userInfo: [NSLocalizedDescriptionKey: "Wait timeout"])
            }
            pump(0.02)
        }
    }
}
