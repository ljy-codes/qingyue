import AppKit

/// Real text views and layout managers cover both mode routing and restored
/// scroll positions. The fixture has no credentials or system file panels.
@main
struct ReaderPresentationWorkflowTests {
    private static var checks = 0
    private static var suites: [String] = []
    private static let json = "{\n  \"name\": \"完整 JSON 😀\",\n  \"enabled\": true\n}"

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-presentation-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let keys: Set<String> = ["positions", "recent", "readingWidth", "readingFont", "homeRhythm", "restoreSession"]
        let before = UserDefaults.standard.dictionaryRepresentation().filter { keys.contains($0.key) }
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            suites.forEach { UserDefaults(suiteName: $0)?.removePersistentDomain(forName: $0) }
            try? FileManager.default.removeItem(at: root)
        }
        print("RUN short JSON explicit preview at end anchor")
        try shortPreview(root)
        print("RUN ordinary open clamps legacy editor pixel positions")
        try restoredEditorPixels(root)
        print("RUN restored end anchors and legacy preview modes")
        try restoredModes(root)
        print("RUN homepage modes, existing tabs, long/short views and resize")
        try homepageAndTabs(root)
        print("RUN homepage file choices, batch opening and quick existing tabs")
        try homepageOpenEntrypoints(root)
        print("RUN TXT source-faithful preview layout and read-only editing boundaries")
        try plainTextPreview(root)
        print("RUN two-space Tab typing and literal tab geometry across font sizes")
        try twoColumnTabs(root)
        print("RUN JSON and Markdown preview formatting boundaries")
        try readOnlyPreviewEntrypoints(root)
        let after = UserDefaults.standard.dictionaryRepresentation().filter { keys.contains($0.key) }
        try expect(NSDictionary(dictionary: before).isEqual(to: after), "presentation workflows never write production application preferences")
        print("ReaderPresentationWorkflowTests: \(checks) checks passed")
    }

    private static func defaults(_ name: String) -> UserDefaults {
        let suite = "qingyue-presentation-" + name + "-" + UUID().uuidString
        suites.append(suite)
        let value = UserDefaults(suiteName: suite)!
        value.set(true, forKey: "restoreSession")
        value.set(true, forKey: "recoveryEnabled")
        value.set(false, forKey: "followSystemAppearance")
        value.set(true, forKey: "dark")
        value.set(680.0, forKey: "readingWidth")
        value.set(14.0, forKey: "fontSize")
        return value
    }

    private static func shortPreview(_ base: URL) throws {
        let root = base.appendingPathComponent("short")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("four-lines.json")
        try Data(json.utf8).write(to: url)
        let reader = ReaderWindow(supportDirectory: root.appendingPathComponent("Support"), defaults: defaults("short"), createsInitialDocument: false)
        try wait("empty workspace restoration") { !reader.isRestoringForTests }
        reader.openURLs([url])
        try opened(reader, url)
        try expect(!isReading(reader), "direct JSON open starts with its full editable source")
        let editor = try editor(reader)
        editor.setSelectedRange(NSRange(location: json.utf16.count - 1, length: 0))
        reader.toggleReading(nil)
        try expect(isReading(reader), "an explicit user action can still preview JSON")
        let preview = try preview(reader)
        try expect(preview.string == json, "JSON preview retains all four source lines")
        try exactAnchor(reader, in: preview, source: json.utf16.count - 1, display: json.utf16.count - 1, context: "closing-brace preview")
        try readableBounds(preview, short: true, context: "manual end-anchor preview")
        for cycle in 0..<3 {
            reader.toggleReading(nil)
            try expect(!isReading(reader) && editor.string == json, "returning to edit retains the complete source on cycle \(cycle)")
            try readableBounds(editor, short: true, context: "short source editing")
            let previousAnchor = cycle == 0 ? json.utf16.count - 1 : json.utf16.count
            try exactAnchor(reader, in: editor, source: previousAnchor, display: previousAnchor, context: "editing preserves the selected source anchor")
            editor.setSelectedRange(NSRange(location: json.utf16.count, length: 0))
            reader.toggleReading(nil)
            try exactAnchor(reader, in: preview, source: json.utf16.count, display: json.utf16.count, context: "explicit EOF preview")
            try readableBounds(preview, short: true, context: "repeated EOF preview")
        }
        for size in [NSSize(width: 900, height: 620), NSSize(width: 1250, height: 820), NSSize(width: 860, height: 560)] {
            reader.window?.setContentSize(size)
            reader.window?.contentView?.layoutSubtreeIfNeeded()
            pump(0.04)
            try exactAnchor(reader, in: preview, source: json.utf16.count, display: json.utf16.count, context: "resizing preserves EOF")
            try readableBounds(preview, short: true, context: "short preview after resize")
        }
        try expect(try Data(contentsOf: url) == Data(json.utf8), "preview, edit and resize never rewrite JSON bytes")
        try expect(reader.confirmQuit(), "short preview session persists without a save panel")
    }

    private static func restoredEditorPixels(_ base: URL) throws {
        let root = base.appendingPathComponent("editor-pixels")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("old-position.json")
        try Data(json.utf8).write(to: url)
        let preferences = defaults("editor-pixels")
        let end = json.utf16.count
        preferences.set([url.path: [Double(end), 0, 0, 20_000, 20_000, 0, Double(end)]], forKey: "positions")
        let reader = ReaderWindow(supportDirectory: root.appendingPathComponent("Support"), defaults: preferences, createsInitialDocument: false)
        try wait("legacy editor-position workspace restoration") { !reader.isRestoringForTests }
        // Use ordinary file opening: neither home nor a pending source jump
        // should hide the independent stored-pixel restoration path.
        reader.openURLs([url])
        try opened(reader, url)
        let editor = try editor(reader)
        try expect(!isReading(reader) && editor.string == json, "ordinary opening restores the explicitly saved edit mode and full JSON")
        try readableBounds(editor, short: true, context: "legacy editor pixel origin 20000")
        try exactAnchor(reader, in: editor, source: end, display: end, context: "pixel clamp preserves EOF caret and source anchor")
        try expect(try Data(contentsOf: url) == Data(json.utf8), "clamping a legacy editing position leaves JSON bytes unchanged")
        try expect(reader.confirmQuit(), "legacy editor-position fixture persists without panels")
    }

    private static func restoredModes(_ base: URL) throws {
        let root = base.appendingPathComponent("restored")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let support = root.appendingPathComponent("Support")
        let jsonURL = root.appendingPathComponent("saved-preview.json")
        let markdownURL = root.appendingPathComponent("saved-preview.md")
        let markdown = "# 简短笔记\n\n这份短文档在末尾恢复，也应完整显示。\n"
        try Data(json.utf8).write(to: jsonURL)
        try Data(markdown.utf8).write(to: markdownURL)
        let jsonID = UUID(), markdownID = UUID()
        let entries = [
            WorkspaceEntry(id: jsonID, path: jsonURL.path, isReading: true, sourceAnchor: json.utf16.count - 1, selectionLocation: json.utf16.count - 1, selectionLength: 0, automaticKind: true, kindRaw: TextKind.json.rawValue, recoverDraft: true),
            WorkspaceEntry(id: markdownID, path: markdownURL.path, isReading: true, sourceAnchor: markdown.utf16.count, selectionLocation: markdown.utf16.count, selectionLength: 0, automaticKind: true, kindRaw: TextKind.markdown.rawValue, recoverDraft: true)
        ]
        let store = WorkspaceStore(root: support)
        try expect(store.saveAndWait(session: WorkspaceSession(entries: entries, activeID: jsonID), drafts: []).errors.isEmpty, "legacy preview session fixture is durable")
        let preferences = defaults("restored")
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: preferences)
        try wait("legacy session restoration") { !coordinator.reader.isRestoringForTests && coordinator.reader.documentCountForTests == 2 }
        coordinator.reader.showWindow(nil)
        coordinator.reader.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.06)
        try expect(isReading(coordinator.reader), "session restoration preserves an explicitly saved JSON preview mode")
        try expect(try preview(coordinator.reader).string == json, "restored JSON preview retains every source line")
        try exactAnchor(coordinator.reader, in: try preview(coordinator.reader), source: json.utf16.count - 1, display: json.utf16.count - 1, context: "restored JSON closing-brace anchor")
        try readableBounds(try preview(coordinator.reader), short: true, context: "restored JSON preview end anchor")
        coordinator.reader.toggleReading(nil)
        try expect(try editor(coordinator.reader).string == json, "editing after restored preview retains the complete source")
        try readableBounds(try editor(coordinator.reader), short: true, context: "editing after restored JSON preview")
        coordinator.reader.toggleReading(nil)
        try readableBounds(try preview(coordinator.reader), short: true, context: "explicit preview after legacy restore")
        coordinator.reader.nextTab(nil)
        try expect(isReading(coordinator.reader), "restored Markdown keeps its reading preview")
        let restoredMarkdown = try preview(coordinator.reader)
        try exactAnchor(coordinator.reader, in: restoredMarkdown, source: markdown.utf16.count, display: restoredMarkdown.string.utf16.count, context: "restored Markdown EOF anchor")
        try readableBounds(try preview(coordinator.reader), short: true, context: "restored short Markdown EOF anchor")
        try expect(coordinator.confirmQuit(), "restored mixed-mode workspace can persist cleanly")
        let restarted = ReadingHomeCoordinator(supportDirectory: support, defaults: preferences)
        try wait("second presentation restoration") { !restarted.reader.isRestoringForTests }
        restarted.reader.showWindow(nil)
        restarted.reader.previousTab(nil)
        pump(0.04)
        try expect(isReading(restarted.reader), "the next session also preserves the user's explicit JSON preview mode")
        try exactAnchor(restarted.reader, in: try preview(restarted.reader), source: json.utf16.count - 1, display: json.utf16.count - 1, context: "second restored JSON anchor")
        try readableBounds(try preview(restarted.reader), short: true, context: "second restored JSON preview")
        restarted.showHome()
        restarted.openLocation(path: jsonURL.path, sourceAnchor: json.utf16.count - 1)
        try opened(restarted.reader, jsonURL)
        try expect(!isReading(restarted.reader) && restarted.reader.documentCountForTests == 2, "a new homepage request applies edit-first while reusing the restored JSON tab")
        try exactAnchor(restarted.reader, in: try editor(restarted.reader), source: json.utf16.count - 1, display: json.utf16.count - 1, context: "homepage JSON request preserves its requested anchor")
        try readableBounds(try editor(restarted.reader), short: true, context: "homepage request after restored JSON preview")
        try expect(try Data(contentsOf: jsonURL) == Data(json.utf8) && Data(contentsOf: markdownURL) == Data(markdown.utf8), "session policy and restore never rewrite original source files")
        try expect(restarted.confirmQuit(), "second restored presentation session exits cleanly")
    }

    private static func homepageAndTabs(_ base: URL) throws {
        let root = base.appendingPathComponent("home")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let files: [(String, String, Bool)] = [
            ("settings.json", json, false),
            ("settings.jsonc", "{\n  // 保留注释\n  \"enabled\": true\n}", false),
            ("settings.yaml", "name: 示例\nenabled: true\n", false),
            ("settings.conf", "[reader]\nenabled=true\n", false),
            ("settings.toml", "[reader]\nenabled = true\n", false),
            ("notes.md", "# 读书笔记\n\n仍然默认阅读预览。\n", true)
        ]
        for (name, text, _) in files { try Data(text.utf8).write(to: root.appendingPathComponent(name)) }
        let preferences = defaults("home")
        let jsonURL = root.appendingPathComponent("settings.json")
        preferences.set([jsonURL.path: [0.0, 0, 0, 0, 20_000, 1, Double(json.utf16.count - 1)]], forKey: "positions")
        let coordinator = ReadingHomeCoordinator(supportDirectory: root.appendingPathComponent("Support"), defaults: preferences)
        try wait("homepage workspace restoration") { !coordinator.reader.isRestoringForTests }
        for (name, text, expectedReading) in files {
            let url = root.appendingPathComponent(name)
            coordinator.openLocation(path: url.path, sourceAnchor: text.utf16.count - 1)
            try opened(coordinator.reader, url)
            try expect(isReading(coordinator.reader) == expectedReading, "homepage chooses the expected default mode for " + name)
            let view: NSTextView = expectedReading ? try preview(coordinator.reader) : try editor(coordinator.reader)
            try readableBounds(view, short: true, context: "homepage end anchor for " + name)
            let count = coordinator.reader.documentCountForTests
            coordinator.reader.toggleReading(nil)
            coordinator.showHome()
            coordinator.openLocation(path: url.path, sourceAnchor: 0)
            try opened(coordinator.reader, url)
            try expect(isReading(coordinator.reader) == expectedReading && coordinator.reader.documentCountForTests == count, "homepage reuses an existing tab while applying the chosen mode for " + name)
        }

        let longURL = root.appendingPathComponent("long.md")
        let long = (0..<180).map { "## 第 \($0) 节\n\n长文档的位置与短文档布局相互独立。😀\n\n" }.joined()
        try Data(long.utf8).write(to: longURL)
        coordinator.openLocation(path: longURL.path, sourceAnchor: long.utf16.count * 4 / 5)
        try opened(coordinator.reader, longURL)
        let preview = try preview(coordinator.reader)
        try readableBounds(preview, short: false, context: "long document at a late anchor")
        let longOrigin = try require(preview.enclosingScrollView, "long reading view has a viewport").contentView.bounds.origin.y
        try expect(longOrigin > 0, "long-document fixture actually reaches a nonzero scroll position")
        for _ in 0..<3 {
            coordinator.openLocation(path: jsonURL.path, sourceAnchor: json.utf16.count - 1)
            try opened(coordinator.reader, jsonURL)
            try expect(!isReading(coordinator.reader), "returning from a long document opens JSON for editing")
            coordinator.reader.toggleReading(nil)
            try readableBounds(preview, short: true, context: "long to short preview transition")
            coordinator.openLocation(path: longURL.path, sourceAnchor: long.utf16.count / 2)
            try opened(coordinator.reader, longURL)
            for size in [NSSize(width: 900, height: 600), NSSize(width: 1250, height: 820)] {
                coordinator.reader.window?.setContentSize(size)
                coordinator.reader.window?.contentView?.layoutSubtreeIfNeeded()
                pump(0.04)
                try readableBounds(preview, short: false, context: "long preview after resize")
            }
        }
        for (name, text, _) in files { try expect(try Data(contentsOf: root.appendingPathComponent(name)) == Data(text.utf8), "routing and mode changes preserve original bytes for " + name) }
        try expect(try Data(contentsOf: longURL) == Data(long.utf8), "long-document switching and resize preserve original Markdown")
        try expect(coordinator.confirmQuit(), "multi-tab presentation workspace persists without panels")
    }

    private static func homepageOpenEntrypoints(_ base: URL) throws {
        let root = base.appendingPathComponent("home-entrypoints")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let chosenURL = root.appendingPathComponent("chosen.json")
        let batchURL = root.appendingPathComponent("batch.json")
        let markdownURL = root.appendingPathComponent("chosen.md")
        let markdown = "# 原生文件选择\n\nMarkdown 仍从首页进入阅读。\n"
        for url in [chosenURL, batchURL] { try Data(json.utf8).write(to: url) }
        try Data(markdown.utf8).write(to: markdownURL)
        let preferences = defaults("home-entrypoints")
        let end = json.utf16.count - 1
        preferences.set([
            chosenURL.path: [Double(end), 0, 0, 0, 20_000, 1, Double(end)],
            batchURL.path: [Double(end), 0, 0, 0, 20_000, 1, Double(end)]
        ], forKey: "positions")
        let coordinator = ReadingHomeCoordinator(supportDirectory: root.appendingPathComponent("Support"), defaults: preferences)
        let reader = coordinator.reader
        try wait("homepage entrypoints workspace restoration") { !reader.isRestoringForTests }

        coordinator.showHome()
        coordinator.chooseFiles = { [chosenURL] }
        coordinator.openDocument()
        try opened(reader, chosenURL)
        try expect(!isReading(reader) && (try editor(reader)).string == json, "homepage file choice overrides a legacy JSON preview preference with editable source")
        try expect(reader.documentCountForTests == 1 && coordinator.home.window?.isVisible == false, "successful homepage file choice activates exactly one document")
        try exactAnchor(reader, in: try editor(reader), source: end, display: end, context: "file choice preserves the saved JSON source position")
        try readableBounds(try editor(reader), short: true, context: "homepage file choice with legacy JSON preview position")

        reader.toggleReading(nil)
        try preview(reader).setSelectedRange(NSRange(location: json.utf16.count, length: 0))
        try expect(isReading(reader), "file-choice fixture has an explicitly previewed existing JSON tab")
        coordinator.showHome()
        coordinator.openDocument()
        try opened(reader, chosenURL)
        try expect(!isReading(reader) && reader.documentCountForTests == 1, "choosing an already previewed JSON tab from home applies edit-first without duplicating it")
        try exactAnchor(reader, in: try editor(reader), source: json.utf16.count, display: json.utf16.count, context: "repeated file choice retains the preview EOF source position")

        reader.toggleReading(nil)
        coordinator.showHome()
        let batchAlias = root.appendingPathComponent("batch-alias.json")
        try FileManager.default.createSymbolicLink(at: batchAlias, withDestinationURL: batchURL)
        reader.openURLs([chosenURL, batchURL, batchAlias, batchURL])
        // The first URL is already open, so its activation hides Home before
        // the second URL's asynchronous read finishes. Its request must retain
        // the origin captured for the whole batch.
        try expect(coordinator.home.window?.isVisible == false && reader.window?.representedURL == chosenURL && !isReading(reader), "the existing first batch item hides home and opens for editing synchronously")
        try opened(reader, batchURL)
        try expect(!isReading(reader) && reader.documentCountForTests == 2 && (try editor(reader)).string == json, "later batch items retain home edit-first even after the first activation hides home")
        try exactAnchor(reader, in: try editor(reader), source: end, display: end, context: "later batch JSON keeps its saved source position")
        try readableBounds(try editor(reader), short: true, context: "later homepage batch JSON with legacy preview position")

        reader.toggleReading(nil)
        try preview(reader).setSelectedRange(NSRange(location: json.utf16.count, length: 0))
        let quickJSON = try require(reader.homeQuickItems.first { $0.isOpen && $0.subtitle == batchURL.path && $0.id.hasPrefix("tab:") }, "home quick items expose the existing JSON tab identity")
        coordinator.showHome()
        reader.homeActivateQuickItem(quickJSON.id)
        try opened(reader, batchURL)
        try expect(!isReading(reader) && reader.documentCountForTests == 2, "homepage quick existing-tab selection applies edit-first and retains its original buffer")
        try exactAnchor(reader, in: try editor(reader), source: json.utf16.count, display: json.utf16.count, context: "quick JSON activation retains the preview EOF source position")
        reader.toggleReading(nil)
        reader.homeActivateQuickItem(quickJSON.id)
        try expect(isReading(reader) && reader.documentCountForTests == 2, "quick selection outside home preserves the user's explicit JSON preview mode")
        reader.openURLs([batchAlias])
        try expect(isReading(reader) && reader.documentCountForTests == 2, "duplicate and alias batch requests leave no pending homepage mode on a later reader open")
        try readableBounds(try preview(reader), short: true, context: "explicit JSON preview after generic homepage entrypoints")

        preferences.set([markdownURL.path: [0.0, 0, 0, 0, 0, 0, 0]], forKey: "positions")
        coordinator.showHome()
        coordinator.chooseFiles = { [markdownURL] }
        coordinator.openDocument()
        try opened(reader, markdownURL)
        try expect(isReading(reader) && reader.documentCountForTests == 3, "homepage file choice keeps Markdown preview even when its legacy preference was editing")
        reader.toggleReading(nil)
        let quickMarkdown = try require(reader.homeQuickItems.first { $0.isOpen && $0.subtitle == markdownURL.path && $0.id.hasPrefix("tab:") }, "home quick items expose the existing Markdown tab identity")
        coordinator.showHome()
        reader.homeActivateQuickItem(quickMarkdown.id)
        try opened(reader, markdownURL)
        try expect(isReading(reader) && reader.documentCountForTests == 3, "homepage quick existing-tab selection keeps Markdown preview without a duplicate tab")

        let longURL = root.appendingPathComponent("long-settings.json")
        let longJSON = "{\n" + (0..<200).map { "  \"setting\($0)\": \($0)" }.joined(separator: ",\n") + "\n}"
        try Data(longJSON.utf8).write(to: longURL)
        let middle = (longJSON as NSString).range(of: "\"setting120\"").location
        coordinator.openLocation(path: longURL.path, sourceAnchor: middle)
        try opened(reader, longURL)
        reader.toggleReading(nil)
        try exactAnchor(reader, in: try preview(reader), source: middle, display: middle, context: "long JSON explicitly previews its middle source position")
        coordinator.showHome()
        coordinator.chooseFiles = { [longURL] }
        coordinator.openDocument()
        try opened(reader, longURL)
        try expect(!isReading(reader) && reader.documentCountForTests == 4, "homepage choosing long JSON reuses its original tab for editing")
        try exactAnchor(reader, in: try editor(reader), source: middle, display: middle, context: "file choice retains the long JSON middle preview position")
        reader.toggleReading(nil)
        let quickLong = try require(reader.homeQuickItems.first { $0.isOpen && $0.subtitle == longURL.path && $0.id.hasPrefix("tab:") }, "home quick items expose the long JSON tab identity")
        coordinator.showHome()
        reader.homeActivateQuickItem(quickLong.id)
        try opened(reader, longURL)
        try expect(!isReading(reader) && reader.documentCountForTests == 4, "homepage quick long-JSON selection reuses its original tab for editing")
        try exactAnchor(reader, in: try editor(reader), source: middle, display: middle, context: "quick activation retains the long JSON middle preview position")
        for url in [chosenURL, batchURL] { try expect(try Data(contentsOf: url) == Data(json.utf8), "generic homepage entrypoints never rewrite JSON source") }
        try expect(try Data(contentsOf: markdownURL) == Data(markdown.utf8), "generic homepage entrypoints never rewrite Markdown source")
        try expect(try Data(contentsOf: longURL) == Data(longJSON.utf8), "generic homepage entrypoints preserve the long JSON bytes")
        try expect(coordinator.confirmQuit(), "generic homepage entrypoint fixtures persist without system panels")
    }

    private static func plainTextPreview(_ base: URL) throws {
        let root = base.appendingPathComponent("plain-source-faithful")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("自有缩进与空行夹具.txt")
        let source = "alpha 中文 😀\n\tTabbed 中文 😀  \n    Spaced 中文 😀\n\n\n尾行    \n"
        let formatted = "alpha 中文 😀\n  Tabbed 中文 😀\n    Spaced 中文 😀\n\n尾行\n"
        try Data(source.utf8).write(to: url)
        let preferences = defaults("plain-source-faithful")
        preferences.set("Songti SC", forKey: "readingFont")
        preferences.set(22.0, forKey: "lineSpacing")
        preferences.set(32.0, forKey: "paragraphSpacing")
        preferences.set(520.0, forKey: "readingWidth")
        preferences.set("ink", forKey: ReadingRhythm.preferenceKey)
        let reader = ReaderWindow(supportDirectory: root.appendingPathComponent("Support"), defaults: preferences, createsInitialDocument: false)
        try wait("TXT workspace restoration") { !reader.isRestoringForTests }
        reader.openURLs([url]); try opened(reader, url)
        let editor = try editor(reader)
        try expect(!isReading(reader) && editor.string == source, "ordinary TXT opening retains all tabs, blank lines, spaces, CJK and emoji")
        let font = try require(editor.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont ?? editor.font, "TXT editor has its actual source font")
        let paragraph = editor.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle ?? editor.defaultParagraphStyle ?? NSParagraphStyle.default
        let probes = ["alpha", "Tabbed", "Spaced", "中文", "😀", "尾行"].map { (source as NSString).range(of: $0).location }
        let baseline = try probes.map { try glyphOrigin(editor, offset: $0) }
        let anchor = (source as NSString).range(of: "Spaced").location
        editor.setSelectedRange(NSRange(location: anchor, length: 0))
        reader.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: editor))
        let editorInset = editor.textContainerInset

        for cycle in 0..<3 {
            reader.toggleReading(nil)
            let preview = try preview(reader)
            try expect(isReading(reader) && preview.string == source && !preview.isEditable, "TXT preview preserves exact source whitespace without allowing editing on cycle \(cycle)")
            try exactAnchor(reader, in: preview, source: anchor, display: anchor, context: "TXT preview exact source position")
            let displayedFont = try require(preview.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont, "plain preview has a real ASCII font attribute")
            let displayedParagraph = try require(preview.textStorage?.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle, "plain preview has an explicit native paragraph style")
            try expect(NSFontManager.shared.traits(of: displayedFont).contains(.fixedPitchFontMask) && displayedFont.fontName == font.fontName && displayedFont.pointSize == font.pointSize, "TXT preview uses the same monospace source font and size instead of prose typography")
            try expect(displayedParagraph.lineSpacing == 0 && displayedParagraph.paragraphSpacing == 0 && displayedParagraph.paragraphSpacingBefore == 0, "TXT blank lines receive no invented paragraph or line spacing")
            try expect(displayedParagraph.tabStops.map(\.location) == paragraph.tabStops.map(\.location) && displayedParagraph.defaultTabInterval == paragraph.defaultTabInterval, "TXT preview retains the editor's shared two-column tab-stop policy")
            let previewScroll = try require(preview.enclosingScrollView, "TXT preview has its actual viewport")
            let fullWidth = max(100, previewScroll.contentSize.width - editorInset.width * 2)
            try expect(preview.textContainerInset == editorInset && abs((preview.textContainer?.containerSize.width ?? 0) - fullWidth) <= 1, "TXT preview keeps source margins and fills its viewport instead of a prose reading column")
            for (index, offset) in probes.enumerated() {
                let actual = try glyphOrigin(preview, offset: offset)
                try expect(abs(actual.x - baseline[index].x) <= 1 && abs(actual.y - baseline[index].y) <= 1, "TXT glyph indentation and line positions match actual editing for UTF-16 offset \(offset), cycle \(cycle)")
            }
            try previewRejectsFormatting(reader, url: url, source: source, context: "TXT preview cycle \(cycle)")
            try readableBounds(preview, short: true, context: "compact source-faithful TXT preview")
            reader.toggleReading(nil)
            try expect(!isReading(reader) && editor.string == source, "returning to TXT edit preserves the literal source")
            try exactAnchor(reader, in: editor, source: anchor, display: anchor, context: "TXT return to source editing")
            let organize = try require(views(reader.window?.contentView).compactMap { $0 as? NSButton }.first { $0.title == "整理 TXT" }, "TXT has an explicit organize action while editing")
            try expect(!organize.isHiddenOrHasHiddenAncestor && organize.isEnabled, "organize TXT returns only after explicitly entering editing")
        }

        // A completion queued from editing must not mutate a preview entered
        // before that completion returns to the main thread.
        reader.formatDocument(nil)
        reader.toggleReading(nil)
        pump(0.3)
        try expect(isReading(reader) && reader.homeOpenDocumentText[url.path] == source, "entering preview cancels a queued TXT formatting application")
        reader.toggleReading(nil)
        reader.formatDocument(nil)
        try wait("explicit TXT organize after returning to edit") { editor.string == formatted }
        try expect(!isReading(reader) && reader.window?.isDocumentEdited == true, "explicit editing can still organize TXT and mark only the buffer dirty")
        try expect(try Data(contentsOf: url) == Data(source.utf8), "explicit organization does not silently save the source file")
        reader.window?.makeFirstResponder(editor)
        reader.undoEdit(nil)
        try expect(editor.string == source && reader.window?.isDocumentEdited == false, "TXT organization is a single undoable edit and restores the original byte model")
        try expect(try Data(contentsOf: url) == Data(source.utf8), "all TXT preview and formatting-boundary checks preserve disk bytes")
        try expect(reader.confirmQuit(), "clean TXT layout fixture persists without a save panel")
    }

    private static func twoColumnTabs(_ base: URL) throws {
        let root = base.appendingPathComponent("two-column-tabs")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("自有两空格制表夹具.txt")
        let source = "alpha 中文 😀\n\tX-tab 中文 😀\n  X-two 中文 😀\n    X-four 中文 😀\n \tX-offset 中文 😀\n\t\tX-double 中文 😀\n\n尾行。\n"
        let bytes = Data(source.utf8)
        try bytes.write(to: url)
        let reader = ReaderWindow(supportDirectory: root.appendingPathComponent("Support"), defaults: defaults("two-column-tabs"), createsInitialDocument: false)
        try wait("two-column tab workspace restoration") { !reader.isRestoringForTests }
        reader.openURLs([url]); try opened(reader, url)
        let editor = try editor(reader)
        reader.window?.makeFirstResponder(editor)
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.insertTab(nil)
        try expect(editor.string == "  " + source && editor.selectedRange() == NSRange(location: 2, length: 0), "the real TXT editor inserts exactly two spaces when Tab is pressed")
        editor.insertBacktab(nil)
        try expect(editor.string == source && editor.selectedRange() == NSRange(location: 0, length: 0), "Shift-Tab removes that two-space indent and restores the original literal Tabs")
        try expect(reader.window?.isDocumentEdited == false && (try Data(contentsOf: url)) == bytes, "Tab followed by Shift-Tab leaves the original file and clean buffer unchanged")
        let anchor = (source as NSString).range(of: "X-offset").location
        editor.setSelectedRange(NSRange(location: anchor, length: 0))
        reader.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: editor))
        var advances: [CGFloat] = []
        for step in 0..<3 {
            if step == 1 { for _ in 0..<4 { reader.increaseFont(nil) } }
            if step == 2 { for _ in 0..<4 { reader.decreaseFont(nil) } }
            pump(0.35)
            let editingAdvance = try twoColumnGlyphs(editor, source: source, context: "editing font step \(step)")
            advances.append(editingAdvance)
            reader.toggleReading(nil)
            let preview = try preview(reader)
            let previewAdvance = try twoColumnGlyphs(preview, source: source, context: "preview font step \(step)")
            try expect(abs(previewAdvance - editingAdvance) <= 1, "editor and preview resolve literal Tabs to the same two-space width after a font change")
            try exactAnchor(reader, in: preview, source: anchor, display: anchor, context: "two-column tab preview font step \(step)")
            reader.toggleReading(nil)
            try expect(Data(editor.string.utf8) == bytes, "font and mode changes never expand literal Tabs in the source buffer")
            try exactAnchor(reader, in: editor, source: anchor, display: anchor, context: "two-column tab return to editing font step \(step)")
        }
        try expect(advances[1] > advances[0] + 1 && abs(advances[2] - advances[0]) <= 1, "two-column tab widths are recalculated for larger fonts and return with the original size")
        try expect(try Data(contentsOf: url) == bytes, "literal Tab display and font changes preserve original UTF-8 disk bytes")
        try expect(reader.confirmQuit(), "two-column Tab geometry fixture persists cleanly without rewriting the file")
    }

    private static func twoColumnGlyphs(_ view: NSTextView, source: String, context: String) throws -> CGFloat {
        try expect(Data(view.string.utf8) == Data(source.utf8), "literal Tab geometry retains unexpanded source text: " + context)
        let text = source as NSString
        let start = try glyphOrigin(view, offset: 0).x
        let tab = try glyphOrigin(view, offset: text.range(of: "X-tab").location).x
        let two = try glyphOrigin(view, offset: text.range(of: "X-two").location).x
        let four = try glyphOrigin(view, offset: text.range(of: "X-four").location).x
        let offsetTab = try glyphOrigin(view, offset: text.range(of: "X-offset").location).x
        let doubleTab = try glyphOrigin(view, offset: text.range(of: "X-double").location).x
        try expect(two > start && abs(tab - two) <= 1, "one existing Tab aligns with exactly two explicit spaces: " + context)
        try expect(abs(offsetTab - two) <= 1, "one space followed by a Tab advances to the next two-column stop: " + context)
        try expect(four > two + 1 && abs(doubleTab - four) <= 1, "two existing Tabs align with four unchanged explicit spaces: " + context)
        return two - start
    }

    private static func readOnlyPreviewEntrypoints(_ base: URL) throws {
        let root = base.appendingPathComponent("readonly-format-entrypoints")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fixtures = [("自有只读格式化.json", "{\"title\":\"中文 😀\",\"enabled\":true}\n"), ("自有只读格式化.md", "#   自有标题 😀\n\n普通正文\n\n\n尾段。\n")]
        let reader = ReaderWindow(supportDirectory: root.appendingPathComponent("Support"), defaults: defaults("readonly-format-entrypoints"), createsInitialDocument: false)
        try wait("read-only entrypoint workspace restoration") { !reader.isRestoringForTests }
        for (name, source) in fixtures {
            let url = root.appendingPathComponent(name)
            try Data(source.utf8).write(to: url)
            reader.openURLs([url]); try opened(reader, url)
            if !isReading(reader) { reader.toggleReading(nil) }
            try previewRejectsFormatting(reader, url: url, source: source, context: name)
            if name.hasSuffix(".md") {
                let markdownControls = views(reader.window?.contentView).filter { $0.accessibilityLabel() == "Markdown 编辑" }
                try expect(markdownControls.allSatisfy(\.isHiddenOrHasHiddenAncestor), "Markdown source-edit controls remain hidden in the reading preview")
                reader.insertMarkdownTableRow(nil); reader.toggleMarkdownTask(nil)
                try expect(isReading(reader) && reader.homeOpenDocumentText[url.path] == source, "direct Markdown source-edit selectors cannot mutate a preview")
            }
        }
        try expect(reader.confirmQuit(), "read-only formatting entrypoints leave clean buffers")
    }

    private static func previewRejectsFormatting(_ reader: ReaderWindow, url: URL, source: String, context: String) throws {
        let preview = try preview(reader)
        let displayed = preview.string, anchor = reader.sourceAnchorForTests
        reader.validateDocument(nil) // status refresh must not re-enable editing.
        let formattingButtons = views(reader.window?.contentView).compactMap { $0 as? NSButton }.filter { $0.title == "格式化" || $0.title.replacingOccurrences(of: " ", with: "") == "整理TXT" }
        try expect(!formattingButtons.isEmpty && formattingButtons.allSatisfy { $0.isHiddenOrHasHiddenAncestor && !$0.isEnabled }, "preview hides and disables format/organize controls after status refresh: " + context)
        let command = NSMenuItem(title: "格式化 / 整理文本", action: #selector(ReaderWindow.formatDocument(_:)), keyEquivalent: "")
        try expect(!reader.validateMenuItem(command), "generic format menu is unavailable while previewing: " + context)
        reader.formatDocument(nil); reader.formatJSON(nil)
        pump(0.1)
        try expect(isReading(reader) && !preview.isEditable, "direct formatting never switches a preview back into editing: " + context)
        try expect(preview.string == displayed && reader.homeOpenDocumentText[url.path] == source && reader.sourceAnchorForTests == anchor, "direct preview formatting preserves displayed text, source and anchor: " + context)
        try expect(reader.window?.isDocumentEdited == false && (try Data(contentsOf: url)) == Data(source.utf8), "preview commands leave both buffer and original bytes clean: " + context)
    }

    private static func glyphOrigin(_ view: NSTextView, offset: Int) throws -> NSPoint {
        let manager = try require(view.layoutManager, "TXT view has a real layout manager")
        let container = try require(view.textContainer, "TXT view has a real text container")
        manager.ensureLayout(for: container)
        let glyph = manager.glyphIndexForCharacter(at: offset)
        let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let position = manager.location(forGlyphAt: glyph)
        return NSPoint(x: line.minX + position.x, y: line.minY + position.y)
    }

    private static func exactAnchor(_ reader: ReaderWindow, in view: NSTextView, source: Int, display: Int, context: String) throws {
        try expect(reader.sourceAnchorForTests == source && view.selectedRange() == NSRange(location: display, length: 0), "scroll clamping preserves the exact source anchor and caret: " + context)
    }

    private static func readableBounds(_ view: NSTextView, short: Bool, context: String) throws {
        let manager = try require(view.layoutManager, "displayed text has a layout manager")
        let container = try require(view.textContainer, "displayed text has a text container")
        let scroll = try require(view.enclosingScrollView, "displayed text has a viewport")
        let count = view.string.utf16.count
        try expect(count > 0 && !view.isHiddenOrHasHiddenAncestor, "document text is visible: " + context)
        manager.ensureLayout(forCharacterRange: NSRange(location: 0, length: count))
        let used = manager.usedRect(for: container)
        let naturalHeight = max(used.maxY, manager.extraLineFragmentRect.maxY) + view.textContainerInset.height * 2
        let maximumOrigin = max(0, naturalHeight - scroll.contentSize.height)
        let origin = scroll.contentView.bounds.minY
        print("GEOMETRY \(context): origin=\(origin), natural=\(naturalHeight), viewport=\(scroll.contentSize.height), frame=\(view.frame.height)")
        try expect(origin >= -1 && origin <= maximumOrigin + 1, "scroll origin stays within actual laid-out content: " + context)
        let textRect = used.offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
        try expect(view.visibleRect.intersects(textRect), "the viewport never contains a blank page: " + context)
        if short {
            let last = (view.string as NSString).rangeOfCharacter(from: CharacterSet.whitespacesAndNewlines.inverted, options: .backwards).location
            let visible = view.visibleRect.insetBy(dx: -1, dy: -1)
            for location in [0, last] {
                let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
                let rect = manager.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
                try expect(visible.contains(rect), "short document first and last lines remain visible together: " + context)
            }
        }
    }

    private static func opened(_ reader: ReaderWindow, _ url: URL) throws {
        try wait("open " + url.lastPathComponent) { reader.window?.representedURL?.standardizedFileURL == url.standardizedFileURL }
        reader.showWindow(nil)
        reader.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.05)
    }
    private static func views(_ view: NSView?) -> [NSView] { guard let view else { return [] }; return [view] + view.subviews.flatMap { views($0) } }
    private static func isReading(_ reader: ReaderWindow) -> Bool { views(reader.window?.contentView).compactMap { $0 as? ReadingTextView }.contains { !$0.isHiddenOrHasHiddenAncestor } }
    private static func editor(_ reader: ReaderWindow) throws -> EditorTextView { try require(views(reader.window?.contentView).compactMap { $0 as? EditorTextView }.first, "source editor is available") }
    private static func preview(_ reader: ReaderWindow) throws -> ReadingTextView { try require(views(reader.window?.contentView).compactMap { $0 as? ReadingTextView }.first, "reading preview is available") }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw error(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw error(message) }; checks += 1 }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() {
            guard Date() < deadline else { throw error("Timed out: " + description) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func pump(_ seconds: TimeInterval) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
    private static func error(_ message: String) -> NSError { NSError(domain: "ReaderPresentationWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
