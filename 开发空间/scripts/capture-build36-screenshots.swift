import AppKit
import Foundation

/// Renders deterministic, permission-free native AppKit window screenshots for
/// Build 36 documentation and Windows parity reference.
@main
struct Build36ScreenshotCapturer {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let fm = FileManager.default
        let outputDir: URL = {
            if CommandLine.arguments.count > 1 {
                return URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            }
            return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("docs/screenshots/0.6.7-build36", isDirectory: true)
        }()
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let tempRoot = fm.temporaryDirectory.appendingPathComponent("qingyue-shots-\(UUID().uuidString)", isDirectory: true)
        let workspaceDir = tempRoot.appendingPathComponent("轻阅示例工作区", isDirectory: true)
        let supportDir = tempRoot.appendingPathComponent("Support", isDirectory: true)
        try fm.createDirectory(at: workspaceDir, withIntermediateDirectories: true)
        let suiteName = "qingyue-shots-defaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defaults.set("classic", forKey: "readerThemeID")
        defaults.set(true, forKey: "restoreSession")
        defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(15.0, forKey: "fontSize")
        defaults.set(720.0, forKey: "readingWidth")
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            ReaderDefaults.removeIsolatedDomain(for: supportDir)
            try? fm.removeItem(at: tempRoot)
        }

        // Prepare rich realistic sample files
        let mdDiagramsURL = workspaceDir.appendingPathComponent("架构与图表指南.md")
        let mdDiagrams = """
        # 轻阅 0.6.7 构建 36 · 阅读与图表架构

        采用纯原生 **AppKit + TextKit** 排版管线，零 WebView 开销呈现表格、深色自适应 SVG 与折叠源码后的 Mermaid 图表。

        | 模块能力 | 构建 36 表现 | 状态与保护边界 |
        | :--- | :--- | :---: |
        | **4 套精选主题** | 经典、暖纸书页、竹影柔绿、素墨极简（浅/深共 8 组） | 全表面 WCAG AA/AAA |
        | **高效工作流** | `⌘K` 工作区/命令/章节；分屏同步滚动；选区格式化 + 矢量 PDF | 右键可复制图表源码 |

        <div class="flow-wrap">
        <svg xmlns="http://www.w3.org/2000/svg" width="640" height="88" viewBox="0 0 640 88" role="img" aria-labelledby="svg-flow-title">
          <title id="svg-flow-title">本地文本安全读取与离线排版管线</title>
          <defs><marker id="arrow" markerWidth="8" markerHeight="8" refX="7" refY="4" orient="auto"><path class="diagram-arrow" d="M0,0 L8,4 L0,8 Z"/></marker></defs>
          <rect class="diagram-boundary" x="14" y="16" width="176" height="56" rx="6"/>
          <text x="102" y="49" text-anchor="middle">编码探测 / 尾部保护</text>
          <path class="diagram-call" d="M190 44 H232" marker-end="url(#arrow)"/>
          <rect class="diagram-boundary" x="236" y="16" width="180" height="56" rx="6"/>
          <text x="326" y="49" text-anchor="middle">块级锚点与原生表格</text>
          <path class="diagram-call" d="M416 44 H458" marker-end="url(#arrow)"/>
          <rect class="diagram-note" x="462" y="16" width="164" height="56" rx="6"/>
          <text x="544" y="49" text-anchor="middle">深色柔和呈现</text>
        </svg>
        </div>

        ```mermaid
        flowchart LR
        subgraph 核心管线 [Mermaid 子图与链式连线]
        A[读取 Markdown] --> B{语法校验} -->|通过| C((图形呈现))
        end
        ```
        """
        try Data(mdDiagrams.utf8).write(to: mdDiagramsURL)

        let mdSequenceURL = workspaceDir.appendingPathComponent("时序与代码排版.md")
        let mdSequence = """
        # 时序交互、悬挂列表与代码块高亮

        - **列表悬挂缩进**：单条列表文字较长自动折行时，续行自动对齐正文起始列，不再顶到圆点下方。
        >> 二级嵌套引用：保留源码精确行号映射，点击目录或 `#` 快速跳转瞬间定位。

        ```mermaid
        sequenceDiagram
        autonumber
        participant UI as 阅读窗口
        participant Engine as 排版引擎
        UI->>+Engine: 请求解析文档与图表
        alt 命中渲染缓存
            Engine-->>-UI: 直接复用排版快照
        else 首次构建
            Engine-->>UI: 词法着色并返回新视图
        end
        ```

        ```python
        # 代码围栏按语言词法着色
        def estimate_reading_minutes(word_count: int) -> int:
            return max(1, (word_count + 379) // 380)
        ```
        """
        try Data(mdSequence.utf8).write(to: mdSequenceURL)

        let csvURL = workspaceDir.appendingPathComponent("性能基准报表.csv")
        let csvSource = """
        测试场景,样本规模,冷启动耗时(ms),内存占用(MB),验证结论
        Markdown 图文混排,"12 张图 + 4 张表",18.4,34.2,流畅达标
        JSON 大配置结构树,"10,000 节点 / 64 层",24.0,41.8,大数与重复键完整保留
        CSV 原生表格预览,"32 列 × 32 行",9.6,28.5,自动右对齐数值列
        超大日志尾部只读,"120 MB (载入尾部 8 MB)",14.2,36.0,保护原文件不被截断
        SQL 与脚本词法高亮,"4,500 行查询脚本",11.5,29.4,零正则回溯卡顿
        """
        try Data(csvSource.utf8).write(to: csvURL)

        let pyURL = workspaceDir.appendingPathComponent("pipeline_worker.py")
        let pySource = """
        # 轻阅多语言轻量词法着色示例 (Python)
        import os
        from dataclasses import dataclass

        @dataclass
        class RenderMetric:
            document: str
            elapsed_ms: float
            cached: bool = True

        def summarize_metrics(items: list[RenderMetric], limit: int = 50) -> dict:
            \"\"\"汇总构建 36 关键渲染耗时指标\"\"\"
            valid = [m for m in items if m.elapsed_ms < 100.0]
            total = sum(m.elapsed_ms for m in valid[:limit])
            return {
                "count": len(valid),
                "total_ms": round(total, 2),
                "status": "healthy" if valid else "empty",
            }
        """
        try Data(pySource.utf8).write(to: pyURL)

        let jsonURL = workspaceDir.appendingPathComponent("theme-tokens.json")
        try Data("{\n  \"edition\": \"旗舰版 0.6.7\",\n  \"build\": 36,\n  \"themes\": [\"classic\", \"coffee\", \"celadon\", \"paper\"]\n}\n".utf8).write(to: jsonURL)
        // Two extra workspace files left unopened so Cmd+K showcases the "工作区" badge alongside "已打开" and "命令"
        try Data("# 离线矢量 PDF 导出与打印规范\n\n支持 A4 多页矢量分页导出与 ⌘P 原生打印。\n".utf8).write(to: workspaceDir.appendingPathComponent("离线导出与打印规范.md"))
        try Data("[2026-12-25 21:00:00] INFO tail-mode read-only protection active\n".utf8).write(to: workspaceDir.appendingPathComponent("服务端日志排障手册.log"))

        let coordinator = ReadingHomeCoordinator(supportDirectory: supportDir, defaults: defaults)
        let reader = coordinator.reader
        try wait { !reader.isRestoringForTests }
        reader.homeSetWorkspaceRoot(workspaceDir)

        // Seed reading history & annotations
        coordinator.openURLs([jsonURL, pyURL, csvURL, mdSequenceURL, mdDiagramsURL])
        try wait { reader.window?.representedURL == mdDiagramsURL }
        if let item = reader.homeReadings.first(where: { $0.path == mdDiagramsURL.path }) {
            try? reader.homeSetPinned(item, pinned: true)
        }
        pump(0.35)

        // Add two sample annotations on mdDiagramsURL
        if let activeTab = reader.tabs.last {
            let ns = activeTab.file.text as NSString
            let r1 = ns.range(of: "零 WebView 开销呈现表格、深色自适应 SVG")
            let r2 = ns.range(of: "选区格式化 + 矢量 PDF")
            if r1.location != NSNotFound {
                _ = try? reader.annotationStore.add(AnnotationDraft(
                    documentID: activeTab.file.id, path: mdDiagramsURL.path,
                    sourceStart: r1.location, sourceEnd: NSMaxRange(r1),
                    quote: ns.substring(with: r1), note: "核心架构亮点：Windows 端对齐时保持离线原生绘制与深色柔和底色。",
                    tags: ["架构", "跨端参考"], color: .amber
                ))
            }
            if r2.location != NSNotFound {
                _ = try? reader.annotationStore.add(AnnotationDraft(
                    documentID: activeTab.file.id, path: mdDiagramsURL.path,
                    sourceStart: r2.location, sourceEnd: NSMaxRange(r2),
                    quote: ns.substring(with: r2), note: "构建 36 新增局部选区整理与 A4 多页矢量 PDF 导出。",
                    tags: ["构建36", "新功能"], color: .blue
                ))
            }
            _ = reader.annotationStore.save()
            reader.paintSearchMatches()
        }

        // 04: Markdown Reading + Inline Dark SVG + Hidden-Source Mermaid Subgraph (Classic Dark)
        if let win = reader.window {
            win.setContentSize(NSSize(width: 1220, height: 1020))
            reader.setSidebarOutline(true)
            win.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("04-reader-markdown-diagrams-classic-dark.png"))
        }

        // 01: Home Window (Classic Dark)
        coordinator.showHome()
        if let homeWin = coordinator.home.window {
            homeWin.setContentSize(NSSize(width: 1140, height: 740))
            homeWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(homeWin, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("01-home-classic-dark.png"))
        }

        // 02: Home Window (Warm Paper / Coffee Light)
        setTheme(reader, coordinator: coordinator, id: .coffee, dark: false)
        coordinator.showHome()
        if let homeWin = coordinator.home.window {
            homeWin.setContentSize(NSSize(width: 1140, height: 740))
            homeWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(homeWin, dark: false, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("02-home-coffee-light.png"))
        }

        // 03: Unified File Library (Celadon Light)
        setTheme(reader, coordinator: coordinator, id: .celadon, dark: false)
        coordinator.showLibrary(scope: "all")
        if let libWin = coordinator.library.window {
            libWin.setContentSize(NSSize(width: 1140, height: 720))
            libWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(libWin, dark: false, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("03-library-celadon-light.png"))
        }

        // 05: Markdown Sequence Diagram (alt/loop/activation) + Highlighted Code + Nested Quote (Paper Dark)
        setTheme(reader, coordinator: coordinator, id: .paper, dark: true)
        coordinator.showCurrentDocument()
        reader.openURLs([mdSequenceURL])
        try wait { reader.window?.representedURL == mdSequenceURL }
        if let win = reader.window {
            win.setContentSize(NSSize(width: 1220, height: 1040))
            reader.setSidebarOutline(true)
            win.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("05-reader-sequence-code-paper-dark.png"))
        }

        // 06: Markdown Split Preview + Aligned Source Table + Formatting Toolbar (Coffee Light)
        setTheme(reader, coordinator: coordinator, id: .coffee, dark: false)
        reader.openURLs([mdDiagramsURL])
        try wait { reader.window?.representedURL == mdDiagramsURL }
        if reader.reading { reader.toggleReading(nil) }
        if reader.active?.splitPreview != true { reader.toggleSplitPreview(nil) }
        if let win = reader.window {
            win.setContentSize(NSSize(width: 1280, height: 800))
            win.contentView?.layoutSubtreeIfNeeded()
            pump(0.35)
            try saveWindowShot(win, dark: false, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("06-reader-split-sync-coffee-light.png"))
        }
        if reader.active?.splitPreview == true { reader.toggleSplitPreview(nil) }
        if !reader.reading { reader.toggleReading(nil) }

        // 07: CSV Native Table Reading View (Paper Light)
        setTheme(reader, coordinator: coordinator, id: .paper, dark: false)
        reader.openURLs([csvURL])
        try wait { reader.window?.representedURL == csvURL }
        if !reader.reading { reader.toggleReading(nil) }
        if let win = reader.window {
            win.setContentSize(NSSize(width: 1180, height: 680))
            reader.setSidebarOutline(true)
            win.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(win, dark: false, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("07-reader-csv-table-paper-light.png"))
        }

        // 08: Multi-language Syntax Highlighting Source Editor (Celadon Dark)
        setTheme(reader, coordinator: coordinator, id: .celadon, dark: true)
        reader.openURLs([pyURL])
        try wait { reader.window?.representedURL == pyURL }
        if reader.reading { reader.toggleReading(nil) }
        if let win = reader.window {
            win.setContentSize(NSSize(width: 1160, height: 680))
            win.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("08-editor-python-highlight-celadon-dark.png"))
        }

        // 09: Upgraded Cmd+K Quick Open Panel (Workspace files + Commands + Badges)
        setTheme(reader, coordinator: coordinator, id: .classic, dark: true)
        reader.openURLs([mdDiagramsURL])
        try wait { reader.window?.representedURL == mdDiagramsURL }
        reader.quickOpen(nil)
        pump(0.15)
        if let quickWin = reader.quickOpenController?.window {
            quickWin.setContentSize(NSSize(width: 680, height: 540))
            quickWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.15)
            try saveWindowShot(quickWin, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("09-quick-open-workspace-commands-dark.png"))
            quickWin.close()
        }

        // 10: Themed Annotations Panel with Search & Color Filter (Coffee Dark)
        setTheme(reader, coordinator: coordinator, id: .coffee, dark: true)
        reader.showAnnotations(nil)
        pump(0.15)
        if let annWin = reader.resourceWindows.last?.window {
            annWin.setContentSize(NSSize(width: 780, height: 706))
            annWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.15)
            try saveWindowShot(annWin, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("10-annotations-filter-coffee-dark.png"))
            annWin.close()
        }

        // 11 & 12: Preferences Window (4 Simplified Themes 2x2 Grid — Dark & Light)
        setTheme(reader, coordinator: coordinator, id: .classic, dark: true)
        reader.showPreferences(nil)
        pump(0.2)
        if let prefController = reader.preferencesController, let prefWin = prefController.window {
            prefWin.setContentSize(NSSize(width: 980, height: 680))
            // Switch to "主题外观" section so the 4-theme 2x2 grid + preview are prominently displayed
            selectThemeSection(in: prefWin)
            prefWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.2)
            try saveWindowShot(prefWin, dark: true, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("11-preferences-4themes-dark.png"))

            setTheme(reader, coordinator: coordinator, id: .coffee, dark: false)
            selectThemeSection(in: prefWin)
            prefWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.2)
            try saveWindowShot(prefWin, dark: false, chromeColor: reader.homeTheme.panel, to: outputDir.appendingPathComponent("12-preferences-4themes-coffee-light.png"))
            prefWin.close()
        }

        print("Captured 12 native screenshots into \(outputDir.path)")
    }

    private static func selectThemeSection(in window: NSWindow) {
        guard let root = window.contentView else { return }
        func walk(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(walk) }
        for view in walk(root) {
            if let btn = view as? NSButton, btn.title.contains("主题外观") {
                btn.performClick(nil)
                return
            }
        }
    }

    private static func setTheme(_ reader: ReaderWindow, coordinator: ReadingHomeCoordinator, id: ReaderThemeID, dark: Bool) {
        var state = reader.preferencesState
        state.themeID = id
        state.followSystem = false
        state.dark = dark
        reader.applyPreferences(state)
        coordinator.home.reload()
    }

    private static func saveWindowShot(_ window: NSWindow, dark: Bool, chromeColor: NSColor, to url: URL) throws {
        guard let content = window.contentView else { return }
        content.layoutSubtreeIfNeeded()
        let bounds = content.bounds
        guard bounds.width > 10, bounds.height > 10,
              let contentRep = content.bitmapImageRepForCachingDisplay(in: bounds) else {
            throw NSError(domain: "Build36ScreenshotCapturer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot allocate bitmap rep for \(window.title)"])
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
            throw NSError(domain: "Build36ScreenshotCapturer", code: 2)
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

        // Draw native-style macOS titlebar above content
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
            throw NSError(domain: "Build36ScreenshotCapturer", code: 3)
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
                throw NSError(domain: "Build36ScreenshotCapturer", code: 4, userInfo: [NSLocalizedDescriptionKey: "Wait timeout"])
            }
            pump(0.02)
        }
    }
}
