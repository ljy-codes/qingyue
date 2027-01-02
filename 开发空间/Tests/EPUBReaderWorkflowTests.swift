import AppKit
import Foundation

/// Exercises the actual native reader without activating a desktop window.
/// All generated books and reading records stay under a temporary directory.
@main
struct EPUBReaderWorkflowTests {
    private static var checks = 0
    private static var root: URL!

    private final class ErrorLog {
        var messages: [String] = []
    }

    private struct Surface {
        let reader: EPUBReaderWindow
        let window: NSWindow
        let content: NSView
        let text: NSTextView
        let scroll: NSScrollView
        let chapters: NSPopUpButton
        let previous: NSButton
        let next: NSButton
        let errors: ErrorLog
    }

    static func main() {
        do {
            NSApplication.shared.setActivationPolicy(.prohibited)
            root = FileManager.default.temporaryDirectory.appendingPathComponent("EPUBReaderWorkflowTests-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            defer {
                NSApplication.shared.windows.forEach { $0.orderOut(nil) }
                try? FileManager.default.removeItem(at: root)
            }
            try verifySyntheticBook()
            try verifyMarkupBudgets()
            try verifyDeepReportRegressions()
            try verifyImmediateLayoutSaves()
            try verifyChapterKeyboardShortcuts()
            if let index = CommandLine.arguments.firstIndex(of: "--book") {
                guard CommandLine.arguments.indices.contains(index + 1) else { throw failure("--book requires a local EPUB path") }
                try verifyActualBook(URL(fileURLWithPath: CommandLine.arguments[index + 1]))
            }
            print("EPUBReaderWorkflowTests: \(checks) checks passed")
        } catch {
            fputs("FAIL: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    private static func verifySyntheticBook() throws {
        let url = try fixture("workflow.epub")
        let original = try Data(contentsOf: url)
        let support = root.appendingPathComponent("SyntheticSupport")
        let surface = try makeSurface(support: support)
        surface.reader.open(url)
        drain()
        let book = try require(surface.reader.currentBook, "Synthetic book opens")
        try expect(book.spine.count == 4 && surface.chapters.numberOfItems == 4, "Chapter picker contains the complete spine")
        try assertRendered(surface, label: "SVG cover", expectedImages: 1)
        try expect(attachments(surface.text).count == 1, "SVG image reference becomes a native image attachment")
        try verifyImageRestoration(url: url, support: root.appendingPathComponent("SyntheticImageSupport"), chapter: 0)
        try expect(!surface.text.isEditable && surface.text.isSelectable, "EPUB body is read only and selectable")
        try expect(!surface.previous.isEnabled && surface.next.isEnabled, "The first chapter exposes the correct navigation boundaries")
        surface.previous.performClick(nil)
        surface.reader.goToChapter(-1)
        drain()
        try expect(surface.chapters.indexOfSelectedItem == 0, "Previous at the start and a negative chapter index do nothing")

        surface.next.performClick(nil)
        drain()
        try expect(surface.chapters.indexOfSelectedItem == 1 && surface.text.string.contains("正文段落 000"), "Next button opens the next real chapter")
        try assertRendered(surface, label: "Long chapter", expectedImages: 1)
        try expect(surface.text.frame.height > surface.scroll.contentView.bounds.height * 3, "Long text has a scrollable document height")
        try expect(!surface.text.string.contains("HIDDEN_HEAD_TITLE") && !surface.text.string.contains("HIDDEN_SCRIPT"), "HTML head and scripts never appear in the reading body")

        try clickLink("two.xhtml#target", surface)
        drain()
        try expect(surface.chapters.indexOfSelectedItem == 2 && surface.text.string.contains("第二章定位目标"), "A rendered chapter link calls the text delegate and changes chapter")
        try expect(surface.scroll.contentView.bounds.minY > 500, "A cross-chapter fragment scrolls to its target (y=\(surface.scroll.contentView.bounds.minY), document=\(surface.text.frame.height), viewport=\(surface.scroll.contentView.bounds.height))")
        surface.reader.goToChapter(1)
        drain()
        try clickLink("#later", surface)
        drain()
        try expect(surface.chapters.indexOfSelectedItem == 1 && surface.scroll.contentView.bounds.minY > 500, "A same-chapter fragment scrolls without changing chapter")
        let beforeExternal = surface.text.string
        try clickLink("https://example.invalid/blocked", surface)
        drain()
        try expect(surface.text.string == beforeExternal && surface.chapters.indexOfSelectedItem == 1, "External links remain inside the reader and preserve the open chapter")

        surface.reader.goToChapter(3)
        drain()
        try expect(!surface.next.isEnabled && surface.previous.isEnabled, "The final chapter exposes the correct navigation boundaries")
        surface.next.performClick(nil)
        surface.reader.goToChapter(book.spine.count)
        drain()
        try expect(surface.chapters.indexOfSelectedItem == 3, "Next at the end and an oversized chapter index do nothing")
        try surface.reader.saveLatestPosition()
        try expect(surface.reader.currentRecord?.location?.progress == 1, "A fully visible final short page records 100 percent progress")
        try expect(descendants(surface.content).compactMap { $0 as? NSTextField }.contains { $0.stringValue == "100% · 4/4" }, "The final short page displays 100 percent progress")
        surface.previous.performClick(nil)
        drain()
        try expect(surface.chapters.indexOfSelectedItem == 2, "Previous button opens the preceding chapter")

        try verifyRestoration(surface, url: url, support: support, chapter: 2, fraction: 0.78,
                              corruptOffset: false, requireRepeatedQuote: true)
        try verifyRestoration(surface, url: url, support: support, chapter: 1, fraction: 0.55,
                              corruptOffset: true, requireRepeatedQuote: false)
        try verifyBoundaryRestoration(surface, url: url)

        surface.reader.goToChapter(1)
        drain()
        scroll(surface, to: 0.48)
        try surface.reader.saveLatestPosition()
        let resizeAnchor = try require(surface.reader.currentRecord?.location?.textOffset, "Resize starts with a saved text offset")
        for size in [NSSize(width: 620, height: 440), NSSize(width: 1280, height: 800), NSSize(width: 840, height: 600)] {
            surface.window.setContentSize(size)
            surface.content.layoutSubtreeIfNeeded()
            drain()
            try assertRendered(surface, label: "Resize \(Int(size.width))×\(Int(size.height))", expectedImages: 1)
            try expect(abs(surface.content.bounds.width - size.width) <= 1 && abs(surface.content.bounds.height - size.height) <= 1, "Reader content follows the requested viewport size")
            try expect(textOffsetIsVisible(resizeAnchor, on: surface), "Resizing preserves the visible reading passage")
        }
        for index in [2, 0, 3, 2, 0, 1] { surface.reader.goToChapter(index) }
        drain(0.12)
        try expect(surface.chapters.indexOfSelectedItem == 1 && surface.text.string.contains("正文段落 000"), "Rapid chapter changes leave the final requested chapter rendered")
        try expect(surface.scroll.contentView.bounds.minY < 2, "Stale layout callbacks cannot restore an earlier chapter position")
        try surface.reader.saveLatestPosition()
        try expect(surface.reader.currentRecord?.location?.chapterHref == book.spine[1].href, "Rapid changes save the final chapter identity")
        try expect(surface.reader.currentRecord?.location?.chapterIndex == 1 && surface.reader.currentRecord?.location?.chapterCount == 4 && surface.reader.currentRecord?.location?.chapterTitle == book.spine[1].title, "Reading memory retains exact chapter identity and total count for the library")

        let invalid = root.appendingPathComponent("invalid.epub")
        try Data("not an EPUB".utf8).write(to: invalid)
        let beforeBook = surface.reader.currentBook
        let beforeText = surface.text.string
        let beforeChapter = surface.chapters.indexOfSelectedItem
        let errorCount = surface.errors.messages.count
        surface.reader.open(invalid)
        drain()
        try expect(surface.errors.messages.count == errorCount + 1, "Invalid EPUB opening reports a concrete error")
        try expect(surface.reader.currentBook === beforeBook && surface.text.string == beforeText && surface.chapters.indexOfSelectedItem == beforeChapter, "An invalid book cannot replace the current book or its rendered chapter")
        try expect(try Data(contentsOf: url) == original, "Navigation, resize, save, reopen and invalid-open handling never rewrite the source EPUB")
        try expect(surface.errors.messages.count == 1, "Synthetic workflows have no unexpected reader errors")
        print("Synthetic EPUB: cover, text, links, boundaries, restoration, resize and rapid changes passed")
    }

    private static func verifyRestoration(_ surface: Surface, url: URL, support: URL, chapter: Int,
                                           fraction: Double, corruptOffset: Bool, requireRepeatedQuote: Bool) throws {
        surface.reader.goToChapter(chapter)
        drain()
        scroll(surface, to: fraction)
        try surface.reader.saveLatestPosition()
        let saved = try require(surface.reader.currentRecord?.location, "Scrolling produces a reading location")
        let quote = try require(saved.quote, "Scrolling captures a text quote")
        let offset = try require(saved.textOffset, "Scrolling captures a text offset")
        try expect(!(surface.text.textStorage?.attribute(.attachment, at: offset, effectiveRange: nil) is NSTextAttachment),
                   "Text restoration uses an ordinary text anchor; image positions are checked separately")
        try expect(saved.fraction > 0.2 && offset > 0 && !quote.isEmpty, "Saved reading location contains a nontrivial scroll fraction and text anchor")
        let firstQuote = (surface.text.string as NSString).range(of: quote).location
        try expect(firstQuote != NSNotFound, "The saved quote belongs to the rendered chapter")
        if requireRepeatedQuote {
            try expect(firstQuote + 500 < offset, "Repeated-quote fixture contains an earlier identical passage")
        }
        var forced = saved
        forced.fraction = 0.01
        if corruptOffset { forced.textOffset = 0 }
        let fingerprint = try require(surface.reader.currentBook?.fingerprint, "Open book has a fingerprint")
        try surface.reader.store.updateLocation(forced, for: url, fingerprint: fingerprint)
        try surface.reader.store.save()
        let reopened = try makeSurface(support: support, size: NSSize(width: 760, height: 520))
        reopened.reader.open(url)
        try reopened.reader.saveLatestPosition()
        try expect(reopened.reader.store.record(for: url)?.location?.chapterHref == forced.chapterHref && textOffsetIsVisible(offset, on: reopened), "Saving before the next run loop first restores the stored reading passage")
        drain(0.12)
        try expect(selectedSpineIndex(reopened) == chapter, "Reopening selects the saved chapter")
        try expect(textOffsetIsVisible(offset, on: reopened), corruptOffset
            ? "Quote fallback restores the original passage when the numeric offset is stale (\(anchorDiagnostics(offset, on: reopened)))"
            : "Matching offset and quote restore the correct repeated passage instead of the first match (\(anchorDiagnostics(offset, on: reopened)))")
        try expect(reopened.scroll.contentView.bounds.minY > 500, "Text anchors take precedence over an intentionally incorrect fraction")
        try expect(reopened.errors.messages.isEmpty, "Reopening reports no reader errors")
        reopened.window.orderOut(nil)
    }

    private static func verifyBoundaryRestoration(_ surface: Surface, url: URL) throws {
        surface.reader.goToChapter(1)
        drain()
        scroll(surface, to: 0.4)
        try surface.reader.saveLatestPosition()
        let saved = try require(surface.reader.currentRecord?.location, "Boundary restoration has a middle-chapter anchor")
        let book = try require(surface.reader.currentBook, "Boundary restoration has an open book")
        for fraction in [0.0, 1.0] {
            let support = root.appendingPathComponent("Boundary-\(Int(fraction))")
            let store = EPUBReadingStore(supportDirectory: support)
            _ = try store.open(url: url, fingerprint: book.fingerprint, title: book.title, author: book.author)
            var edge = saved
            edge.fraction = fraction
            try store.updateLocation(edge, for: url, fingerprint: book.fingerprint)
            try store.save()
            let reopened = try makeSurface(support: support)
            reopened.reader.open(url)
            drain()
            let maximum = max(0, reopened.text.frame.height - reopened.scroll.contentView.bounds.height)
            try expect(abs(reopened.scroll.contentView.bounds.minY - maximum * fraction) <= 1,
                       "A saved fraction of \(Int(fraction)) restores the exact chapter boundary despite a middle-chapter quote")
            try expect(reopened.errors.messages.isEmpty, "Chapter boundary restoration reports no reader errors")
            reopened.window.orderOut(nil)
        }
    }

    private static func verifyMarkupBudgets() throws {
        let entity = "<!DOCTYPE html [<!ENTITY local 'ENTITY_EXPANDED_TEXT'>]><html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>&local;</p></body></html>"
        let deep = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body>" + String(repeating: "<div>", count: 140) + "DEPTH_SENTINEL" + String(repeating: "</div>", count: 140) + "</body></html>"
        for (name, content, forbidden) in [("entity", entity, "ENTITY_EXPANDED_TEXT"), ("depth", deep, "DEPTH_SENTINEL")] {
            let url = try fixture("\(name).epub", firstChapter: content)
            let surface = try makeSurface(support: root.appendingPathComponent("Markup-" + name))
            surface.reader.open(url, chapterIndex: 1)
            drain()
            try expect(surface.reader.currentBook != nil && !surface.text.string.isEmpty, "Unsupported \(name) markup produces a visible reader result")
            try expect(!surface.text.string.contains(forbidden), "Renderer rejects \(name) markup before rendering its payload")
            try expect(surface.errors.messages.isEmpty, "Rejected \(name) markup does not destabilize the reader")
        }
    }

    private static func verifyImageRestoration(url: URL, support: URL, chapter: Int) throws {
        let size = NSSize(width: 940, height: 440)
        let surface = try makeSurface(support: support, size: size)
        surface.reader.open(url, chapterIndex: chapter)
        drain()
        try expect(attachments(surface.text).count == 1, "Image-position fixture renders one native image")
        try expect(surface.text.frame.height > surface.scroll.contentView.bounds.height + 60,
                   "Image-position fixture is taller than its reading viewport")
        scroll(surface, to: 0.5)
        try surface.reader.saveLatestPosition()
        try surface.reader.store.save()
        let saved = try require(surface.reader.currentRecord?.location, "Scrolling inside an image produces a reading location")
        let offset = try require(saved.textOffset, "Image position has a character anchor")
        try expect(surface.text.textStorage?.attribute(.attachment, at: offset, effectiveRange: nil) is NSTextAttachment,
                   "The middle of a tall image shares the image attachment's character anchor")
        try expect(abs(saved.fraction - 0.5) < 0.01, "The saved image position retains its middle-page scroll fraction")
        let savedY = surface.scroll.contentView.bounds.minY
        let reopened = try makeSurface(support: support, size: size)
        reopened.reader.open(url)
        drain()
        try expect(selectedSpineIndex(reopened) == chapter, "Reopening an image position selects the saved chapter")
        try expect(abs(reopened.scroll.contentView.bounds.minY - savedY) <= 1,
                   "Reopening retains the position inside a tall image instead of jumping to its top (saved=\(savedY), reopened=\(reopened.scroll.contentView.bounds.minY))")
        try expect(reopened.errors.messages.isEmpty, "Image-position restoration reports no reader errors")
        surface.window.orderOut(nil)
        reopened.window.orderOut(nil)
    }

    private static func verifyDeepReportRegressions() throws {
        func navigation(_ items: [(String, String)]) -> String {
            "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><body><nav epub:type=\"toc\"><ol>" +
                items.map { "<li><a href=\"\($0.1)\">\($0.0)</a></li>" }.joined() + "</ol></nav></body></html>"
        }
        let duplicateTitles = ["插图", "正文", "插图", "尾声"]
        let duplicateURL = try fixture("duplicate-titles.epub", navigation: navigation(Array(zip(duplicateTitles, ["cover.xhtml", "text/one.xhtml", "text/two.xhtml", "text/end.xhtml"]))))
        let duplicate = try makeSurface(support: root.appendingPathComponent("DuplicateTitles"))
        duplicate.reader.open(duplicateURL); drain()
        try expect(duplicate.chapters.itemTitles == duplicateTitles, "Duplicate chapter titles retain all four distinct menu destinations")
        for index in [3, 2, 0, 1] {
            selectChapterItem(index, on: duplicate); drain()
            try expect(selectedSpineIndex(duplicate) == index, "Selecting duplicate-title item \(index) opens its exact spine page")
        }

        let prose = (0..<100).map { "<p>Semantic paragraph \($0), generated text keeps fragment targets far apart.</p>" }.joined()
        let markup = """
        <!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml"><body>
        <!-- <!ENTITY this-is-comment-only> -->
        <h1 id="first">标题&mdash;一</h1><p>普通&nbsp;&ldquo;引号&rdquo;&hellip; &copy;2027</p>
        <p><a href="#tail">跳到文末</a></p><img src="../images/cover.png" alt="实体插图"/>
        <pre>  first
            second
        third</pre><blockquote>Quoted text</blockquote><p><em>Emphasis</em> <code>inlineCode()</code></p>
        <ol><li>First ordered</li><li>Second ordered</li></ol><ul><li>Bulleted</li></ul><h3>Subheading</h3><hr/>
        <p><![CDATA[Literal <!ENTITY stays visible> &mdash;]]></p>
        \(prose)<h2 id="middle">中间目标</h2>\(prose)<span id="tail"/></body></html>
        """
        let fragmentsURL = try fixture("fragments-and-semantics.epub", firstChapter: markup, navigation: navigation([
            ("第一段", "text/one.xhtml#first"), ("中间段", "text/one.xhtml#middle"), ("末尾段", "text/one.xhtml#tail")]))
        let semantic = try makeSurface(support: root.appendingPathComponent("SemanticMarkup"))
        semantic.reader.open(fragmentsURL, chapterIndex: 1); drain()
        try expect(semantic.chapters.numberOfItems == 6, "TOC retains all three fragment entries and the three unlisted spine pages")
        try expect(semantic.chapters.itemTitles == ["封面", "第一段", "中间段", "末尾段", "第二章 重复引文", "结尾"],
                   "Unlisted spine pages interleave in reading order rather than trailing after the book end (got \(semantic.chapters.itemTitles))")
        try expect(semantic.text.string.contains("标题—一") && semantic.text.string.contains("“引号”… ©2027"), "HTML named entities preserve their visible characters")
        try expect(semantic.text.string.contains("普通\u{00a0}“"), "A named nonbreaking space remains nonbreaking after text whitespace normalization")
        try expect(attachments(semantic.text).count == 1, "Named entities preserve native images rather than forcing text fallback")
        try expect(semantic.text.string.contains("  first\n    second\nthird"), "Preformatted content preserves indentation and every source line")
        try expect(semantic.text.string.contains("Literal <!ENTITY stays visible> &mdash;"), "Entity-like text and named-entity literals inside CDATA remain readable")
        try expect(!semantic.text.string.contains("this-is-comment-only"), "Entity-like text in comments remains hidden")
        try expect(semantic.text.string.contains("1. First ordered") && semantic.text.string.contains("2. Second ordered") && semantic.text.string.contains("• Bulleted"), "Ordered and unordered lists expose their markers")
        let storage = try require(semantic.text.textStorage, "Semantic markup has attributed text")
        let preRange = (semantic.text.string as NSString).range(of: "first")
        let preFont = try require(storage.attribute(.font, at: preRange.location, effectiveRange: nil) as? NSFont, "Preformatted text has a font")
        try expect(preFont.isFixedPitch, "Preformatted content uses a monospaced font")
        let quoteRange = (semantic.text.string as NSString).range(of: "Quoted text")
        let quoteStyle = try require(storage.attribute(.paragraphStyle, at: quoteRange.location, effectiveRange: nil) as? NSParagraphStyle, "Blockquote has paragraph styling")
        try expect(quoteStyle.headIndent > 0, "Blockquotes have a visible inset")
        selectChapterItem(2, on: semantic); drain()
        try expect(selectedSpineIndex(semantic) == 1 && semantic.scroll.contentView.bounds.minY > 500, "Selecting the middle TOC fragment scrolls within the same spine file")
        selectChapterItem(3, on: semantic); drain()
        let maximum = max(0, semantic.text.frame.height - semantic.scroll.contentView.bounds.height)
        try expect(abs(semantic.scroll.contentView.bounds.minY - maximum) <= 1, "An anchor at the end of text scrolls to the bottom")
        try clickLink("#tail", semantic); drain()
        try expect(abs(semantic.scroll.contentView.bounds.minY - maximum) <= 1, "A text link to the EOF anchor stays at the chapter bottom")

        // Non-XML HTML fallback must decode numeric entities (including those produced by normalizedSource) and keep breaks.
        let malformedHTML = "<html><body><p>非良构&nbsp;段落&mdash;&ldquo;引号&rdquo;&copy;2027&#x2605;<br>第二行内容</p><img src=\"../images/cover.png\"></body></html>"
        let malformedURL = try fixture("malformed-html-fallback.epub", firstChapter: malformedHTML)
        let malformed = try makeSurface(support: root.appendingPathComponent("MalformedHTMLFallback"))
        malformed.reader.open(malformedURL, chapterIndex: 1); drain()
        try expect(malformed.text.string.contains("非良构\u{00a0}段落—“引号”©2027★\n第二行内容"),
                   "Malformed HTML fallback decodes numeric entities and preserves line breaks (got: \(malformed.text.string))")
        try expect(!malformed.text.string.contains("&#"), "Malformed HTML fallback does not leak raw numeric entity codes")
        malformed.window.orderOut(nil)

        var style = semantic.reader.currentStyle
        style.fontFamily = "Songti SC"; style.fontSize = 24; style.theme = .paper
        semantic.reader.setReadingStyle(style); drain()
        let titleFont = try require(semantic.text.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, "Styled title has a font")
        try expect(titleFont.familyName == "Songti SC" && titleFont.pointSize > 24, "Requested font family applies to headings as well as body text")
        try expect(semantic.window.appearance?.name == .aqua, "Paper theme explicitly uses Aqua even when the system is dark")
        let paper = try require(semantic.window.backgroundColor.usingColorSpace(.deviceRGB), "Paper background has RGB components")
        try expect(paper.redComponent > 0.9 && paper.blueComponent < paper.redComponent, "Paper theme paints a warm light background")
        style.theme = .light; semantic.reader.setReadingStyle(style); drain()
        let light = try require(semantic.window.backgroundColor.usingColorSpace(.deviceRGB), "Light background has RGB components")
        try expect(light.redComponent > 0.95 && abs(light.redComponent - light.blueComponent) < 0.01, "Light theme paints a neutral light background")
        semantic.reader.toggleTheme(); drain()
        try expect(semantic.reader.currentStyle.theme == .dark && semantic.window.appearance?.name == .darkAqua, "Theme command changes the rendered appearance and stored style")
        style = semantic.reader.currentStyle; style.theme = .black; semantic.reader.setReadingStyle(style); drain()
        let blackBG = try require(semantic.window.backgroundColor.usingColorSpace(.deviceRGB), "Black theme background has RGB components")
        let blackFG = try require((semantic.text.textColor ?? .black).usingColorSpace(.deviceRGB), "Black theme foreground has RGB components")
        try expect(semantic.window.appearance?.name == .darkAqua && blackBG.redComponent <= 0.01 && blackBG.greenComponent <= 0.01 && blackBG.blueComponent <= 0.01, "Black-on-white theme paints a true black background with dark Aqua chrome")
        try expect(blackFG.redComponent >= 0.94 && blackFG.greenComponent >= 0.94 && blackFG.blueComponent >= 0.94, "Black-on-white theme paints high-contrast white text")
        semantic.reader.toggleTheme(); drain()
        try expect(semantic.reader.currentStyle.theme == .paper, "Toggling theme from black-on-white returns to paper")
        style = semantic.reader.currentStyle; style.theme = .black; semantic.reader.setReadingStyle(style); drain()
        semantic.reader.adjustFontSize(by: 2); drain()
        semantic.reader.setReadingWidth(560); drain()
        let reopened = try makeSurface(support: root.appendingPathComponent("SemanticMarkup"))
        reopened.reader.open(fragmentsURL); drain()
        try expect(reopened.reader.currentStyle.fontSize == 26 && reopened.reader.currentStyle.maxWidth == 560 && reopened.reader.currentStyle.fontFamily == "Songti SC" && reopened.reader.currentStyle.theme == .black, "Typography controls persist font, size, reading width and black-on-white theme")
        let footer = try require(descendants(semantic.content).compactMap { $0 as? NSTextField }.first { $0.stringValue.contains("只读 EPUB") }, "Reader footer remains visible")
        let footerRect = semantic.content.convert(footer.alignmentRect(forFrame: footer.bounds), from: footer)
        try expect(footerRect.minX >= 13 && footerRect.maxX <= semantic.content.bounds.maxX - 13, "Footer text keeps a 14-point horizontal inset (text=\(footerRect), content=\(semantic.content.bounds))")
        try expect(semantic.window.firstResponder === semantic.text, "Opening and reflowing a chapter focuses the reading text")

        let image = try makeSurface(support: root.appendingPathComponent("ImageResize"), size: NSSize(width: 800, height: 440))
        let tallImageURL = try fixture("TallImageResize", imageSize: NSSize(width: 600, height: 1400))
        image.reader.open(tallImageURL); drain(); scroll(image, to: 0.6)
        for width in [820.0, 620, 940] {
            image.window.setContentSize(NSSize(width: width, height: 440)); image.content.layoutSubtreeIfNeeded(); drain()
            let maxY = max(1, image.text.frame.height - image.scroll.contentView.bounds.height)
            try expect(abs(image.scroll.contentView.bounds.minY / maxY - 0.6) < 0.03, "Resizing within a tall image preserves its scroll fraction at width \(width) (y=\(image.scroll.contentView.bounds.minY), maximum=\(maxY))")
        }

        let protectedSupport = root.appendingPathComponent("ProtectedMemory")
        let protectedFile = protectedSupport.appendingPathComponent("EpubReading.json")
        try FileManager.default.createDirectory(at: protectedFile, withIntermediateDirectories: true)
        let protected = try makeSurface(support: protectedSupport)
        protected.reader.open(duplicateURL); drain()
        try expect(protected.reader.store.isStorageProtected && protected.reader.prepareToLeave(), "Protected reading memory allows leaving without a modal save loop")
        try expect(protected.reader.windowShouldClose(protected.window), "Protected reading memory permits normal window close")
        try expect(protected.errors.messages.isEmpty && FileManager.default.fileExists(atPath: protectedFile.path), "Protected storage remains in place without repeated error alerts")
        let failureSupport = root.appendingPathComponent("OrdinarySaveFailure")
        let failing = try makeSurface(support: failureSupport)
        failing.reader.open(duplicateURL); drain()
        try Data("keep original blocker".utf8).write(to: failureSupport)
        failing.reader.onConfirmDiscardProgress = { _ in false }
        try expect(!failing.reader.prepareToLeave() && failing.reader.store.hasUnsavedChanges, "Cancelling a failed position save keeps the current session open and retryable")
        var discardPrompts = 0
        failing.reader.onConfirmDiscardProgress = { _ in discardPrompts += 1; return true }
        try expect(failing.reader.prepareToLeave() && !failing.reader.store.hasUnsavedChanges, "Explicitly discarding failed progress permits leaving and clears pending writes")
        try expect(failing.reader.windowShouldClose(failing.window) && failing.reader.prepareToLeave() && discardPrompts == 1, "Close and home callbacks after discarding do not resave or prompt again")
        try expect(try Data(contentsOf: failureSupport) == Data("keep original blocker".utf8), "Discarding a failed save never replaces the unrelated file that blocked storage")
        try FileManager.default.removeItem(at: failureSupport)
        failing.reader.resumeReadingSession(); drain()
        try expect(selectedSpineIndex(failing) == 0 && failing.scroll.contentView.bounds.minY == 0, "Resuming a discarded first session returns to the beginning")
        selectChapterItem(1, on: failing); drain(); scroll(failing, to: 0.42)
        try expect(failing.reader.prepareToLeave() && failing.reader.currentRecord?.location?.chapterIndex == 1, "A resumed session can capture and save new reading progress")
        let savedSupport = root.appendingPathComponent("ResumeSaved")
        let saved = try makeSurface(support: savedSupport)
        saved.reader.open(duplicateURL); drain(); selectChapterItem(1, on: saved); drain(); scroll(saved, to: 0.3)
        try expect(saved.reader.prepareToLeave(), "Resume fixture writes a successful original position")
        let savedLocation = try require(saved.reader.currentRecord?.location, "Resume fixture has a saved position")
        let savedBackup = root.appendingPathComponent("ResumeSavedBackup")
        try FileManager.default.moveItem(at: savedSupport, to: savedBackup)
        try Data("preserve blocker".utf8).write(to: savedSupport)
        selectChapterItem(3, on: saved); drain()
        saved.reader.onConfirmDiscardProgress = { _ in true }
        try expect(saved.reader.prepareToLeave(), "An existing session can discard a later failed position")
        saved.reader.resumeReadingSession(); drain()
        try expect(selectedSpineIndex(saved) == 1 && saved.reader.currentRecord?.location == savedLocation, "Returning after discard restores the last successfully saved chapter and location")
        try FileManager.default.removeItem(at: savedSupport)
        try FileManager.default.moveItem(at: savedBackup, to: savedSupport)
        selectChapterItem(2, on: saved); drain()
        try expect(saved.reader.prepareToLeave() && saved.reader.currentRecord?.location?.chapterIndex == 2, "Returning after discard re-enables subsequent position saves")
        print("Deep EPUB regressions: duplicate titles, named entities, fragment TOC, EOF anchors, preformatted semantics, typography, footer, image resize and protected close passed")
    }

    private static func verifyImmediateLayoutSaves() throws {
        let url = try fixture("immediate-layout-save.epub")
        let support = root.appendingPathComponent("ImmediateLayoutSave")
        let surface = try makeSurface(support: support)
        func capture() throws {
            var result: Result<Void, Error>?
            var calls = 0
            surface.reader.captureAndSave { calls += 1; result = $0 }
            try expect(calls == 1, "Capturing pending layout completes once before returning")
            try require(result, "Immediate capture returns a save result").get()
        }
        func scrollImmediately(to fraction: Double) {
            let maximum = max(0, surface.text.frame.height - surface.scroll.contentView.bounds.height)
            surface.scroll.contentView.scroll(to: NSPoint(x: 0, y: maximum * fraction))
            surface.scroll.reflectScrolledClipView(surface.scroll.contentView)
        }
        // Intentionally no drain between open, consecutive reflows, navigation
        // and either synchronous persistence API.
        surface.reader.open(url, chapterIndex: 1)
        var style = surface.reader.currentStyle
        style.fontSize = 26
        surface.reader.setReadingStyle(style)
        surface.reader.setReadingWidth(640)
        surface.reader.goToChapter(2)
        try capture()
        try expect(surface.reader.currentRecord?.location?.chapterIndex == 2 && selectedSpineIndex(surface) == 2,
                   "Same-stack style changes and chapter navigation capture the newly displayed chapter")
        try expect(EPUBReadingStore(supportDirectory: support).record(for: url)?.location?.chapterIndex == 2,
                   "Immediate capture persists the new chapter to disk")
        scrollImmediately(to: 0.37)
        try capture()
        let passage = try require(surface.reader.currentRecord?.location?.textOffset, "Immediate reflow fixture captures a text passage")
        style = surface.reader.currentStyle; style.fontSize = 28; style.maxWidth = 560
        surface.reader.setReadingStyle(style)
        try capture()
        try expect(textOffsetIsVisible(passage, on: surface), "An immediate capture completes style reflow without losing its saved passage")
        scrollImmediately(to: 0.71)
        try capture()
        let capturedY = surface.scroll.contentView.bounds.minY
        let capturedLocation = surface.reader.currentRecord?.location
        drain()
        try expect(abs(surface.scroll.contentView.bounds.minY - capturedY) <= 1,
                   "Queued layout callbacks cannot restore an older position after synchronous capture")
        try expect(surface.reader.currentRecord?.location == capturedLocation && selectedSpineIndex(surface) == 2,
                   "Queued callbacks preserve the captured chapter and reading memory")

        style = surface.reader.currentStyle; style.fontSize = 24
        surface.reader.setReadingStyle(style)
        surface.reader.goToChapter(1)
        try expect(surface.reader.prepareToLeave(), "Leaving immediately after style and chapter changes finishes its save synchronously")
        let departed = EPUBReadingStore(supportDirectory: support).record(for: url)
        try expect(departed?.location?.chapterIndex == 1 && departed?.style.fontSize == 24,
                   "Immediate leave saves the newly selected chapter and latest typography to disk")
        scrollImmediately(to: 0.63)
        try capture()
        let afterLeaveY = surface.scroll.contentView.bounds.minY
        let afterLeaveLocation = surface.reader.currentRecord?.location
        drain()
        try expect(abs(surface.scroll.contentView.bounds.minY - afterLeaveY) <= 1 && surface.reader.currentRecord?.location == afterLeaveLocation,
                   "Queued callbacks after immediate leave cannot overwrite a later reading position")
        try expect(surface.errors.messages.isEmpty, "Immediate layout, capture and leave report no reader errors")
        surface.window.orderOut(nil)
        print("Synchronous EPUB saves: consecutive reflow/navigation, capture, leave and stale callbacks passed")
    }

    private static func verifyChapterKeyboardShortcuts() throws {
        let url = try fixture("keyboard.epub")
        let surface = try makeSurface(support: root.appendingPathComponent("KeyboardSupport"))
        surface.reader.open(url)
        drain()
        func key(_ character: String, modifiers: NSEvent.ModifierFlags = [.command]) throws -> Bool {
            let event = try require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers,
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: surface.window.windowNumber, context: nil,
                                                   characters: character, charactersIgnoringModifiers: character,
                                                   isARepeat: false, keyCode: character == "[" ? 33 : 30),
                                    "A native bracket key event can be created")
            return surface.window.performKeyEquivalent(with: event)
        }
        try expect(surface.previous.keyEquivalent == "[" && surface.previous.keyEquivalentModifierMask == [.command] &&
                   surface.next.keyEquivalent == "]" && surface.next.keyEquivalentModifierMask == [.command],
                   "Chapter buttons expose the native Command bracket equivalents")
        surface.window.makeFirstResponder(surface.text)
        try expect(surface.window.firstResponder === surface.text, "Keyboard navigation starts with the reading body focused")
        _ = try key("[")
        try expect(selectedSpineIndex(surface) == 0, "Command left bracket respects the first chapter boundary")
        try expect(try key("]"), "The native window handles Command right bracket from the reading body")
        drain()
        try expect(selectedSpineIndex(surface) == 1 && surface.window.firstResponder === surface.text,
                   "Command right bracket opens the next chapter and retains reading focus")
        try expect(try key("["), "The native window handles Command left bracket from the reading body")
        drain()
        try expect(selectedSpineIndex(surface) == 0, "Command left bracket opens the previous chapter")
        surface.reader.goToChapter(3)
        drain()
        _ = try key("]")
        try expect(selectedSpineIndex(surface) == 3, "Command right bracket respects the final chapter boundary")
        try expect(try key("["), "Command left bracket remains available at the final chapter")
        drain()
        try expect(selectedSpineIndex(surface) == 2, "Command left bracket leaves the final chapter correctly")
        _ = try key("]", modifiers: [])
        try expect(selectedSpineIndex(surface) == 2, "An unmodified bracket does not switch chapters")
        _ = try key("}", modifiers: [.command, .shift])
        try expect(selectedSpineIndex(surface) == 2, "A different modifier combination does not switch chapters")
        surface.window.makeFirstResponder(surface.chapters)
        try expect(try key("]"), "The native window handles Command right bracket while the chapter picker has focus")
        drain()
        try expect(selectedSpineIndex(surface) == 3 && surface.window.firstResponder === surface.text,
                   "Keyboard navigation from the chapter picker returns focus to the new reading body")
        try expect(surface.errors.messages.isEmpty, "Native keyboard chapter navigation reports no reader errors")
        surface.window.orderOut(nil)
        print("EPUB keyboard navigation: native Command bracket events, focus and chapter boundaries passed")
    }

