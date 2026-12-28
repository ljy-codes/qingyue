import AppKit
import Foundation

/// Renders deterministic, permission-free native AppKit Retina screenshots for
/// Build 39 visual & reading/editing upgrades, for Windows parity reference.
@main
struct Build39ScreenshotCapturer {
    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let fm = FileManager.default
        let outputDir: URL = {
            if CommandLine.arguments.count > 1 {
                return URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
            }
            return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("docs/screenshots/0.6.7-build39", isDirectory: true)
        }()
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)

        let tempRoot = fm.temporaryDirectory.appendingPathComponent("qingyue-b39-shots-\(UUID().uuidString)", isDirectory: true)
        let workspaceDir = tempRoot.appendingPathComponent("轻阅写作与阅读工作区", isDirectory: true)
        let supportDir = tempRoot.appendingPathComponent("Support", isDirectory: true)
        try fm.createDirectory(at: workspaceDir, withIntermediateDirectories: true)
        let suiteName = "qingyue-b39-shots-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defaults.set("classic", forKey: "readerThemeID")
        defaults.set(false, forKey: "restoreSession")
        defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(15.0, forKey: "fontSize")
        defaults.set(680.0, forKey: "readingWidth")
        defaults.set(720.0, forKey: "writingWidth")
        defaults.set("PingFang SC", forKey: "txtFontName")
        defaults.set(true, forKey: "highlightCurrentLine")
        defaults.set(true, forKey: "focusDimInactiveParagraphs")
        defaults.set(false, forKey: "typewriterScrolling")
        defaults.set(true, forKey: "documentSidebarVisible")
        defaults.set(true, forKey: "documentSidebarOutline")
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            ReaderDefaults.removeIsolatedDomain(for: supportDir)
            try? fm.removeItem(at: tempRoot)
        }

        // 1. Rich Markdown doc showcasing typography, calm headings, 2pt nested quotes,
        // lightweight horizontal-only table, rounded SVG/Mermaid cards, and 3+ headings for outline.
        let mdTypographyURL = workspaceDir.appendingPathComponent("视觉排版与阅读升级.md")
        let mdTypography = """
        # 轻阅构建 39：阅读视觉质感升级

        本次改版将 Markdown 定位为「排版精良的只读阅读器」。标题采用与正文协调的高对比墨色，靠字号与字重清晰区分层级，把强调色克制地留给链接与交互元素[^design]。

        ## 一、嵌套引用与段落节奏

        > 一级引用不再使用生硬的方块字符，而是用 2pt 主题强调色细线柔和标记，视觉上更轻盈耐看。
        >> 二级嵌套引用采用固定缩进间距，多层引用清晰对齐且不破坏行高节奏。

        ## 二、轻量化横线表格

        | 视觉维度 | 改造前现状 | 构建 39 新标准 |
        | :--- | :--- | :--- |
        | **标题配色** | 深色下高饱和亮蓝，较刺眼 | 接近正文的高对比色，字号字重分层 |
        | **嵌套引用** | `▎ ▎` 方块字符拼接 | 绘制 `2pt` 细线（主题强调色 40% 透明） |
        | **表格线条** | 全网格四边粗框 | 去竖线、细横线 + 浅表头与隔行底色 |
        | **默认版心** | 宽屏全宽（45+ 汉字） | 默认 `680pt`（约 36–40 汉字，可调） |

        ### 图表圆角卡片

        ```mermaid
        flowchart LR
        A[源文解析] --> B[后台排版与缓存] --> C((圆角卡片呈现))
        ```

        [^design]: 视觉升级参考《轻阅提升方案-2026-12-27》，Markdown 主打只读质感，TXT 主打写作舒适度。
        """
        try Data(mdTypography.utf8).write(to: mdTypographyURL)

        // 2. Sequence diagram fix + Tasks + Footnotes + Code block copy overlay
        let mdSequenceURL = workspaceDir.appendingPathComponent("时序修复与只读语法.md")
        let mdSequence = """
        # 时序图防压线与只读语法补齐

        ## 一、时序图分组标签修复

        ```mermaid
        sequenceDiagram
        autonumber
        participant UI as 阅读窗口
        participant Cache as 源码缓存
        participant Engine as 排版引擎
        UI->>+Cache: 请求渲染文档
        alt 命中渲染缓存
            Cache-->>-UI: 直接复用缓存结果
        else 首次构建
            Cache->>+Engine: 后台解析并绘制
            Engine-->>-UI: 返回排版快照
        end
        ```

        ## 二、任务列表与脚注悬停

        - [x] 修复时序图生命线穿过 `[命中渲染缓存]` 与 `[else 首次构建]` 文字
        - [x] 代码块右上角显示语言标签与「复制」按钮[^copy]
        - [ ] Windows 端对照本套截图完成视觉与交互对齐

        ### 三、代码块语言标签与复制按钮

        ```swift
        // 点击右上角按钮一键复制纯源码
        struct ReadingColumn {
            let preferredWidth: CGFloat = 680
            let quoteBarWidth: CGFloat = 2
        }
        ```

        [^copy]: 悬停在正文上标即可直接查看脚注详情，点击上标可跳转至文末对应脚注定义。
        """
        try Data(mdSequence.utf8).write(to: mdSequenceURL)

        // 3. Short Markdown doc (< 3 headings) to showcase smart outline auto-hide
        let mdShortURL = workspaceDir.appendingPathComponent("短篇随笔.md")
        let mdShort = """
        # 雨夜读笔记

        窗外的雨淅淅沥沥落了半夜，案头只留一盏暖色台灯。对于只有一两个标题的短文档，左侧目录栏会自动收起，将全部横向空间让给正文。

        > 好的阅读工具应该像一张安静的纸：需要功能时触手可及，阅读时悄然隐退。

        ## 小结

        当文档包含 3 个及以上标题时，目录会自动按层级缩进展开，并随阅读进度实时高亮当前章节。
        """
        try Data(mdShort.utf8).write(to: mdShortURL)

        // 4. TXT novel/article showcasing prose font, 1.75x line height, 720pt writing column,
        // current line highlight, focus paragraph dimming, writing stats & local history!
        let txtNovelURL = workspaceDir.appendingPathComponent("长篇草稿-山居手记.txt")
        let txtV1 = """
        序言

        这是最早保存的一版草稿，用来记录山中四季的细微变化。

        第一章 清晨的薄雾

        天刚蒙蒙亮的时候，山谷里浮着一层极轻的乳白色薄雾。推开木窗，松针上的露水顺着屋檐滴落下来，在青石台阶上敲出很慢的节拍。

        第二章 午后的书桌

        午后阳光斜斜穿过竹帘，在旧木桌上投下一排细长的亮条。泡一壶新茶，打开轻阅继续整理手头这几章文字，窗外偶有山雀掠过。
        """
        let txtV2 = """
        序言

        入秋之后，搬到山脚的老院子里住了一段时间。这里没有城市的喧闹，很适合静下心来把积攒多年的随笔逐篇写完。

        第一章 清晨的薄雾

        天刚蒙蒙亮的时候，山谷里浮着一层极轻的乳白色薄雾。推开木窗，松针上的露水顺着屋檐滴落下来，在青石台阶上敲出很慢的节拍。

        远处的山脊还浸在微凉的蓝灰色里，只有东边云层边缘透出一点淡橘色的光。烧上一壶山泉水，听着水壶慢慢响起细密的松风声，整个人便彻底醒了过来。

        第二章 午后的书桌

        午后阳光斜斜穿过竹帘，在旧木桌上投下一排细长的亮条。改用正文字体与居中写作版心之后，长段中文写起来舒展了许多，眼睛也不容易疲劳。

        当前光标所在行会有极淡的底色与左侧细条提示，进入专注模式后，非当前段落会自动淡化，只把注意力留在眼下正在推敲的这一段话里。

        第三章 夜读与修订

        入夜后山风渐起，重读白日写下的段落，常常会删去多余的形容词，只留下最准确的那几个字。有了本地历史版本，每次保存和定时自动快照都能随时对比回溯，改稿时心里踏实得多。
        """
        try Data(txtV2.utf8).write(to: txtNovelURL)

        let coordinator = ReadingHomeCoordinator(supportDirectory: supportDir, defaults: defaults)
        let reader = coordinator.reader
        try wait { !reader.isRestoringForTests }
        reader.homeSetWorkspaceRoot(workspaceDir)

        // Seed today's writing stats
        reader.writingStatsStore.dailyGoal = 2000
        reader.writingStatsStore.recordWrittenDelta(685)

        // Seed realistic local history snapshots for txtNovelURL
        let now = Date()
        let t1 = now.addingTimeInterval(-3600 * 3)
        let t2 = now.addingTimeInterval(-1800)
        _ = reader.localHistoryStore.recordSnapshot(forPath: txtNovelURL.path, text: txtV1, trigger: "manual", now: t1)
        _ = reader.localHistoryStore.recordSnapshot(forPath: txtNovelURL.path, text: txtV2.replacingOccurrences(of: "改稿时心里踏实得多。", with: "改稿时可以放心大胆删改。"), trigger: "auto", now: t2)
        _ = reader.localHistoryStore.recordSnapshot(forPath: txtNovelURL.path, text: txtV2, trigger: "manual", now: now.addingTimeInterval(-120))

        // Seed reading list with realistic dates (今天 / 昨天 / 前天) & a 0% "未开始" entry for Home screenshot
        let list = reader.readingListStore!
        _ = try? list.upsert(path: mdTypographyURL.path, pinned: true, progress: 0.46, sourceAnchor: 260, lastLine: 11, lastOpenedAt: now)
        _ = try? list.upsert(path: txtNovelURL.path, pinned: false, progress: 0.68, sourceAnchor: 220, lastLine: 14, lastOpenedAt: Calendar.current.date(byAdding: .day, value: -1, to: now))
        _ = try? list.upsert(path: mdSequenceURL.path, pinned: false, progress: 0.0, sourceAnchor: 0, lastLine: 1, lastOpenedAt: Calendar.current.date(byAdding: .day, value: -2, to: now))
        _ = try? list.upsert(path: mdShortURL.path, pinned: false, completed: true, progress: 1.0, sourceAnchor: 120, lastLine: 9, lastOpenedAt: Calendar.current.date(byAdding: .day, value: -4, to: now))
        try? list.save()

        // --- Shot 01: Markdown Typography, Calm Headings, 2pt Nested Quotes, Lightweight Table, Slim Rail (Classic Dark) ---
        coordinator.openURLs([mdTypographyURL])
        try wait { reader.window?.representedURL == mdTypographyURL && reader.reading }
        if let win = reader.window {
            reader.userToggledSidebarExplicitly = true
            reader.setSidebarVisible(true)
            reader.setSidebarOutline(true)
            win.setContentSize(NSSize(width: 1240, height: 1020))
            win.contentView?.layoutSubtreeIfNeeded()
            reader.updateReadingWidth()
            reader.scrollToSource(0)
            reader.highlightOutline()
            pump(0.35)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("01-md-typography-tables-quotes-dark.png"))
        }

        // --- Shot 02: Sequence Diagram Lifeline Gap Fix + Rounded Card (Paper Dark) ---
        setTheme(reader, coordinator: coordinator, id: .paper, dark: true)
        reader.openURLs([mdSequenceURL])
        try wait { reader.window?.representedURL == mdSequenceURL && reader.reading }
        if let win = reader.window {
            reader.setSidebarVisible(true)
            reader.setSidebarOutline(true)
            win.setContentSize(NSSize(width: 1240, height: 960))
            win.contentView?.layoutSubtreeIfNeeded()
            reader.updateReadingWidth()
            reader.scrollToSource(0)
            reader.preview.updateCodeBlockOverlays()
            pump(0.35)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("02-md-sequence-fix-code-copy-paper-dark.png"))

            // --- Shot 11: Task Lists, Footnotes & Code Block Language + Copy Overlay (Paper Dark) ---
            let taskLoc = (mdSequence as NSString).range(of: "## 二、任务列表与脚注悬停").location
            if taskLoc != NSNotFound { reader.scrollToSource(taskLoc) }
            reader.preview.updateCodeBlockOverlays()
            reader.highlightOutline()
            pump(0.35)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("11-md-tasks-footnotes-code-copy-dark.png"))
        }

        // --- Shot 03: Markdown Reading Visuals in Warm Paper Light (Coffee Light) ---
        setTheme(reader, coordinator: coordinator, id: .coffee, dark: false)
        reader.openURLs([mdTypographyURL])
        try wait { reader.window?.representedURL == mdTypographyURL && reader.reading }
        if let win = reader.window {
            reader.setSidebarVisible(true)
            reader.setSidebarOutline(true)
            win.setContentSize(NSSize(width: 1240, height: 960))
            win.contentView?.layoutSubtreeIfNeeded()
            reader.updateReadingWidth()
            pump(0.35)
            try saveWindowShot(win, dark: false, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("03-md-typography-coffee-light.png"))
        }

        // --- Shot 04: Short Markdown (<3 headings) Auto-Hiding Outline Sidebar (Classic Dark) ---
        setTheme(reader, coordinator: coordinator, id: .classic, dark: true)
        reader.userToggledSidebarExplicitly = false
        reader.setSidebarVisible(true)
        reader.setSidebarOutline(true)
        reader.openURLs([mdShortURL])
        try wait { reader.window?.representedURL == mdShortURL && reader.reading }
        if let win = reader.window {
            win.setContentSize(NSSize(width: 1160, height: 680))
            win.contentView?.layoutSubtreeIfNeeded()
            reader.updateReadingWidth()
            pump(0.35)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("04-md-short-doc-auto-hide-outline.png"))
        }

        // --- Shot 05: TXT Editing — Prose Font, 1.75x Line Height, Centered 720pt Column, Current Line Highlight (Classic Dark) ---
        setTheme(reader, coordinator: coordinator, id: .classic, dark: true)
        reader.openURLs([txtNovelURL])
        try wait { reader.window?.representedURL == txtNovelURL }
        if reader.reading { reader.toggleReading(nil) }
        if let win = reader.window {
            reader.userToggledSidebarExplicitly = true
            reader.setSidebarVisible(true)
            reader.setSidebarOutline(true)
            win.setContentSize(NSSize(width: 1240, height: 780))
            win.contentView?.layoutSubtreeIfNeeded()
            let targetLoc = (reader.editor.string as NSString).range(of: "当前光标所在行会有极淡的底色").location
            if targetLoc != NSNotFound {
                reader.editor.setSelectedRange(NSRange(location: targetLoc + 4, length: 0))
                reader.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: reader.editor))
            }
            reader.updateWrap()
            reader.applyHighlightNow()
            reader.updateStatus()
            pump(0.35)
            try saveWindowShot(win, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("05-txt-writing-prose-column-dark.png"))
        }

        // --- Shot 06: TXT Focus Mode — Inactive Paragraph Dimming + Typewriter Centering (Coffee Light) ---
        setTheme(reader, coordinator: coordinator, id: .coffee, dark: false)
        if let win = reader.window {
            reader.typewriterScrolling = true
            reader.focusDimInactiveParagraphs = true
            if !reader.focused { reader.toggleFocus(nil) }
            win.setContentSize(NSSize(width: 1180, height: 740))
            win.contentView?.layoutSubtreeIfNeeded()
            let targetLoc = (reader.editor.string as NSString).range(of: "当前光标所在行会有极淡的底色").location
            if targetLoc != NSNotFound {
                reader.editor.setSelectedRange(NSRange(location: targetLoc + 6, length: 0))
                reader.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: reader.editor))
            }
            reader.updateWrap()
            reader.applyFocusParagraphDimming()
            reader.applyTypewriterScrollingIfNeeded()
            pump(0.35)
            try saveWindowShot(win, dark: false, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("06-txt-focus-dim-typewriter-coffee-light.png"))
            reader.toggleFocus(nil)
            reader.typewriterScrolling = false
        }

        // --- Shot 07: TXT Writing Stats & Chapter Breakdown Panel (Classic Dark) ---
        setTheme(reader, coordinator: coordinator, id: .classic, dark: true)
        reader.showWritingStats(nil)
        pump(0.25)
        if let statsWin = reader.writingStatsController?.window {
            statsWin.setContentSize(NSSize(width: 480, height: 520))
            statsWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.2)
            try saveWindowShot(statsWin, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("07-txt-writing-stats-panel-dark.png"))
            statsWin.close()
        }

        // --- Shot 08: TXT Local History Diff & Restore Panel (Classic Dark) ---
        // Edit current text slightly so diff clearly shows green (+) and red (-) lines!
        reader.editor.string = txtV2 + "\n新增结尾段：晚风吹过竹林，合上笔记本，准备明日继续。\n"
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        reader.showLocalHistory(nil)
        pump(0.25)
        if let histWin = reader.localHistoryController?.window {
            // Select the oldest snapshot (txtV1) to showcase rich added + removed diff lines
            if let rootView = histWin.contentView {
                func allButtons(_ v: NSView) -> [ActionButton] {
                    var res: [ActionButton] = []
                    if let b = v as? ActionButton { res.append(b) }
                    for s in v.subviews { res += allButtons(s) }
                    return res
                }
                let snapButtons = allButtons(rootView).filter { $0.title.contains("手动保存") || $0.title.contains("自动快照") }
                snapButtons.last?.performClick(nil)
            }
            histWin.setContentSize(NSSize(width: 880, height: 580))
            histWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(histWin, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("08-txt-local-history-diff-dark.png"))
            histWin.close()
        }

        // --- Shot 09: Home Window — Clean Plain-Text Excerpt (stripped Markdown) + Left-Aligned Recent List + "未开始" + "今天/昨天/前天" ---
        setTheme(reader, coordinator: coordinator, id: .classic, dark: true)
        let homeNow = Date()
        _ = try? list.upsert(path: mdTypographyURL.path, pinned: true, progress: 0.46, sourceAnchor: 260, lastLine: 11, lastOpenedAt: homeNow)
        _ = try? list.upsert(path: txtNovelURL.path, pinned: false, progress: 0.68, sourceAnchor: 220, lastLine: 14, lastOpenedAt: Calendar.current.date(byAdding: .day, value: -1, to: homeNow))
        _ = try? list.upsert(path: mdSequenceURL.path, pinned: false, progress: 0.0, sourceAnchor: 0, lastLine: 1, lastOpenedAt: Calendar.current.date(byAdding: .day, value: -2, to: homeNow))
        _ = try? list.upsert(path: mdShortURL.path, pinned: false, completed: true, progress: 1.0, sourceAnchor: 120, lastLine: 9, lastOpenedAt: Calendar.current.date(byAdding: .day, value: -4, to: homeNow))
        try? list.save()
        coordinator.showHome()
        coordinator.home.followLatestReading()
        if let homeWin = coordinator.home.window {
            homeWin.setContentSize(NSSize(width: 1140, height: 740))
            homeWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.35)
            try saveWindowShot(homeWin, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("09-home-clean-excerpt-recent-dark.png"))
        }

        // --- Shot 10: Preferences — TXT Writing Options + 2pt Quote Bar Live Preview ---
        coordinator.showCurrentDocument()
        reader.showPreferences(nil)
        pump(0.25)
        if let prefWin = reader.preferencesController?.window {
            prefWin.setContentSize(NSSize(width: 980, height: 700))
            prefWin.contentView?.layoutSubtreeIfNeeded()
            pump(0.25)
            try saveWindowShot(prefWin, dark: true, chromeColor: reader.homeTheme.panel,
                               to: outputDir.appendingPathComponent("10-preferences-txt-writing-options-dark.png"))
            prefWin.close()
        }

        print("Captured 10 native Build 39 screenshots into \(outputDir.path)")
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
            throw NSError(domain: "Build39ScreenshotCapturer", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot allocate bitmap rep for \(window.title)"])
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
            throw NSError(domain: "Build39ScreenshotCapturer", code: 2)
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
            throw NSError(domain: "Build39ScreenshotCapturer", code: 3)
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
                throw NSError(domain: "Build39ScreenshotCapturer", code: 4, userInfo: [NSLocalizedDescriptionKey: "Wait timeout"])
            }
            pump(0.02)
        }
    }
}
