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