    private static func selectChapterItem(_ index: Int, on surface: Surface) {
        surface.chapters.selectItem(at: index)
        if let action = surface.chapters.action { NSApplication.shared.sendAction(action, to: surface.chapters.target, from: surface.chapters) }
    }

    private static func verifyActualBook(_ url: URL) throws {
        let original = try Data(contentsOf: url)
        let support = root.appendingPathComponent("ActualSupport")
        let surface = try makeSurface(support: support)
        surface.reader.open(url)
        drain()
        let book = try require(surface.reader.currentBook, "Actual EPUB opens: \(surface.errors.messages.joined(separator: "; "))")
        try expect(surface.chapters.itemTitle(at: 0) == "封面", "Actual EPUB places its cover page at the top of the chapter menu")
        var imageTotal = 0
        var scrollable: [Int] = []
        var imageOnlyChapter: Int?
        for index in book.spine.indices {
            surface.reader.goToChapter(index)
            drain(0.035)
            let source = try book.readResource(book.spine[index].href)
            let expected = imageReferences(in: source)
            try assertRendered(surface, label: "Actual spine \(index + 1)/\(book.spine.count)", expectedImages: expected)
            try expect(selectedSpineIndex(surface) == index, "Actual chapter picker tracks spine \(index + 1)")
            try expect(surface.errors.messages.isEmpty, "Actual spine \(index + 1) reports no reader errors")
            imageTotal += attachments(surface.text).count
            if imageOnlyChapter == nil, attachments(surface.text).count == 1,
               surface.text.string.replacingOccurrences(of: "\u{FFFC}", with: "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                imageOnlyChapter = index
            }
            if surface.text.frame.height > surface.scroll.contentView.bounds.height * 2,
               attachments(surface.text).isEmpty { scrollable.append(index) }
        }
        let middle = try require(scrollable.min(by: { abs($0 - book.spine.count / 2) < abs($1 - book.spine.count / 2) }), "Actual book has a scrollable text chapter for quote-restoration testing")
        try verifyRestoration(surface, url: url, support: support, chapter: middle, fraction: 0.53,
                              corruptOffset: false, requireRepeatedQuote: false)
        if let imageOnlyChapter {
            try verifyImageRestoration(url: url, support: root.appendingPathComponent("ActualImageSupport"), chapter: imageOnlyChapter)
        }
        try expect(try Data(contentsOf: url) == original, "Every actual spine chapter and reading-memory operation leaves the original EPUB bytes unchanged")
        print("Actual EPUB: \(book.spine.count) spine pages, \(imageTotal) native image attachments, middle-chapter save/reopen passed")
    }

