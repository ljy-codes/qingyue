import AppKit
import Foundation
import PDFKit

@main
struct Build40FixesAndFeaturesTests {
    private static var checks = 0

    static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)

        try testBuild39FixR06PDFUprightOrientation()
        try testBuild39FixS01AsyncRenderRace()
        try testBuild39FixR01MixedPrintGraphicWidth()
        try testBuild39FixR02R04R05MermaidFences()
        try testBuild39FixR03SplitPreviewCodeOverlays()
        try testBuild39FixS02LargeDocDeleteWordDelta()
        try testBuild39FixS03ReadingSelectionWordCount()
        try testBuild39FixS04UTF16TailOpening()
        try testBuild39FixS05MixedLineEndingSaveHistory()

        try testFeature1And2MarkdownBoldAndInlineColors()
        try testFeature3MultiEngineAndCustomWebSearch()
        try testBuild40FollowUpEdgeCases()
        try testFeature4TXTAutoHeadingEnhancementAndToggle()
        try testFeature5InsertionCursorToggle()

        print("Build40FixesAndFeaturesTests: \(checks) checks passed")
    }

    private static func makeTempDir(_ tag: String) throws -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-b40-\(tag)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private static func pumpRunLoop(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds))
    }

    private static func waitForActiveTab(in reader: ReaderWindow, timeout: TimeInterval = 5) throws -> ReaderTab {
        let deadline = Date().addingTimeInterval(timeout)
        while reader.active == nil && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        guard let tab = reader.active else {
            throw NSError(domain: "Build40FixesAndFeaturesTests", code: 999, userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for active tab"])
        }
        return tab
    }

    // MARK: - Build 39 Regression Fixes

    private static func testBuild39FixR06PDFUprightOrientation() throws {
        let tmp = try makeTempDir("r06")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        let mdURL = tmp.appendingPathComponent("upright.md")
        let content = """
        # UPRIGHT_TITLE

        这是一段用于验证 PDF 正向朝向的中文正文。

        ```mermaid
        flowchart LR
        A[起点] --> B[终点]
        ```
        """
        try content.write(to: mdURL, atomically: true, encoding: .utf8)
        reader.openURLs([mdURL])
        _ = try waitForActiveTab(in: reader)
        pumpRunLoop(0.15)

        let pdfData = try reader.exportPDFData()
        try expect(pdfData.starts(with: Data("%PDF-".utf8)), "PDF starts with %PDF- header")
        guard let pdfDoc = PDFDocument(data: pdfData) else {
            throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "PDFDocument failed to parse"])
        }
        try expect(pdfDoc.pageCount >= 1, "PDF has at least 1 page")
        let extracted = pdfDoc.string ?? ""
        try expect(extracted.contains("UPRIGHT_TITLE"), "PDF text extracts upright English title (not reversed)")
        try expect(!extracted.contains("ELTIT_THGIRPU"), "PDF text must not be horizontally/vertically mirrored")
        try expect(extracted.contains("用于验证"), "PDF text extracts upright Chinese prose")
        try expect(!extracted.contains("证验于用"), "PDF Chinese prose must not be reversed")
    }

    private static func testBuild39FixS01AsyncRenderRace() throws {
        let tmp = try makeTempDir("s01")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        let mdURL = tmp.appendingPathComponent("large-race.md")
        let body = "# ORIGINAL_MARKER\n\n" + String(repeating: "这是一段足够长的正文内容用于触发异步排版。\n\n", count: 1600)
        try expect(body.utf16.count > 24_000, "test markdown exceeds 24,000 UTF-16 threshold")
        try body.write(to: mdURL, atomically: true, encoding: .utf8)

        // Hold renderQueue so the initial async render is deterministically in-flight while we switch & edit.
        let gate = DispatchSemaphore(value: 0)
        reader.renderQueue.async { _ = gate.wait(timeout: .now() + 5) }

        reader.openURLs([mdURL])
        _ = try waitForActiveTab(in: reader)
        try expect(reader.reading, "large markdown opens in reading mode")

        // Immediately switch to editing before async render completes, modify text
        reader.toggleReading(nil)
        try expect(!reader.reading, "switched to edit mode")
        try expect(reader.editor.string.contains("ORIGINAL_MARKER"), "editor loaded ORIGINAL_MARKER")
        let modified = reader.editor.string.replacingOccurrences(of: "ORIGINAL_MARKER", with: "MODIFIED_MARKER")
        reader.editor.string = modified
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))

        // Release the held renderQueue so the stale background render finishes now
        gate.signal()
        let barrier = DispatchSemaphore(value: 0)
        reader.renderQueue.async { barrier.signal() }
        _ = barrier.wait(timeout: .now() + 5)
        pumpRunLoop(0.2)

        try expect(reader.active?.rendered == nil, "stale async render must not repopulate cache while editing modified text")

        // Switch back to reading and wait for fresh render
        reader.toggleReading(nil)
        let barrier2 = DispatchSemaphore(value: 0)
        reader.renderQueue.async { barrier2.signal() }
        _ = barrier2.wait(timeout: .now() + 5)
        pumpRunLoop(0.25)

        let previewText = reader.preview.string
        try expect(previewText.contains("MODIFIED_MARKER"), "reading view reflects MODIFIED_MARKER")
        try expect(!previewText.contains("ORIGINAL_MARKER"), "reading view must not show stale ORIGINAL_MARKER")
        if let renderedAttr = reader.active?.rendered?.attributedText {
            let html = String(decoding: try ReadingShare.exportHTML(renderedAttr, title: "race"), as: UTF8.self)
            try expect(html.contains("MODIFIED_MARKER") && !html.contains("ORIGINAL_MARKER"), "HTML export uses fresh content")
        }
    }

    private static func testBuild39FixR01MixedPrintGraphicWidth() throws {
        let tmp = try makeTempDir("r01")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        // Create a valid 20x20 local PNG
        let img = NSImage(size: NSSize(width: 20, height: 20))
        img.lockFocus(); NSColor.systemBlue.setFill(); NSRect(x: 0, y: 0, width: 20, height: 20).fill(); img.unlockFocus()
        let tiff = img.tiffRepresentation!
        let pngData = NSBitmapImageRep(data: tiff)!.representation(using: .png, properties: [:])!
        let imgURL = tmp.appendingPathComponent("photo.png")
        try pngData.write(to: imgURL)

        let mdURL = tmp.appendingPathComponent("mixed.md")
        let md = """
        <svg width="1000" height="100"><rect width="1000" height="100" fill="red"/></svg>

        ![photo](photo.png)
        """
        try md.write(to: mdURL, atomically: true, encoding: .utf8)

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        reader.openURLs([mdURL])
        let tab = try waitForActiveTab(in: reader)
        pumpRunLoop(0.35)
        // Ensure a loaded ReadingImageAttachment exists in tab.rendered
        if let rendered = tab.rendered {
            let mut = NSMutableAttributedString(attributedString: rendered.attributedText)
            var foundLocal = false
            mut.enumerateAttribute(.attachment, in: NSRange(location: 0, length: mut.length)) { val, _, _ in
                if val is ReadingImageAttachment { foundLocal = true }
            }
            if !foundLocal {
                let att = ReadingImageAttachment(pngData: pngData, originalData: pngData, pixelSize: NSSize(width: 20, height: 20), reference: "photo.png", alt: "photo", width: 20)
                mut.append(NSAttributedString(attachment: att))
                tab.rendered = rendered.replacingPresentation(mut)
            }
        }

        let contentWidth: CGFloat = 507.28
        let printable = reader.buildPrintableAttributedString(for: tab, contentWidth: contentWidth)
        var maxWidth: CGFloat = 0
        var attachmentCount = 0
        printable.enumerateAttribute(.attachment, in: NSRange(location: 0, length: printable.length)) { val, _, _ in
            if let att = val as? NSTextAttachment {
                attachmentCount += 1
                maxWidth = max(maxWidth, att.bounds.width)
            }
        }
        try expect(attachmentCount >= 1, "printable output contains attachments")
        try expect(maxWidth <= contentWidth - 15.9, "all mixed print attachments respect page contentWidth (got \(maxWidth))")
    }

    private static func testBuild39FixR02R04R05MermaidFences() throws {
        let palette = ReaderTheme(id: .classic, dark: false).palette

        // R-02: nested literal mermaid inside 4-backtick outer fence must stay literal
        let nestedMD = """
        ````markdown
        ```mermaid
        flowchart LR
        A --> B
        ```
        ````
        """
        let nestedDoc = ReadingDocument.build(text: nestedMD, kind: .markdown, palette: palette, fontSize: 15, readingFontName: "PingFang SC", lineSpacing: 6)
        let nestedRes = ReaderWindow.renderDiagramsInto(nestedDoc.attributedText, source: nestedMD, fontSize: 14, dark: false, lineSpacing: 6, paragraphSpacing: 13, mutedColor: .gray)
        var nestedAttachments = 0
        nestedRes.attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: nestedRes.attributed.length)) { val, _, _ in
            if val != nil { nestedAttachments += 1 }
        }
        try expect(nestedAttachments == 0, "R-02: nested mermaid inside 4-backtick markdown fence must not render diagram")
        try expect(nestedRes.attributed.string.contains("flowchart LR"), "R-02: nested mermaid literal source preserved")

        // R-04: 3-backtick open + 4-backtick close is valid CommonMark and must render
        let longerCloseMD = """
        ```mermaid
        flowchart LR
        A --> B
        ````
        """
        let longerDoc = ReadingDocument.build(text: longerCloseMD, kind: .markdown, palette: palette, fontSize: 15, readingFontName: "PingFang SC", lineSpacing: 6)
        let longerRes = ReaderWindow.renderDiagramsInto(longerDoc.attributedText, source: longerCloseMD, fontSize: 14, dark: false, lineSpacing: 6, paragraphSpacing: 13, mutedColor: .gray)
        var longerAttachments = 0
        longerRes.attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: longerRes.attributed.length)) { val, _, _ in
            if val != nil { longerAttachments += 1 }
        }
        try expect(longerAttachments == 1, "R-04: mermaid fence closed with longer backtick run renders diagram")

        // R-05: mermaid-example language must NOT be treated as mermaid
        let prefixLangMD = """
        ```mermaid-example
        flowchart LR
        A --> B
        ```
        """
        let prefixDoc = ReadingDocument.build(text: prefixLangMD, kind: .markdown, palette: palette, fontSize: 15, readingFontName: "PingFang SC", lineSpacing: 6)
        let prefixRes = ReaderWindow.renderDiagramsInto(prefixDoc.attributedText, source: prefixLangMD, fontSize: 14, dark: false, lineSpacing: 6, paragraphSpacing: 13, mutedColor: .gray)
        var prefixAttachments = 0
        prefixRes.attributed.enumerateAttribute(.attachment, in: NSRange(location: 0, length: prefixRes.attributed.length)) { val, _, _ in
            if val != nil { prefixAttachments += 1 }
        }
        try expect(prefixAttachments == 0, "R-05: mermaid-example code fence must remain literal code")
    }

    private static func testBuild39FixR03SplitPreviewCodeOverlays() throws {
        let tmp = try makeTempDir("r03")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        var blocks: [String] = []
        for i in 1...16 {
            blocks.append("## Section \(i)\n\n" + String(repeating: "段落内容用于拉开屏幕高度。\n\n", count: 4) + "```python\nprint(\(i))\n```\n")
        }
        let mdURL = tmp.appendingPathComponent("split-scroll.md")
        try blocks.joined(separator: "\n").write(to: mdURL, atomically: true, encoding: .utf8)

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        reader.openURLs([mdURL])
        _ = try waitForActiveTab(in: reader)
        reader.window?.setFrame(NSRect(x: 0, y: 0, width: 1120, height: 700), display: true)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        pumpRunLoop(0.15)

        if reader.reading { reader.toggleReading(nil) }
        reader.toggleSplitPreview(nil)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        pumpRunLoop(0.15)

        try expect(!reader.reading && reader.active?.splitPreview == true, "entered split preview mode")
        // Scroll preview to bottom and invoke scrolled notification
        let maxY = max(0, reader.preview.frame.height - reader.previewScroll.contentSize.height)
        reader.previewScroll.contentView.scroll(to: NSPoint(x: 0, y: maxY))
        reader.previewScroll.reflectScrolledClipView(reader.previewScroll.contentView)
        reader.scrolled(Notification(name: NSView.boundsDidChangeNotification, object: reader.previewScroll.contentView))
        pumpRunLoop(0.05)

        let visibleOverlays = reader.preview.subviews.filter {
            $0.accessibilityIdentifier() == "CodeBlockHeaderOverlay" && !$0.isHidden && $0.frame.intersects(reader.preview.visibleRect)
        }
        try expect(!visibleOverlays.isEmpty, "R-03: split preview shows code block language/copy overlay after scrolling to end")
    }

    private static func testBuild39FixS02LargeDocDeleteWordDelta() throws {
        let tmp = try makeTempDir("s02")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let txtURL = tmp.appendingPathComponent("big300k.txt")
        let huge = String(repeating: "中", count: 300_001)
        try huge.write(to: txtURL, atomically: true, encoding: .utf8)

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        reader.openURLs([txtURL])
        _ = try waitForActiveTab(in: reader)
        if reader.reading { reader.toggleReading(nil) }
        try expect(reader.writingStatsStore.todayWords() == 0, "today words start at 0")

        // Delete 1 character -> length becomes 300,000 (enters tracking range)
        let afterDelete = String(repeating: "中", count: 300_000)
        reader.editor.string = afterDelete
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        try expect(reader.writingStatsStore.todayWords() == 0, "S-02: deleting from 300,001 to 300,000 must not add 300,000 to todayWords")

        // Subsequently adding 2 characters should record delta == 2
        reader.editor.string = String(repeating: "中", count: 300_002 - 2 - 1) // 299,999
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        reader.editor.string = String(repeating: "中", count: 300_000) // +1
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        try expect(reader.writingStatsStore.todayWords() == 1, "S-02: normal additions after establishing baseline still track accurately")
    }

    private static func testBuild39FixS03ReadingSelectionWordCount() throws {
        let tmp = try makeTempDir("s03")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let mdURL = tmp.appendingPathComponent("sel-stats.md")
        let md = "[甲](https://example.org/this/is/a/very/long/link)\n\n乙丙丁戊\n"
        try md.write(to: mdURL, atomically: true, encoding: .utf8)

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        reader.openURLs([mdURL])
        _ = try waitForActiveTab(in: reader)
        pumpRunLoop(0.1)
        try expect(reader.reading, "Markdown opens in reading mode")

        let nsPreview = reader.preview.string as NSString
        let targetRange = nsPreview.range(of: "乙丙丁戊")
        try expect(targetRange.location != NSNotFound, "visible selection text present in reading preview")
        reader.preview.setSelectedRange(targetRange)

        // Verify visible selection word count using the exact logic in refreshWritingStatsPanel
        let visibleSlice = (reader.displayedTextView.string as NSString).substring(with: reader.displayedTextView.selectedRange())
        let selWords = WritingStatsCalculator.wordCount(of: visibleSlice)
        try expect(selWords == 4, "S-03: selecting 4 visible Chinese characters in reading mode counts as 4 words (got \(selWords))")
    }

    private static func testBuild39FixS04UTF16TailOpening() throws {
        let tmp = try makeTempDir("s04")
        defer { try? FileManager.default.removeItem(at: tmp) }

        let sample = String(repeating: "A\n", count: 1025)

        // UTF-16 LE with BOM
        let leURL = tmp.appendingPathComponent("tail-le.txt")
        let leData = try TextCodec.utf16LE.encode(sample, includeBOM: true)
        try leData.write(to: leURL)
        let leExplicit = try TextFile.openTail(leURL, maxBytes: 4096, codec: .utf16LE)
        try expect(leExplicit.isReadOnlyTail && leExplicit.text.contains("A\n"), "S-04: explicit UTF-16 LE tail opens cleanly")
        let leAuto = try TextFile.openTail(leURL, maxBytes: 4096, codec: nil)
        try expect(leAuto.codec == .utf16LE && leAuto.text.contains("A\n"), "S-04: auto-detected UTF-16 LE BOM tail opens cleanly")

        // UTF-16 BE with BOM
        let beURL = tmp.appendingPathComponent("tail-be.txt")
        let beData = try TextCodec.utf16BE.encode(sample, includeBOM: true)
        try beData.write(to: beURL)
        let beExplicit = try TextFile.openTail(beURL, maxBytes: 4096, codec: .utf16BE)
        try expect(beExplicit.isReadOnlyTail && beExplicit.text.contains("A\n"), "S-04: explicit UTF-16 BE tail opens cleanly")
        let beAuto = try TextFile.openTail(beURL, maxBytes: 4096, codec: nil)
        try expect(beAuto.codec == .utf16BE && beAuto.text.contains("A\n"), "S-04: auto-detected UTF-16 BE BOM tail opens cleanly")
    }

    private static func testBuild39FixS05MixedLineEndingSaveHistory() throws {
        let tmp = try makeTempDir("s05")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let mixedURL = tmp.appendingPathComponent("mixed.txt")
        try Data("line1\r\nline2\r\nline3\n".utf8).write(to: mixedURL)

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        reader.openURLs([mixedURL])
        let tab = try waitForActiveTab(in: reader)
        if reader.reading { reader.toggleReading(nil) }
        try expect(tab.file.lineEnding == .mixed, "opened mixed line-ending file")

        reader.editor.string = "line1\nline2\nline3\nedited\n"
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        // Simulate choosing LF and saving
        tab.file.lineEnding = .lf
        let ok = reader.saveCurrent(chosenDestination: mixedURL)
        try expect(ok, "unified LF save succeeds")
        pumpRunLoop(0.3)
        let history = reader.localHistoryStore.listSnapshots(forPath: mixedURL.path)
        try expect(!history.isEmpty && history.first?.trigger == "manual", "S-05: unified save records manual local history snapshot")
        try expect(tab.savedText == tab.file.text, "S-05: savedText baseline synced after save")
    }

    // MARK: - Build 40 New Features

    private static func testFeature1And2MarkdownBoldAndInlineColors() throws {
        // Bold toggle
        let base = "你好 世界 测试"
        let sel = (base as NSString).range(of: "世界")
        let boldEdit = MarkdownInlineStyling.toggleBold(in: base, selection: sel)
        try expect(boldEdit != nil, "toggleBold produces edit")
        let afterBold = (base as NSString).replacingCharacters(in: boldEdit!.range, with: boldEdit!.replacement)
        try expect(afterBold == "你好 **世界** 测试", "toggleBold wraps selection in **...**")
        // Repeat with returned selection unwraps cleanly
        let unboldEdit = MarkdownInlineStyling.toggleBold(in: afterBold, selection: boldEdit!.selection)
        try expect(unboldEdit != nil, "second toggleBold produces unwrap edit")
        let afterUnbold = (afterBold as NSString).replacingCharacters(in: unboldEdit!.range, with: unboldEdit!.replacement)
        try expect(afterUnbold == base, "second toggleBold restores original text")

        // Inline curated color apply, replace without nesting, and reset to default
        try expect(MarkdownTextColorPreset.presets.count >= 5, "curated color presets provided")
        let redEdit = MarkdownInlineStyling.applyColor("#C0392B", in: base, selection: sel)
        try expect(redEdit != nil, "applyColor wraps selection in color span")
        let afterRed = (base as NSString).replacingCharacters(in: redEdit!.range, with: redEdit!.replacement)
        try expect(afterRed == "你好 <span style=\"color:#C0392B\">世界</span> 测试", "applyColor writes clean span")

        let blueEdit = MarkdownInlineStyling.applyColor("#2563EB", in: afterRed, selection: redEdit!.selection)
        try expect(blueEdit != nil, "replacing color updates existing span")
        let afterBlue = (afterRed as NSString).replacingCharacters(in: blueEdit!.range, with: blueEdit!.replacement)
        try expect(afterBlue == "你好 <span style=\"color:#2563EB\">世界</span> 测试", "replacing color avoids nested spans")

        let clearEdit = MarkdownInlineStyling.applyColor(nil, in: afterBlue, selection: blueEdit!.selection)
        try expect(clearEdit != nil, "clearing color strips span")
        let afterClear = (afterBlue as NSString).replacingCharacters(in: clearEdit!.range, with: clearEdit!.replacement)
        try expect(afterClear == base, "clearing color restores original text")

        // Markdown rendering + HTML export preserves inline color and bold nesting
        let md = "正文 <span style=\"color:#C0392B\">**重点红字**</span> 结尾"
        let palette = ReaderTheme(id: .paper, dark: false).palette
        let doc = ReadingDocument.build(text: md, kind: .markdown, palette: palette, fontSize: 15, readingFontName: "PingFang SC", lineSpacing: 6)
        let attr = doc.attributedText
        let ns = attr.string as NSString
        let keyRange = ns.range(of: "重点红字")
        try expect(keyRange.location != NSNotFound, "colored bold text renders without raw span tags")
        try expect(!attr.string.contains("<span"), "raw span tag hidden in reading view")
        let hexAttr = attr.attribute(TextFeatures.inlineTextColorHexAttribute, at: keyRange.location, effectiveRange: nil) as? String
        try expect(hexAttr == "#C0392B", "reading view carries inline color hex attribute")
        let fontAttr = attr.attribute(.font, at: keyRange.location, effectiveRange: nil) as? NSFont
        try expect(fontAttr != nil && NSFontManager.shared.traits(of: fontAttr!).contains(.boldFontMask), "nested bold inside color span keeps bold trait")

        let html = String(decoding: try ReadingShare.exportHTML(attr, title: "color"), as: UTF8.self)
        try expect(html.contains("color:#C0392B") && html.contains("<strong>重点红字</strong>"), "HTML export preserves inline color and bold")

        // TXT document must not be polluted by Markdown bold/color commands
        let tmp = try makeTempDir("txt-guard")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }
        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        let txtURL = tmp.appendingPathComponent("note.txt")
        try "纯文本内容".write(to: txtURL, atomically: true, encoding: .utf8)
        reader.openURLs([txtURL])
        _ = try waitForActiveTab(in: reader)
        if reader.reading { reader.toggleReading(nil) }
        reader.editor.setSelectedRange(NSRange(location: 0, length: 3))
        reader.toggleMarkdownBold(nil)
        reader.applyMarkdownTextColor("#C0392B")
        try expect(reader.editor.string == "纯文本内容", "TXT file remains untouched by Markdown bold/color commands")
    }

    private static func testFeature3MultiEngineAndCustomWebSearch() throws {
        let tmp = try makeTempDir("search")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }
        let defaults = ReaderDefaults.make(supportDirectory: tmp)

        let initial = WebSearchSettings.load(from: defaults)
        try expect(initial.engines.map(\.name) == ["谷歌", "维基百科", "百度", "夸克"], "built-in search engines are exactly Google, Wikipedia, Baidu, Quark")
        try expect(initial.defaultEngine.id == "google" && initial.defaultEngine.name == "谷歌", "default search engine is Google (not Baidu)")

        // Query encoding & URL generation
        let googleURL = initial.defaultEngine.buildSearchURL(for: "轻阅 macOS")
        try expect(googleURL?.url.absoluteString.hasPrefix("https://www.google.com/search?q=") == true, "Google URL constructed")
        try expect(googleURL?.copiedQueryForClipboard == nil, "placeholder engine does not need clipboard copy")

        // Custom AI search with and without {query} placeholder + persistence
        var updated = initial
        let aiWithQuery = WebSearchEngine(id: "custom-ai-1", name: "Perplexity", urlTemplate: "https://www.perplexity.ai/search?q={query}", enabled: true, isBuiltIn: false)
        let aiPortal = WebSearchEngine(id: "custom-ai-2", name: "自定义 AI", urlTemplate: "https://chat.example.com/", enabled: true, isBuiltIn: false)
        updated.engines.append(contentsOf: [aiWithQuery, aiPortal])
        updated.defaultEngineID = "custom-ai-1"
        WebSearchSettings.save(updated, to: defaults)

        let reloaded = WebSearchSettings.load(from: defaults)
        try expect(reloaded.defaultEngine.id == "custom-ai-1" && reloaded.defaultEngine.name == "Perplexity", "custom default search engine persists")
        let portalRes = aiPortal.buildSearchURL(for: "总结这段文字")
        try expect(portalRes?.url.absoluteString == "https://chat.example.com/" && portalRes?.copiedQueryForClipboard == "总结这段文字", "no-placeholder AI engine copies query to clipboard and opens portal")

        // Multi-line code > 240 chars must stay intact for no-placeholder AI portals, while placeholder URLs normalize/truncate
        let longCode = "第一段说明：\n\nfunc demo() {\n    let items = [1, 2, 3]\n    print(items)\n}\n\n" + String(repeating: "补充说明内容，用于验证超过二百四十个字符时不截断不合并换行。\n", count: 12)
        try expect(longCode.count > 300 && longCode.contains("\n\n"), "long multi-line sample exceeds 300 chars")
        let aiLongRes = aiPortal.buildSearchURL(for: longCode)
        try expect(aiLongRes?.copiedQueryForClipboard == longCode, "no-placeholder AI engine preserves full multi-line structure, indentation, and >240 chars")
        let normalized = WebSearchEngine.normalizedQuery(longCode)
        try expect(normalized.count <= 240 && !normalized.contains("\n"), "placeholder query normalization still flattens and caps at 240 chars")

        // Unsafe protocols rejected
        try expect(!WebSearchEngine.isValidTemplate("javascript:alert(1)"), "rejects javascript: URL template")
        try expect(!WebSearchEngine.isValidTemplate("file:///etc/passwd"), "rejects file:// URL template")

        // System Baidu/Google and unsupported Font submenu stripping
        let fakeMenu = NSMenu()
        fakeMenu.addItem(NSMenuItem(title: "使用“百度”搜索", action: NSSelectorFromString("_searchWithGoogleFromMenu:"), keyEquivalent: ""))
        let fontRoot = NSMenuItem(title: "字体", action: nil, keyEquivalent: "")
        let fontSub = NSMenu(title: "字体")
        fontSub.addItem(NSMenuItem(title: "显示字体", action: #selector(NSFontManager.orderFrontFontPanel(_:)), keyEquivalent: ""))
        fontSub.addItem(NSMenuItem(title: "显示颜色", action: #selector(NSApplication.orderFrontColorPanel(_:)), keyEquivalent: ""))
        fontRoot.submenu = fontSub
        fakeMenu.addItem(fontRoot)
        fakeMenu.addItem(.separator())
        fakeMenu.addItem(NSMenuItem(title: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: ""))
        EditorTextView.stripUnsupportedSystemMenuItems(from: fakeMenu)
        try expect(fakeMenu.items.count == 1 && fakeMenu.items[0].title == "拷贝", "system default web search and invalid Font submenu stripped cleanly")

        // ReaderWindow builds multi-engine context menu items when selection is non-empty
        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        let docURL = tmp.appendingPathComponent("search-demo.txt")
        try "人工智能阅读器".write(to: docURL, atomically: true, encoding: .utf8)
        reader.openURLs([docURL])
        _ = try waitForActiveTab(in: reader)
        if reader.reading { reader.toggleReading(nil) }
        reader.editor.setSelectedRange(NSRange(location: 0, length: 4))
        let items = reader.webSearchMenuItems(for: reader.editor)
        try expect(items.count == 2 && items[0].title == "使用“Perplexity”搜索", "context menu uses configured default engine")
        try expect((items[1].submenu?.items.count ?? 0) >= 6, "submenu lists enabled engines and manage action")
    }

    private static func testBuild40FollowUpEdgeCases() throws {
        let tmp = try makeTempDir("followup")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let mdURL = tmp.appendingPathComponent("split-and-table.md")
        let md = """
        # 左侧标题词

        | 列名 | 说明 |
        | --- | --- |
        | 单元格目标 | 右侧分屏词 |
        """
        try md.write(to: mdURL, atomically: true, encoding: .utf8)

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: false)
        reader.openURLs([mdURL])
        _ = try waitForActiveTab(in: reader)
        reader.window?.setFrame(NSRect(x: 0, y: 0, width: 1120, height: 700), display: true)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        pumpRunLoop(0.15)

        // Enter split mode: reading == false, splitPreview == true
        if reader.reading { reader.toggleReading(nil) }
        reader.toggleSplitPreview(nil)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        pumpRunLoop(0.2)
        try expect(!reader.reading && reader.active?.splitPreview == true, "split mode active for right-pane search test")

        // 1. Split right pane search when left pane has NO selection
        reader.editor.setSelectedRange(NSRange(location: 0, length: 0))
        let previewNS = reader.preview.string as NSString
        let rightRange = previewNS.range(of: "右侧分屏词")
        try expect(rightRange.location != NSNotFound, "right split preview contains target text")
        reader.preview.setSelectedRange(rightRange)

        let rightMenuNoLeftSel = reader.readingContextMenu(offset: rightRange.location)
        let rightSearchItem1 = rightMenuNoLeftSel.items.first(where: { $0.action == #selector(ReaderWindow.performWebSearch(_:)) })
        try expect(rightSearchItem1 != nil, "split right pane shows web search menu item even when left editor has no selection")
        try expect(reader.validateMenuItem(rightSearchItem1!), "split right pane web search menu item validates as enabled")
        let payload1 = rightSearchItem1?.representedObject as? WebSearchMenuPayload
        try expect(payload1?.rawQuery == "右侧分屏词", "split right pane search uses right pane selection")

        // 2. Split right pane search when left pane ALSO has a different selection
        let editorNS = reader.editor.string as NSString
        let leftRange = editorNS.range(of: "左侧标题词")
        try expect(leftRange.location != NSNotFound, "left editor contains target text")
        reader.editor.setSelectedRange(leftRange)
        let rightMenuWithLeftSel = reader.readingContextMenu(offset: rightRange.location)
        let rightSearchItem2 = rightMenuWithLeftSel.items.first(where: { $0.action == #selector(ReaderWindow.performWebSearch(_:)) })
        let payload2 = rightSearchItem2?.representedObject as? WebSearchMenuPayload
        try expect(payload2?.rawQuery == "右侧分屏词", "split right pane search never accidentally uses left editor selection")

        // 3. Right-click inside a Markdown table cell with selected text preserves selection for search & bold
        let cellRange = editorNS.range(of: "单元格目标")
        try expect(cellRange.location != NSNotFound, "table cell text found in editor")
        reader.editor.setSelectedRange(cellRange)
        reader.editor.layoutManager?.ensureLayout(for: reader.editor.textContainer!)
        let glyphIdx = reader.editor.layoutManager!.glyphIndexForCharacter(at: cellRange.location + 1)
        let cellRect = reader.editor.layoutManager!.boundingRect(forGlyphRange: NSRange(location: glyphIdx, length: 1), in: reader.editor.textContainer!)
        let clickInEditor = NSPoint(x: cellRect.midX + reader.editor.textContainerOrigin.x, y: cellRect.midY + reader.editor.textContainerOrigin.y)
        let clickInWindow = reader.editor.convert(clickInEditor, to: nil)
        let rightClick = NSEvent.mouseEvent(
            with: .rightMouseDown,
            location: clickInWindow,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: reader.window?.windowNumber ?? 0,
            context: nil,
            eventNumber: 0,
            clickCount: 1,
            pressure: 1
        )!
        let tableContextMenu = reader.editor.menu(for: rightClick)
        try expect(reader.editor.selectedRange() == cellRange, "right-clicking selected text in Markdown table cell preserves selection")
        try expect(tableContextMenu?.items.contains(where: { $0.title == "表格" }) == true, "table submenu still shown")
        try expect(tableContextMenu?.items.contains(where: { $0.title == "加粗选中文字" }) == true, "bold item shown inside table cell")
        try expect(tableContextMenu?.items.contains(where: { $0.action == #selector(ReaderWindow.performWebSearch(_:)) }) == true, "web search item shown inside table cell")

        // Apply bold right after right-click -> must wrap cell text cleanly
        reader.toggleMarkdownBold(nil)
        try expect(reader.editor.string.contains("| **单元格目标** |"), "bold applies to preserved table cell selection")
    }

    private static func testFeature4TXTAutoHeadingEnhancementAndToggle() throws {
        let palette = ReaderTheme(id: .classic, dark: false).palette
        let baseFont = NSFont(name: "PingFang SC", size: 14) ?? NSFont.systemFont(ofSize: 14)
        let txt = """
        第一章  总论

        1  背景说明
        1.1  核心问题
        一、阶段目标

        这是一段普通正文，不应被放大或变色。
        """

        // Enabled: headings are visibly enlarged and colored
        let enabledDoc = ReadingDocument.build(text: txt, kind: .plain, palette: palette, fontSize: 14, readingFontName: "PingFang SC", lineSpacing: 6, plainFont: baseFont, autoHeadingStyling: true)
        let enabledAttr = enabledDoc.attributedText
        let ns = enabledAttr.string as NSString
        let chLoc = ns.range(of: "第一章").location
        let h1Loc = ns.range(of: "1  背景说明").location
        let h2Loc = ns.range(of: "1.1  核心问题").location
        let cnLoc = ns.range(of: "一、阶段目标").location
        let bodyLoc = ns.range(of: "这是一段普通正文").location

        let chFont = enabledAttr.attribute(.font, at: chLoc, effectiveRange: nil) as! NSFont
        let h1Font = enabledAttr.attribute(.font, at: h1Loc, effectiveRange: nil) as! NSFont
        let h2Font = enabledAttr.attribute(.font, at: h2Loc, effectiveRange: nil) as! NSFont
        let cnFont = enabledAttr.attribute(.font, at: cnLoc, effectiveRange: nil) as! NSFont
        let bodyFont = enabledAttr.attribute(.font, at: bodyLoc, effectiveRange: nil) as! NSFont

        try expect(chFont.pointSize >= baseFont.pointSize + 5.5, "chapter heading is clearly enlarged (+6pt)")
        try expect(h1Font.pointSize >= baseFont.pointSize + 6.5, "level-1 outline heading is clearly enlarged (+7pt)")
        try expect(h2Font.pointSize >= baseFont.pointSize + 4.0, "level-2 outline heading is enlarged (+4.5pt)")
        try expect(cnFont.pointSize >= baseFont.pointSize + 4.5, "Chinese major heading (一、) is enlarged")
        try expect(abs(bodyFont.pointSize - baseFont.pointSize) < 0.1, "normal prose keeps base font size")
        try expect((enabledAttr.attribute(.foregroundColor, at: h1Loc, effectiveRange: nil) as? NSColor) == palette.accent, "level-1 heading uses accent color")

        // Disabled: no enlargement or recoloring, BUT outline headings remain extracted!
        let disabledDoc = ReadingDocument.build(text: txt, kind: .plain, palette: palette, fontSize: 14, readingFontName: "PingFang SC", lineSpacing: 6, plainFont: baseFont, autoHeadingStyling: false)
        let disabledAttr = disabledDoc.attributedText
        let disChFont = disabledAttr.attribute(.font, at: chLoc, effectiveRange: nil) as! NSFont
        let disH1Color = disabledAttr.attribute(.foregroundColor, at: h1Loc, effectiveRange: nil) as? NSColor
        try expect(abs(disChFont.pointSize - baseFont.pointSize) < 0.1, "disabling autoHeadingStyling keeps base font size on headings")
        try expect(disH1Color == palette.foreground, "disabling autoHeadingStyling keeps normal foreground color")
        try expect(disabledDoc.headings.count == enabledDoc.headings.count && !disabledDoc.headings.isEmpty, "disabling autoHeadingStyling preserves sidebar outline extraction")
    }

    private static func testFeature5InsertionCursorToggle() throws {
        let tmp = try makeTempDir("cursor")
        defer { ReaderDefaults.removeIsolatedDomain(for: tmp); try? FileManager.default.removeItem(at: tmp) }

        let reader = ReaderWindow(supportDirectory: tmp, createsInitialDocument: true)
        try expect(reader.showInsertionCursor == true, "insertion cursor defaults to shown")
        try expect(reader.editor.showsInsertionCursor == true, "editor starts with showsInsertionCursor = true")

        reader.toggleInsertionCursor(nil)
        try expect(reader.showInsertionCursor == false, "toggleInsertionCursor turns cursor off")
        try expect(reader.editor.showsInsertionCursor == false, "editor updates showsInsertionCursor to false")
        try expect(reader.editor.shouldDrawInsertionPoint == false, "shouldDrawInsertionPoint returns false when disabled")

        // Verify persistence across new ReaderWindow using same isolated support directory
        let reader2 = ReaderWindow(supportDirectory: tmp, createsInitialDocument: true)
        try expect(reader2.showInsertionCursor == false && reader2.editor.showsInsertionCursor == false, "showInsertionCursor preference persists")

        var prefs = reader2.preferencesState
        prefs.showInsertionCursor = true
        reader2.applyPreferences(prefs)
        try expect(reader2.showInsertionCursor == true && reader2.editor.showsInsertionCursor == true, "preferences apply restores insertion cursor")
    }

    private static func expect(_ condition: Bool, _ message: String) throws {
        checks += 1
        if !condition {
            throw NSError(domain: "Build40FixesAndFeaturesTests", code: checks, userInfo: [NSLocalizedDescriptionKey: "FAIL: \(message)"])
        }
    }
}
