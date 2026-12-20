import AppKit
import Foundation

/// Uses generated files and an isolated defaults domain; never edits user files.
@main
struct FormattingWorkflowTests {
    private static var checks = 0
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-format-ui-" + UUID().uuidString)
        let support = root.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = ReaderDefaults.make(supportDirectory: support)
        let theme = ReaderTheme(id: .classic, dark: true)
        let panel = TableSizePanel(theme: theme)
        panel.window?.contentView?.layoutSubtreeIfNeeded()
        let table = try require(MarkdownTableEditing.table(in: panel.template, at: 2), "parse picker template")
        try expect(table.rows.count == 3 && table.columnCount == 3, "default grid includes header")
        let document = ReadingDocument.build(text: panel.template, kind: .markdown, palette: theme.palette, fontSize: 14, readingFontName: "", lineSpacing: 0)
        try expect(document.attributedText.string.contains("表头1") && document.attributedText.string.contains("表头3"), "Markdown table template renders as a table")
        try expect(document.segments.contains { $0.sourceRange.length == panel.template.utf16.count }, "Markdown table keeps a source mapping")
        let literalTXT = "| A | B |\n| --- | --- |\n| 1 | 2 |"
        let literalDocument = ReadingDocument.build(text: literalTXT, kind: .plain, palette: theme.palette, fontSize: 14, readingFontName: "", lineSpacing: 0)
        try expect(literalDocument.attributedText.string == literalTXT, "TXT table-looking text remains literal")
        defaults.set(false, forKey: "restoreSession"); defaults.set(false, forKey: "followSystemAppearance")
        defer { NSApp.windows.forEach { $0.orderOut(nil) }; ReaderDefaults.removeIsolatedDomain(for: support); try? FileManager.default.removeItem(at: root) }
        let md = "#   阅读笔记\n\n<div><svg xmlns=\"http://www.w3.org/2000/svg\" width=\"80\" height=\"40\"><rect width=\"80\" height=\"40\" fill=\"blue\"/></svg></div>\n\n##   下一章\n\n-   第一项\n-    第二项\n\n原有硬换行  \n下一行。\n"
        let txt = "这是复制后被截断的\n中文正文。\n\n第十章\n另一个段落。\n"
        let json = "{\"same\":900719925474099312345,\"same\":1.200E+009,\"s\":\"😀\\u4f60\",\"a\":[1,2]}"
        let documents = [("笔记.md", md), ("文章.txt", txt), ("数据.json", json), ("脚本.py", "print('x')  \n")]
        for (name, source) in documents { try Data(source.utf8).write(to: root.appendingPathComponent(name)) }
        let reader = ReaderWindow(supportDirectory: support, defaults: defaults, createsInitialDocument: false)
        try wait("restore") { !reader.isRestoringForTests }
        let window = try require(reader.window, "reader window")
        window.orderFront(nil)
        reader.openURLs([root.appendingPathComponent("笔记.md")])
        try wait("open Markdown") { window.representedURL?.lastPathComponent == "笔记.md" }
        let content = try require(window.contentView, "native content")
        let editor = try require(views(content).compactMap { $0 as? EditorTextView }.first, "editor")
        let format = try button("ReaderFormat", content)
        try expect(format.isHiddenOrHasHiddenAncestor, "read-only preview hides the complete formatting group")
        reader.formatDocument(nil); pump(0.1)
        try expect(editor.string == md, "format command cannot mutate a Markdown preview")
        reader.toggleReading(nil)
        for size in [NSSize(width: 1180, height: 760), NSSize(width: 860, height: 520)] {
            window.setContentSize(size); content.layoutSubtreeIfNeeded(); pump(0.03)
            let group = try require(views(content).first { $0.identifier?.rawValue == "ReaderFormatGroup" }, "format toolbar group")
            try expect(!format.isHiddenOrHasHiddenAncestor && format.frame.height == 32, "format remains visible at 32pt in \(size.width) width")
            try expect(group.bounds.contains(group.convert(format.bounds, from: format)), "format stays inside the measured toolbar group")
            let toolbar = try require(views(content).first { $0.identifier?.rawValue == "QingyueContextToolbar" }, "toolbar")
            try expect(toolbar.convert(group.bounds, from: group).maxY <= toolbar.bounds.maxY + 1, "variable toolbar rows contain the full formatting group")
        }
        try expect(format.toolTip?.contains("⌘⌥F") == true, "existing shortcut is discoverable on the command")
        window.makeFirstResponder(editor)
        let caret = (md as NSString).range(of: "下一章").location
        editor.setSelectedRange(NSRange(location: caret, length: 3))
        let expected = try TextFormatting.format(md, kind: "markdown")
        format.performClick(nil)
        try wait("format Markdown around inline SVG") { editor.string == expected }
        try expect(expected.contains("# 阅读笔记") && expected.contains("## 下一章") && expected.contains("- 第一项"), "button produces visible Markdown quality improvements")
        try expect(expected.contains("<div><svg") && expected.contains("原有硬换行  \n下一行。"), "SVG source and hard line breaks remain intact")
        try expect(window.isDocumentEdited, "format marks only the document buffer dirty")
        reader.undoEdit(nil)
        try expect(editor.string == md && !window.isDocumentEdited, "one undo restores all original bytes and the clean saved state")
        reader.redoEdit(nil)
        try expect(editor.string == expected, "one redo restores formatted output")
        reader.undoEdit(nil)
        reader.previewFormatting(nil)
        try interact(with: "FormattingPreview", reader: reader, apply: false, inspect: { panel in
            let output = try require(views(panel).compactMap { $0 as? NSTextView }.first, "diff text")
            try expect(output.string.contains("整理前：") && output.string.contains("整理后：") && output.string.contains("阅读笔记"), "preview includes complete affected-line context")
            try expect(output.bounds.width > 100, "preview lays out a usable native text viewport")
            try capture(panel, name: "formatting-preview")
        })
        try expect(editor.string == md && !window.isDocumentEdited, "cancelling preview preserves clean text")
        reader.openURLs([root.appendingPathComponent("文章.txt")])
        try wait("open TXT") { window.representedURL?.lastPathComponent == "文章.txt" }
        try expect(!views(content).contains { $0.accessibilityLabel() == "插入" && !$0.isHiddenOrHasHiddenAncestor }, "TXT insertion dropdown is removed")
        try expect(editor.string == txt, "TXT remains unchanged without table insertion")
        try interact(with: "FormattingOptions", reader: reader, apply: true, invoke: { reader.showFormattingOptions(nil) }) { panel in
            let join = try button("FormattingOption-joinWrappedLines", panel)
            try expect(join.state == .off, "article joining is off by default")
            join.state = .on
            try capture(panel, name: "formatting-options")
        }
        try expect(ReaderFormattingSettings.load(from: defaults).joinWrappedLines, "options persist only in the isolated preference domain")
        reader.formatDocument(nil)
        try interact(with: "FormattingPreview", reader: reader, apply: true)
        try expect(editor.string.contains("这是复制后被截断的中文正文。"), "explicit article option joins copied CJK lines after preview")
        try expect(editor.string.contains("\n第十章\n"), "article joining does not cross a chapter boundary")
        reader.undoEdit(nil)
        try expect(editor.string == txt && !window.isDocumentEdited, "article formatting is one cleanly undoable operation")
        reader.openURLs([root.appendingPathComponent("数据.json")])
        try wait("open JSON") { window.representedURL?.lastPathComponent == "数据.json" }
        try interact(with: "FormattingOptions", reader: reader, apply: true, invoke: { reader.showFormattingOptions(nil) }) { panel in
            let indent = try require(views(panel).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityIdentifier() == "FormattingIndentWidth" }, "JSON indentation option")
            indent.selectItem(at: 1)
        }
        let numberRange = (json as NSString).range(of: "900719925474099312345")
        editor.setSelectedRange(numberRange)
        reader.formatJSON(nil)
        try wait("legacy JSON uses the same asynchronous options") { editor.string != json }
        try expect(editor.string.contains("\n    \"same\":") && editor.string.contains("900719925474099312345") && editor.string.contains("1.200E+009"), "JSON keeps original lexemes with four-space indentation")
        try expect((editor.string as NSString).substring(with: editor.selectedRange()) == "900719925474099312345", "formatting retains the exact selected JSON token")
        reader.undoEdit(nil)
        try expect(editor.string == json && !window.isDocumentEdited, "legacy JSON command shares one-step undo")
        // Queue a result, then edit before the main-thread completion may apply.
        reader.formatDocument(nil)
        editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        editor.insertText(" ", replacementRange: editor.selectedRange())
        pump(0.35)
        try expect(editor.string == json + " ", "a stale formatting result cannot overwrite new input")
        reader.undoEdit(nil)
        reader.formatDocument(nil)
        reader.toggleReading(nil)
        pump(0.35)
        try expect(editor.string == json, "entering preview prevents a queued formatting result from changing source")
        reader.toggleReading(nil)
        reader.openURLs([root.appendingPathComponent("脚本.py")])
        try wait("open generic language") { window.representedURL?.lastPathComponent == "脚本.py" }
        try expect(format.title == "整理空白", "unsupported languages describe their actual capability")
        reader.formatDocument(nil)
        try interact(with: "FormattingPreview", reader: reader, apply: false)
        try expect(editor.string == "print('x')  \n" && !window.isDocumentEdited, "generic whitespace cleanup requires confirmation")
        let anchorSource = "{\"a\":[1,2,3],\"b\":\"target\"}"
        let anchorResult = try TextFormatting.analyze(anchorSource, kind: "json")
        let target = (anchorSource as NSString).range(of: "target").location
        try expect(FormattingPositionMapper.map(target, source: anchorSource, result: anchorResult) == (anchorResult.text as NSString).range(of: "target").location, "single-line JSON caret follows its original value through expanded whitespace")
        let spacedSource = "{\"x\":\"a  b\"}"
        let spacedResult = try TextFormatting.analyze(spacedSource, kind: "json")
        let spaces = (spacedSource as NSString).range(of: "  ")
        let mappedStart = FormattingPositionMapper.map(spaces.location, source: spacedSource, result: spacedResult)
        let mappedEnd = FormattingPositionMapper.map(NSMaxRange(spaces), source: spacedSource, result: spacedResult)
        try expect(mappedEnd - mappedStart == 2 && (spacedResult.text as NSString).substring(with: NSRange(location: mappedStart, length: 2)) == "  ", "formatting preserves a selection of significant spaces inside a JSON string")
        let emojiTable = "| a | xxxx |\n| --- | --- |\n| zzzzz | 😀 |"
        let emojiResult = try TextFormatting.analyze(emojiTable, kind: "markdown")
        let emojiRange = (emojiTable as NSString).range(of: "😀")
        let emojiStart = FormattingPositionMapper.map(emojiRange.location, source: emojiTable, result: emojiResult)
        let emojiEnd = FormattingPositionMapper.map(NSMaxRange(emojiRange), source: emojiTable, result: emojiResult, upstream: true)
        try expect((emojiResult.text as NSString).substring(with: NSRange(location: emojiStart, length: emojiEnd - emojiStart)) == "😀", "table alignment preserves the selected emoji without splitting UTF-16 pairs")
        let long = String(repeating: "中文😀e\u{301}\n", count: 12_000)
        let pager = FormattingPreviewPager(long)
        try expect(pager.ranges.count > 1 && pager.ranges.indices.map { pager.page($0) }.joined().utf8.elementsEqual(long.utf8), "paged preview retains every character and composed sequence")
        for (name, source) in documents {
            try expect(try Data(contentsOf: root.appendingPathComponent(name)) == Data(source.utf8), "all formatting paths preserve original disk bytes for " + name)
        }
        try expect(reader.confirmQuit(), "clean generated session exits without a save prompt")
        print("FormattingWorkflowTests: \(checks) checks passed")
    }
    private static func interact(with identifier: String, reader: ReaderWindow, apply: Bool, invoke: () -> Void = {}, inspect: @escaping (NSView) throws -> Void = { _ in }) throws {
        var completed = false, problem: Error?
        let timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            guard let panel = NSApp.windows.first(where: { $0.isVisible && $0.contentView?.accessibilityIdentifier() == identifier }), let content = panel.contentView else { return }
            timer.invalidate()
            do { try inspect(content); try button(apply ? "FormattingApply" : "FormattingCancel", content).performClick(nil) }
            catch { problem = error; NSApp.stopModal() }
            completed = true
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        invoke()
        try wait(identifier) { completed }
        if let problem { throw problem }
    }
    private static func capture(_ view: NSView, name: String) throws {
        view.layoutSubtreeIfNeeded(); view.displayIfNeeded()
        let bitmap = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds), "preview bitmap")
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try require(bitmap.representation(using: .png, properties: [:]), "preview PNG")
        let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/formatting-upgrade")
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        try data.write(to: output.appendingPathComponent(name + ".png"))
    }
    private static func button(_ identifier: String, _ root: NSView) throws -> NSButton {
        try require(views(root).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == identifier || $0.identifier?.rawValue == identifier }, "button " + identifier)
    }
    private static func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    private static func pump(_ seconds: TimeInterval) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
    private static func wait(_ detail: String, _ test: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 8)
        while !test() && Date() < deadline { pump(0.02) }
        try expect(test(), detail)
    }
    private static func require<T>(_ value: T?, _ detail: String) throws -> T {
        guard let value else { throw NSError(domain: "FormattingWorkflow", code: 1, userInfo: [NSLocalizedDescriptionKey: detail]) }; return value
    }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ detail: String) throws {
        guard try value() else { throw NSError(domain: "FormattingWorkflow", code: 1, userInfo: [NSLocalizedDescriptionKey: detail]) }; checks += 1
    }
}