    private static func makeSurface(support: URL, size: NSSize = NSSize(width: 940, height: 660)) throws -> Surface {
        let reader = EPUBReaderWindow(store: EPUBReadingStore(supportDirectory: support))
        let errors = ErrorLog()
        reader.onError = { errors.messages.append($0.localizedDescription) }
        let window = try require(reader.window, "Reader has a native window")
        window.setContentSize(size)
        let content = try require(window.contentView, "Reader has a content view")
        content.layoutSubtreeIfNeeded()
        let views = descendants(content)
        let text = try require(views.compactMap { $0 as? NSTextView }.first, "Native reading text view is discoverable through the real view hierarchy")
        let scroll = try require(views.compactMap { $0 as? NSScrollView }.first(where: { $0.documentView === text }), "Reading text view is the scroll view's document")
        let chapters = try require(views.compactMap { $0 as? NSPopUpButton }.first, "Native chapter picker exists")
        let previous = try require(views.compactMap { $0 as? NSButton }.first(where: { $0.title == "‹" }), "Previous chapter button exists")
        let next = try require(views.compactMap { $0 as? NSButton }.first(where: { $0.title == "›" }), "Next chapter button exists")
        return Surface(reader: reader, window: window, content: content, text: text, scroll: scroll,
                       chapters: chapters, previous: previous, next: next, errors: errors)
    }

