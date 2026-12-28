import AppKit
import Foundation

@main
struct Build39VisualAndReadingTests {
    private static var checks = 0

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)

        try testStage1MarkdownTypographyAndMermaid()
        try testStage2TXTWritingAndStats()
        try testStage3ChromeAndHomeCleanup()
        try testStage4LocalHistoryAndLargeText()
        try testStage5MarkdownReadOnlySyntax()

        print("Build39VisualAndReadingTests: \(checks) checks passed")
    }

    // MARK: - Stage 1: MD 排版视觉与时序图修复

    private static func testStage1MarkdownTypographyAndMermaid() throws {
        // 1. Sequence diagram lifelines must gap around alt/else labels and draw label pills
        let seqSource = """
        sequenceDiagram
        participant UI as 阅读器界面
        participant Cache as 渲染缓存
        participant Engine as 排版引擎
        UI->>Cache: 查询文档快照
        alt 命中渲染缓存
            Cache-->>UI: 直接返回缓存结果
        else 首次构建
            Cache->>Engine: 执行排版构建
            Engine-->>UI: 返回新渲染结果
        end
        """
        let diagram = try MermaidSequence.parse(seqSource)
        let layout = try MermaidSequence.layout(diagram, fontSize: 14)
        var labelPills: [NSRect] = []
        var lifelineLines: [(x: CGFloat, y1: CGFloat, y2: CGFloat)] = []
        for shape in layout.shapes {
            switch shape {
            case .pill(let rect, _, .labelPill):
                labelPills.append(rect)
            case .line(let pts, _, true, .muted) where pts.count == 2 && abs(pts[0].x - pts[1].x) < 0.5:
                lifelineLines.append((pts[0].x, min(pts[0].y, pts[1].y), max(pts[0].y, pts[1].y)))
            default:
                break
            }
        }
        try expect(labelPills.count >= 2, "alt condition and else branch labels draw background pills")
        for pill in labelPills {
            for seg in lifelineLines where seg.x >= pill.minX && seg.x <= pill.maxX {
                let overlapsY = seg.y2 > pill.minY + 0.5 && seg.y1 < pill.maxY - 0.5
                try expect(!overlapsY, "lifeline segment must not cross through label pill \(pill)")
            }
        }
        let renderedSeq = try MermaidSequence.render(seqSource, fontSize: 14, dark: true)
        try expect(renderedSeq.size.width > 300 && renderedSeq.size.height > 200, "sequence diagram renders rounded card image")

        // 2. Mermaid source-hash cache
        MermaidDiagramCache.clear()
        let key = MermaidDiagramCache.key(isFlowchart: false, source: seqSource, fontSize: 15, dark: true)
        try expect(MermaidDiagramCache.image(forKey: key) == nil, "cache starts empty")
        MermaidDiagramCache.store(renderedSeq, forKey: key)
        try expect(MermaidDiagramCache.image(forKey: key) === renderedSeq, "cache returns identical image for same source hash")

        // 3. Heading colors, vertical rhythm, quote bars, lightweight tables
        let theme = ReaderTheme(id: .classic, dark: true)
        let md = """
        # 一级标题

        第一段正文内容。

        ## 二级标题

        >> 嵌套二级引用文字

        | 项目 | 数值 |
        | :--- | ---: |
        | 甲 | 100 |
        | 乙 | 200 |
        """
        let doc = ReadingDocument.build(text: md, kind: .markdown, palette: theme.palette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 6, paragraphSpacing: 13)
        let attr = doc.attributedText
        let ns = attr.string as NSString

        let h1Loc = ns.range(of: "一级标题").location
        let h2Loc = ns.range(of: "二级标题").location
        try expect(h1Loc != NSNotFound && h2Loc != NSNotFound, "headings render")
        let h1Color = attr.attribute(.foregroundColor, at: h1Loc, effectiveRange: nil) as? NSColor
        try expect(h1Color != theme.palette.accent, "H1 uses calm high-contrast ink rather than saturated accent blue")
        let h2Style = attr.attribute(.paragraphStyle, at: h2Loc, effectiveRange: nil) as? NSParagraphStyle
        try expect((h2Style?.paragraphSpacingBefore ?? 0) > (h2Style?.paragraphSpacing ?? 0), "headings have larger spacing before than after")

        let quoteLoc = ns.range(of: "嵌套二级引用文字").location
        try expect(!attr.string.contains("▎"), "blockquotes no longer use block glyphs")
        try expect((attr.attribute(TextFeatures.quoteDepthAttribute, at: quoteLoc, effectiveRange: nil) as? Int) == 2, "nested blockquote records depth=2 for 2pt vertical line drawing")

        let cellLoc = ns.range(of: "项目").location
        let cellStyle = attr.attribute(.paragraphStyle, at: cellLoc, effectiveRange: nil) as? NSParagraphStyle
        let tableBlock = cellStyle?.textBlocks.compactMap { $0 as? NSTextTableBlock }.first
        try expect(tableBlock != nil, "table renders native block")
        try expect(tableBlock!.width(for: .border, edge: .minX) == 0 && tableBlock!.width(for: .border, edge: .maxX) == 0, "table omits heavy vertical borders")
        try expect(tableBlock!.width(for: .border, edge: .maxY) >= 1.0, "table header keeps crisp horizontal divider")

        try expect(ReadingTypography.defaultWidth == 680, "default reading width targets 32-40 CJK chars (680pt)")
    }

    // MARK: - Stage 2: TXT 写作视觉、专注模式与写作统计

    private static func testStage2TXTWritingAndStats() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-b39-s2-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer {
            ReaderDefaults.removeIsolatedDomain(for: tmp)
            try? FileManager.default.removeItem(at: tmp)
        }
        let defaults = ReaderDefaults.make(supportDirectory: tmp)
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")

        let reader = ReaderWindow(supportDirectory: tmp, defaults: defaults, createsInitialDocument: true)
        defer { reader.window?.orderOut(nil) }
        reader.window?.setContentSize(NSSize(width: 1280, height: 760))
        reader.window?.contentView?.layoutSubtreeIfNeeded()

        // TXT editor uses prose font + 1.75x line height + centered writing column
        let txtFont = reader.editorFont()
        try expect(!NSFontManager.shared.traits(of: txtFont).contains(.fixedPitchFontMask), "TXT editor defaults to prose font instead of monospace")
        reader.updateWrap()
        try expect(reader.editor.textContainerInset.width > 24, "wide TXT editor centers prose column with side margins")
        let style = reader.editorParagraphStyle(for: txtFont)
        try expect(style.lineHeightMultiple >= 1.7, "TXT prose editing uses comfortable 1.7-1.8x line height")

        // Code/JSON retains monospaced font
        let jsonURL = tmp.appendingPathComponent("config.json")
        try Data("{\"a\":1}\n".utf8).write(to: jsonURL)
        reader.openURLs([jsonURL])
        try wait { reader.active?.kind == .json }
        let jsonFont = reader.editorFont()
        try expect(NSFontManager.shared.traits(of: jsonFont).contains(.fixedPitchFontMask), "JSON/code still uses monospaced font")

        // Writing stats store & chapter breakdown
        let statsStore = WritingStatsStore(defaults: defaults)
        try expect(statsStore.dailyGoal == 2000, "default daily goal is 2000 words")
        statsStore.dailyGoal = 3500
        try expect(statsStore.dailyGoal == 3500, "daily goal updates cleanly")
        statsStore.recordWrittenDelta(420)
        statsStore.recordWrittenDelta(80)
        try expect(statsStore.todayWords() == 500, "daily word count accumulates deltas")

        let novel = "序章引子。\n\n第一章 起风了\n这是第一章的正文，一共十几个字。\n\n第二章 远行\n第二章继续写下去。\n"
        let breakdown = WritingStatsCalculator.chapterBreakdown(text: novel, kind: .plain)
        try expect(breakdown.count == 3 && breakdown[0].title == "开头 / 前言" && breakdown[1].title.contains("第一章") && breakdown[2].title.contains("第二章"), "chapter breakdown splits TXT by chapters")
        try expect(breakdown.allSatisfy { $0.words > 0 }, "every chapter reports non-zero word count")
    }

    // MARK: - Stage 3: 公共界面精简、书房摘要与最近列表

    private static func testStage3ChromeAndHomeCleanup() throws {
        // HomeExcerpt strips Markdown noise
        let rawMD = """
        ## 性能对比

        | 指标 | 旧版 | 新版 |
        | :--- | ---: | ---: |
        | **首屏耗时** | `120ms` | [查看报告](https://example.com) |
        > 引用段落与 *斜体*
        """
        let clean = HomeExcerpt.make(rawMD, anchor: 0)
        try expect(!clean.contains("**") && !clean.contains(":---") && !clean.contains("https://example.com") && !clean.contains("`"), "HomeExcerpt strips Markdown syntax markers: \(clean)")
        try expect(clean.contains("性能对比") && clean.contains("首屏耗时") && clean.contains("查看报告"), "HomeExcerpt keeps clean readable prose")

        // Friendly relative dates
        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now)!
        let twoDaysAgo = Calendar.current.date(byAdding: .day, value: -2, to: now)!
        try expect(HomeExcerpt.friendlyDate(now, now: now) == "今天", "today formats as 今天")
        try expect(HomeExcerpt.friendlyDate(yesterday, now: now) == "昨天", "yesterday formats as 昨天")
        try expect(HomeExcerpt.friendlyDate(twoDaysAgo, now: now) == "前天", "two days ago formats as 前天")

        // Reader chrome: compact nav rail, de-emphasized MD edit button, status path simplified, smart outline auto-hide
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-b39-s3-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer {
            ReaderDefaults.removeIsolatedDomain(for: tmp)
            try? FileManager.default.removeItem(at: tmp)
        }
        let defaults = ReaderDefaults.make(supportDirectory: tmp)
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "documentSidebarOutline")
        defaults.set(true, forKey: "documentSidebarVisible")

        let mdURL = tmp.appendingPathComponent("short-doc.md")
        try Data("# 唯一标题\n\n简短正文。\n".utf8).write(to: mdURL)

        let reader = ReaderWindow(supportDirectory: tmp, defaults: defaults, createsInitialDocument: false)
        defer { reader.window?.orderOut(nil) }
        reader.window?.setContentSize(NSSize(width: 1280, height: 760))
        reader.openURLs([mdURL])
        try wait { reader.active?.file.url?.lastPathComponent == "short-doc.md" && reader.reading }
        reader.window?.contentView?.layoutSubtreeIfNeeded()

        try expect(abs(reader.navigationWidth.constant - 60) < 1, "reader keeps navigation as compact 60pt icon rail")
        try expect(!reader.readButton.isEmphasized, "Markdown reading mode de-emphasizes Edit Source button")
        try expect(!reader.statusLeft.stringValue.contains(tmp.path) && reader.statusLeft.stringValue.contains("short-doc.md"), "status bar shows filename instead of full absolute path")
        try expect(reader.statusLeft.toolTip == mdURL.path, "status bar tooltip preserves full path")
        try expect(!reader.showingSidebar, "outline sidebar auto-hides for Markdown with fewer than 3 headings")
    }

    // MARK: - Stage 4: 本地历史版本与大文本增量高亮

    private static func testStage4LocalHistoryAndLargeText() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-b39-s4-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        let store = LocalHistoryStore(supportDirectory: tmp)
        let filePath = tmp.appendingPathComponent("novel.txt").path
        let s1 = store.recordSnapshot(forPath: filePath, text: "第一行\n第二行\n", trigger: "manual")
        try expect(s1 != nil, "first snapshot records cleanly")
        let dup = store.recordSnapshot(forPath: filePath, text: "第一行\n第二行\n", trigger: "auto")
        try expect(dup == nil, "identical content is deduplicated")
        let s2 = store.recordSnapshot(forPath: filePath, text: "第一行\n修改后的第二行\n新增第三行\n", trigger: "manual")
        try expect(s2 != nil && s2!.deltaLines == 1, "changed content writes new snapshot with line delta")
        let list = store.listSnapshots(forPath: filePath)
        try expect(list.count == 2 && list[0].id == s2!.id && list[1].id == s1!.id, "snapshots list newest first")
        try expect(store.loadSnapshotText(forPath: filePath, id: s1!.id) == "第一行\n第二行\n", "snapshot content loads accurately")

        let diff = LocalHistoryStore.lineDiff(old: "第一行\n旧行\n结尾", new: "第一行\n新行\n追加\n结尾")
        try expect(diff.contains { $0.kind == .removed && $0.text == "旧行" } && diff.contains { $0.kind == .added && $0.text == "新行" }, "lineDiff detects added and removed lines")

        // Large text (>200k chars) incremental highlight still styles TXT chapters!
        let filler = String(repeating: "这是一段用来测试超长文本增量高亮的正文内容，没有任何截断问题。\n", count: 7_200)
        let hugeText = "第一章 开端\n" + filler + "\n第二章 终章\n最后一段。\n"
        try expect(hugeText.utf16.count > 200_000, "fixture exceeds 200k UTF-16 units")
        let storage = NSTextStorage(string: hugeText)
        let theme = ReaderTheme(id: .classic, dark: true)
        let font = NSFont(name: "PingFang SC", size: 15) ?? NSFont.systemFont(ofSize: 15)
        let tailRange = (hugeText as NSString).range(of: "第二章 终章")
        TextFeatures.highlightRange(storage, range: tailRange, kind: .plain, palette: theme.palette, font: font)
        let tailColor = storage.attribute(.foregroundColor, at: tailRange.location, effectiveRange: nil) as? NSColor
        try expect(tailColor == theme.palette.accent, "incremental highlight styles TXT chapter beyond 200k chars")
    }

    // MARK: - Stage 5: MD 只读语法补齐（任务列表、脚注、代码块浮层）

    private static func testStage5MarkdownReadOnlySyntax() throws {
        let theme = ReaderTheme(id: .paper, dark: false)
        let md = """
        # 语法测试

        - [ ] 未完成任务
        - [x] 已完成任务

        这里引用了一条脚注[^note1]。

        ```swift
        let greeting = "Hello"
        print(greeting)
        ```

        [^note1]: 这是脚注的详细说明内容。
        """
        let doc = ReadingDocument.build(text: md, kind: .markdown, palette: theme.palette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 6)
        let attr = doc.attributedText
        let ns = attr.string as NSString

        try expect(attr.string.contains("☐ 未完成任务") && attr.string.contains("☑ 已完成任务"), "task list renders ☐ and ☑")

        // Footnote superscript + tooltip + bottom definition section
        let fnRefRange = ns.range(of: "[1]")
        try expect(fnRefRange.location != NSNotFound, "footnote reference renders numbered marker [1]")
        let tip = attr.attribute(.toolTip, at: fnRefRange.location, effectiveRange: nil) as? String
        try expect(tip?.contains("这是脚注的详细说明内容") == true, "footnote reference carries hover tooltip with definition")
        try expect((attr.attribute(TextFeatures.footnoteIDAttribute, at: fnRefRange.location, effectiveRange: nil) as? String) == "note1", "footnote reference links to footnote ID")
        let fnBodyRange = ns.range(of: "这是脚注的详细说明内容")
        try expect(fnBodyRange.location != NSNotFound && (attr.attribute(TextFeatures.footnoteTargetAttribute, at: fnBodyRange.location, effectiveRange: nil) as? String) == "note1", "footnote definition renders at bottom with jump target")

        // Code block language & raw source metadata + overlay copy button in ReadingTextView
        let codeLoc = ns.range(of: "let greeting").location
        try expect(codeLoc != NSNotFound, "code block renders")
        try expect((attr.attribute(TextFeatures.codeLanguageAttribute, at: codeLoc, effectiveRange: nil) as? String) == "swift", "code block stores language label")
        let rawCode = attr.attribute(TextFeatures.codeSourceAttribute, at: codeLoc, effectiveRange: nil) as? String
        try expect(rawCode == "let greeting = \"Hello\"\nprint(greeting)", "code block stores exact raw source for copy button")

        let textView = ReadingTextView(frame: NSRect(x: 0, y: 0, width: 680, height: 600))
        textView.textStorage?.setAttributedString(attr)
        textView.layoutManager?.ensureLayout(for: textView.textContainer!)
        var copied = ""
        textView.copyCodeSource = { copied = $0 }
        textView.updateCodeBlockOverlays()
        let copyBtn = findButtons(in: textView).first { $0.accessibilityIdentifier() == "CodeBlockCopyButton" }
        try expect(copyBtn != nil, "ReadingTextView mounts copy button overlay on code block")
        copyBtn?.performClick(nil)
        try expect(copied == "let greeting = \"Hello\"\nprint(greeting)", "clicking code block copy button copies exact source")
    }

    private static func findButtons(in view: NSView) -> [NSButton] {
        var out: [NSButton] = []
        if let b = view as? NSButton { out.append(b) }
        for sub in view.subviews { out += findButtons(in: sub) }
        return out
    }

    private static func wait(_ predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 8)
        while !predicate() {
            guard Date() < deadline else { throw NSError(domain: "Build39Tests", code: 2, userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for condition"]) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw NSError(domain: "Build39Tests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}