    private static func selectedSpineIndex(_ surface: Surface) -> Int? {
        guard let href = surface.chapters.selectedItem?.representedObject as? String else { return nil }
        return surface.reader.currentBook?.chapterIndex(for: href)
    }

    private static func assertRendered(_ surface: Surface, label: String, expectedImages: Int) throws {
        surface.content.layoutSubtreeIfNeeded()
        let viewport = surface.scroll.contentView.bounds
        try expect(viewport.width > 100 && viewport.height > 100, "\(label): viewport has a nonempty usable frame")
        try expect(surface.text.frame.width >= viewport.width - 1 && surface.text.frame.height >= viewport.height - 1, "\(label): document frame fills the viewport")
        try expect(surface.text.textContainer?.containerSize.width ?? 0 > 100, "\(label): text container has usable line width")
        try expect(!(surface.text.string.trimmingCharacters(in: .whitespacesAndNewlines)).isEmpty, "\(label): body text or image attachment is nonempty")
        try expect(!surface.text.string.contains("图片无法显示") && !surface.text.string.contains("此页没有正文或可显示"), "\(label): no failed-image or empty-page placeholder is shown")
        let images = attachments(surface.text)
        try expect(images.count >= expectedImages, "\(label): all \(expectedImages) referenced images become native attachments (got \(images.count))")
        for image in images {
            try expect(image.image?.size.width ?? 0 > 0 && image.image?.size.height ?? 0 > 0, "\(label): decoded attachment has nonzero image dimensions")
            try expect(image.bounds.width > 0 && image.bounds.height > 0 && image.bounds.width <= viewport.width + 1, "\(label): attachment has visible bounds within the reading width")
        }
        let manager = try require(surface.text.layoutManager, "\(label): native layout manager exists")
        let container = try require(surface.text.textContainer, "\(label): native text container exists")
        manager.ensureLayout(for: container)
        try expect(manager.numberOfGlyphs > 0 && manager.usedRect(for: container).height > 0, "\(label): native glyph layout has visible content")
    }

    private static func clickLink(_ reference: String, _ surface: Surface) throws {
        let storage = try require(surface.text.textStorage, "Link test has attributed text storage")
        var found: (Any, Int)?
        storage.enumerateAttribute(.link, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            if let value, (value as? String ?? (value as? URL)?.absoluteString) == reference {
                found = (value, range.location); stop.pointee = true
            }
        }
        let link = try require(found, "Rendered text retains link \(reference)")
        let handled = surface.text.delegate?.textView?(surface.text, clickedOnLink: link.0, at: link.1)
        try expect(handled == true, "Native text delegate handles \(reference)")
    }

    private static func scroll(_ surface: Surface, to fraction: Double) {
        let maxY = max(0, surface.text.frame.height - surface.scroll.contentView.bounds.height)
        surface.scroll.contentView.scroll(to: NSPoint(x: 0, y: maxY * fraction))
        surface.scroll.reflectScrolledClipView(surface.scroll.contentView)
        drain(0.025)
    }

    private static func textOffsetIsVisible(_ offset: Int, on surface: Surface) -> Bool {
        guard let container = surface.text.textContainer, let manager = surface.text.layoutManager,
              offset >= 0, offset < (surface.text.string as NSString).length else { return false }
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: offset, length: 1), actualCharacterRange: nil)
        var rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
        rect.origin.y += surface.text.textContainerOrigin.y
        return rect.maxY >= surface.scroll.contentView.bounds.minY - 80 && rect.minY <= surface.scroll.contentView.bounds.maxY
    }

    private static func anchorDiagnostics(_ offset: Int, on surface: Surface) -> String {
        guard let container = surface.text.textContainer, let manager = surface.text.layoutManager else { return "no layout" }
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: offset, length: 1), actualCharacterRange: nil)
        let rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
        return "offset=\(offset), glyphY=\(rect.minY + surface.text.textContainerOrigin.y), clip=\(surface.scroll.contentView.bounds), document=\(surface.text.frame), container=\(container.containerSize)"
    }

    private static func attachments(_ text: NSTextView) -> [NSTextAttachment] {
        guard let storage = text.textStorage else { return [] }
        var result: [NSTextAttachment] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
            if let value = value as? NSTextAttachment { result.append(value) }
        }
        return result
    }

    private static func imageReferences(in data: Data) -> Int {
        let source = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .utf16) ?? ""
        let pattern = #"(?i)<(?:[a-z_][\w.-]*:)?(?:img|image)\b"#
        return (try? NSRegularExpression(pattern: pattern).numberOfMatches(in: source, range: NSRange(source.startIndex..., in: source))) ?? 0
    }

    private static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }

    private static func drain(_ interval: TimeInterval = 0.065) {
        let deadline = Date(timeIntervalSinceNow: interval)
        // A single font/layout event can outlast the interval.  Also wait for a
        // main-queue marker, so the chapter's scheduled layout cannot remain
        // queued merely because that first event consumed the entire budget.
        var reachedMainQueue = false
        DispatchQueue.main.async { reachedMainQueue = true }
        let timeout = Date(timeIntervalSinceNow: max(5, interval))
        while (Date() < deadline || !reachedMainQueue) && Date() < timeout {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
        precondition(reachedMainQueue, "The native main queue did not finish pending reader layout within five seconds")
    }

    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        checks += 1
        if try !condition() { throw failure(message) }
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw failure(message) }
        return value
    }

    private static func failure(_ message: String) -> NSError {
        NSError(domain: "EPUBReaderWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }

    /// All fixture words, images and archive bytes are generated by this test.
    private static func fixture(_ name: String, firstChapter: String? = nil, navigation: String? = nil,
                                imageSize: NSSize = NSSize(width: 280, height: 420)) throws -> URL {
        let container = "<container xmlns=\"urn:oasis:names:tc:opendocument:xmlns:container\"><rootfiles><rootfile full-path=\"OPS/book.opf\" media-type=\"application/oebps-package+xml\"/></rootfiles></container>"
        let opf = """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Workflow Fixture</dc:title><dc:creator>Workflow Author</dc:creator><dc:identifier id="id">urn:workflow:test</dc:identifier></metadata><manifest>
        <item id="cover-page" href="cover.xhtml" media-type="application/xhtml+xml"/><item id="one" href="text/one.xhtml" media-type="application/xhtml+xml"/><item id="two" href="text/two.xhtml" media-type="application/xhtml+xml"/><item id="end" href="text/end.xhtml" media-type="application/xhtml+xml"/><item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/></manifest><spine><itemref idref="cover-page"/><itemref idref="one"/><itemref idref="two"/><itemref idref="end"/></spine></package>
        """
        func html(_ body: String) -> String {
            "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>HIDDEN_HEAD_TITLE</title><script>HIDDEN_SCRIPT</script><style>body { color: red; }</style></head><body>\(body)</body></html>"
        }
        let cover = html("<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\" width=\"280\" height=\"420\"><image width=\"280\" height=\"420\" xlink:href=\"images/cover.png\"/></svg>")
        var one = "<h1 id=\"start\">第一章 长正文</h1><p><a href=\"two.xhtml#target\">跳到第二章目标</a> <a href=\"#later\">本章后半段</a> <a href=\"https://example.invalid/blocked\">外部链接</a></p><img src=\"../images/cover.png\" alt=\"合成插图\"/>"
        for index in 0..<220 {
            if index == 120 { one += "<h2 id=\"later\">第一章后半段目标</h2>" }
            one += "<p>正文段落 \(String(format: "%03d", index))：这是完全合成的阅读器回归测试正文，使用唯一序号确认章节与位置正确。换行、标点和表情😀都应保留，并能够在调整窗口宽度后继续阅读。</p>"
        }
        var two = "<h1>第二章 重复引文</h1><p><a href=\"one.xhtml#later\">返回第一章目标</a></p>"
        for index in 0..<220 {
            if index == 100 { two += "<h2 id=\"target\">第二章定位目标</h2>" }
            two += "<p>这段重复文字专门验证阅读记忆：完全相同的引文会在章节中反复出现，恢复时必须结合文本偏移，才能回到读者离开的那一段。每一行都属于合成测试材料。</p>"
        }
        let nav = "<html xmlns=\"http://www.w3.org/1999/xhtml\" xmlns:epub=\"http://www.idpf.org/2007/ops\"><body><nav epub:type=\"toc\"><ol><li><a href=\"cover.xhtml\">封面</a></li><li><a href=\"text/one.xhtml\">第一章</a></li><li><a href=\"text/two.xhtml\">第二章</a></li><li><a href=\"text/end.xhtml\">结尾</a></li></ol></nav></body></html>"
        let bitmap = try require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(imageSize.width), pixelsHigh: Int(imageSize.height),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0), "Fixture image bitmap is available")
        let pixels = try require(bitmap.bitmapData, "Fixture image has pixel storage")
        for y in 0..<bitmap.pixelsHigh {
            for x in 0..<bitmap.pixelsWide {
                let offset = y * bitmap.bytesPerRow + x * 4
                pixels[offset] = 30; pixels[offset + 1] = UInt8(60 + y % 100); pixels[offset + 2] = 110; pixels[offset + 3] = 255
            }
        }
        let png = try require(bitmap.representation(using: .png, properties: [:]), "Fixture image encodes as PNG")
        return try writeZIP(name, [
            ("mimetype", Data("application/epub+zip".utf8)), ("META-INF/container.xml", Data(container.utf8)),
            ("OPS/book.opf", Data(opf.utf8)), ("OPS/cover.xhtml", Data(cover.utf8)),
            ("OPS/text/one.xhtml", Data((firstChapter ?? html(one)).utf8)), ("OPS/text/two.xhtml", Data(html(two).utf8)),
            ("OPS/text/end.xhtml", Data(html("<h1>结尾</h1><p>合成书已经完整读完。</p>").utf8)),
            ("OPS/nav.xhtml", Data((navigation ?? nav).utf8)), ("OPS/images/cover.png", png)
        ])
    }

    private static func writeZIP(_ name: String, _ entries: [(String, Data)]) throws -> URL {
        var bytes = Data(), central = Data()
        for (path, contents) in entries {
            let name = Data(path.utf8), offset = UInt32(bytes.count), crc = crc32(contents), size = UInt32(contents.count)
            bytes.workflowLE(UInt32(0x04034b50)); bytes.workflowLE(UInt16(20)); bytes.workflowLE(UInt16(0x0800)); bytes.workflowLE(UInt16(0)); bytes.workflowLE(UInt16(0)); bytes.workflowLE(UInt16(0))
            bytes.workflowLE(crc); bytes.workflowLE(size); bytes.workflowLE(size); bytes.workflowLE(UInt16(name.count)); bytes.workflowLE(UInt16(0)); bytes.append(name); bytes.append(contents)
            central.workflowLE(UInt32(0x02014b50)); central.workflowLE(UInt16(20)); central.workflowLE(UInt16(20)); central.workflowLE(UInt16(0x0800)); central.workflowLE(UInt16(0)); central.workflowLE(UInt16(0)); central.workflowLE(UInt16(0))
            central.workflowLE(crc); central.workflowLE(size); central.workflowLE(size); central.workflowLE(UInt16(name.count)); central.workflowLE(UInt16(0)); central.workflowLE(UInt16(0)); central.workflowLE(UInt16(0)); central.workflowLE(UInt16(0)); central.workflowLE(UInt32(0)); central.workflowLE(offset); central.append(name)
        }
        let centralOffset = UInt32(bytes.count); bytes.append(central)
        bytes.workflowLE(UInt32(0x06054b50)); bytes.workflowLE(UInt16(0)); bytes.workflowLE(UInt16(0)); bytes.workflowLE(UInt16(entries.count)); bytes.workflowLE(UInt16(entries.count)); bytes.workflowLE(UInt32(central.count)); bytes.workflowLE(centralOffset); bytes.workflowLE(UInt16(0))
        let url = root.appendingPathComponent(name)
        try bytes.write(to: url)
        return url
    }

    private static func crc32(_ data: Data) -> UInt32 {
        var value = UInt32.max
        for byte in data {
            value ^= UInt32(byte)
            for _ in 0..<8 { value = value & 1 == 0 ? value >> 1 : (value >> 1) ^ 0xedb88320 }
        }
        return ~value
    }
}

private extension Data {
    mutating func workflowLE<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
