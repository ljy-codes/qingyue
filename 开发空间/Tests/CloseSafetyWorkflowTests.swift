import AppKit
import Foundation

/// Real ReaderWindow commands, actual NSAlert buttons and isolated persistence.
/// No injected close result or direct call to a private close implementation.
@main
struct CloseSafetyWorkflowTests {
    private static var checks = 0
    private static let app = NSApplication.shared
    private static var preferenceRoots = Set<URL>()

    private final class Answers {
        let titles: [String]
        var answered = 0
        var failure: String?
        var onPrompt: ((Int) -> Void)?
        private var seen = Set<ObjectIdentifier>()
        private var timer: Timer?
        init(_ titles: [String]) { self.titles = titles }
        func perform(_ action: () -> Void) throws {
            let deadline = Date(timeIntervalSinceNow: 8)
            timer = Timer(timeInterval: 0.015, repeats: true) { [self] _ in
                guard let modal = app.modalWindow else { return }
                if Date() > deadline {
                    failure = "The native close confirmation did not finish before its deadline"
                    app.abortModal(); return
                }
                let identity = ObjectIdentifier(modal)
                guard !seen.contains(identity) else { return }
                let buttons = allViews(modal.contentView).compactMap { $0 as? NSButton }
                guard answered < titles.count else {
                    failure = "An unexpected extra modal appeared after the expected close decisions"
                    app.abortModal(); return
                }
                if titles[answered] == "ABORT" {
                    seen.insert(identity); answered += 1; app.abortModal(); return
                }
                if let button = buttons.first(where: { $0.title == titles[answered] }) {
                    seen.insert(identity)
                    onPrompt?(answered)
                    answered += 1
                    button.performClick(nil)
                } else if Date() > deadline {
                    failure = "Expected modal button was missing: " + titles[answered]
                    app.abortModal()
                }
            }
            RunLoop.current.add(timer!, forMode: .common)
            RunLoop.current.add(timer!, forMode: .modalPanel)
            defer { timer?.invalidate(); timer = nil }
            action()
            if let failure { throw CloseSafetyWorkflowTests.error(failure) }
            try expect(answered == titles.count, "every expected native modal decision occurred: expected \(titles), answered \(answered)")
        }
    }

    static func main() throws {
        app.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        try expect(Bundle.main.bundleIdentifier != "local.xiaoyu.LightReader", "close tests do not use the production preference domain")
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        UserDefaults.standard.setVolatileDomain([
            "recent": [String](), "positions": [String: [Double]](), "fontSize": 14.0,
            "dark": true, "followSystemAppearance": false, "readingWidth": 680.0,
            "wrapping": true, "lineNumbers": true, "restoreSession": true,
            "recoveryEnabled": true, "excludedDraftPaths": [String]()
        ], forName: UserDefaults.argumentDomain)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-close-safety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer {
            preferenceRoots.forEach { ReaderDefaults.removeIsolatedDomain(for: $0) }
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            UserDefaults.standard.removePersistentDomain(forName: domain)
            try? FileManager.default.removeItem(at: root)
        }
        for origin in ["command", "keyboard", "file-menu", "context", "tab-x"] {
            print("RUN close entry: \(origin)")
            try singleClose(root.appendingPathComponent(origin), origin: origin)
        }
        try batchClose(root.appendingPathComponent("all-command"), origin: "all-command")
        try batchClose(root.appendingPathComponent("all-keyboard"), origin: "all-keyboard")
        try batchClose(root.appendingPathComponent("all-context"), origin: "all-context")
        try closeOthers(root.appendingPathComponent("others-command"), origin: "others-command")
        try closeOthers(root.appendingPathComponent("others-context"), origin: "others-context")
        try mixedBatch(root.appendingPathComponent("mixed"))
        try readingCancel(root.appendingPathComponent("reading-cancel"))
        try formalFile(root.appendingPathComponent("formal"))
        try lifecycle(root.appendingPathComponent("lifecycle"))
        try queuedAutosave(root.appendingPathComponent("queued"))
        print("CloseSafetyWorkflowTests: \(checks) checks passed")
    }

    private static func reader(at support: URL) throws -> (ReaderWindow, NSWindow) {
        preferenceRoots.insert(support)
        let reader = ReaderWindow(supportDirectory: support)
        let window = try require(reader.window, "reader window exists")
        reader.showWindow(nil); window.contentView?.layoutSubtreeIfNeeded()
        try wait("workspace restoration") { sourceEditor(window)?.isEditable == true }
        return (reader, window)
    }
    private static func insert(_ text: String, into window: NSWindow) throws {
        let editor = try require(sourceEditor(window), "source editor is available")
        window.makeFirstResponder(editor)
        editor.insertText(text, replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
        try expect(window.isDocumentEdited, "actual insertion marks the active buffer dirty")
    }
    private static func singleClose(_ support: URL, origin: String) throws {
        let (reader, window) = try reader(at: support)
        defer { window.orderOut(nil) }
        let text = "保留或确认丢弃 \(origin) 😀"
        try insert(text, into: window)
        let editor = try require(sourceEditor(window), "temporary editor exists")
        let selection = NSRange(location: 1, length: 2)
        editor.setSelectedRange(selection)
        let tab = try require(tabButtons(window).first, "temporary tab exists")
        let id = try require(tab.tabID, "temporary UUID exists")
        reader.automaticSaveUntitledDocumentsForTests()
        let draft = support.appendingPathComponent("Drafts/\(id.uuidString).json")
        try wait("draft before cancellation") { FileManager.default.fileExists(atPath: draft.path) }
        let before = try Data(contentsOf: draft)
        let cancel = Answers(["取消"])
        var reentrantStayed = false
        cancel.onPrompt = { _ in
            // A second close command arriving during NSAlert must not nest
            // another dialog or schedule a destructive action after cancel.
            reader.closeCurrent(nil)
            let quitBlocked = !reader.confirmQuit()
            window.performClose(nil)
            reentrantStayed = quitBlocked && window.isVisible && tabButtons(window).count == 1 && sourceEditor(window)?.string == text
        }
        try cancel.perform { dispatch(origin, reader: reader, window: window, tab: tab) }
        pump(0.06)
        try expect(reentrantStayed, "close reentrancy cannot remove a tab while a prompt is active")
        try expect(tabButtons(window).count == 1 && tabButtons(window).first?.tabID == id, "cancelling each close entry keeps the same UUID")
        try expect(sourceEditor(window)?.string == text && window.isDocumentEdited, "cancellation retains all temporary text and dirty state")
        try expect(sourceEditor(window)?.selectedRange() == selection, "cancellation retains the original selected range")
        try expect(FileManager.default.fileExists(atPath: draft.path), "cancelling close retains its recovery file")
        let retained = try JSONDecoder().decode(TextFile.RecoverySnapshot.self, from: Data(contentsOf: draft))
        let beforeSnapshot = try JSONDecoder().decode(TextFile.RecoverySnapshot.self, from: before)
        try expect(retained.id == id && retained.text == beforeSnapshot.text, "cancel does not replace or erase saved recovery text")
        try Answers(["丢弃临时文档"]).perform { dispatch(origin, reader: reader, window: window, tab: tab) }
        try wait("discard removes UUID draft") { !FileManager.default.fileExists(atPath: draft.path) }
        try expect(!window.isVisible, "confirmed last-tab close hides the reader window")
        try expect(reader.confirmQuit(), "discarded workspace can flush before relaunch")
        let (restored, restoredWindow) = try self.reader(at: support)
        defer { restoredWindow.orderOut(nil) }
        try expect(sourceEditor(restoredWindow)?.string.isEmpty == true, "confirmed temporary discard cannot be restored after relaunch")
        try expect(tabButtons(restoredWindow).allSatisfy { $0.tabID != id }, "discarded UUID does not reappear in a new session")
        try expect(restored.confirmQuit(), "blank restored session finishes persistence")
    }

    private static func dispatch(_ origin: String, reader: ReaderWindow, window: NSWindow, tab: DraggableTabButton) {
        switch origin {
        case "command": reader.closeCurrent(nil)
        case "keyboard": _ = keyEquivalent(reader, key: "w", modifiers: [.command])
        case "file-menu": _ = sendMenu(reader, title: "关闭当前标签")
        case "context": _ = sendContext(tab, title: "关闭此标签", reader: reader)
        case "tab-x":
            let close = tab.superview?.subviews.compactMap { $0 as? NSButton }.first { $0 !== tab && $0.title == "×" }
            close?.performClick(nil)
        default: fatalError("Unknown close entry")
        }
    }
    private static func batchClose(_ support: URL, origin: String) throws {
        print("RUN batch entry: \(origin)")
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        for index in 0..<3 { if index > 0 { reader.newDocument(nil) }; try insert("批量 \(index) 😀", into: window) }
        let original = tabButtons(window).compactMap(\.tabID)
        let context = try require(tabButtons(window).first, "batch context exists")
        reader.automaticSaveUntitledDocumentsForTests()
        try wait("all batch drafts") { draftIDs(support).count == 3 }
        let answers = Answers(["丢弃临时文档", "取消"])
        try answers.perform {
            if origin == "all-keyboard" { _ = keyEquivalent(reader, key: "w", modifiers: [.command, .shift]) }
            else if origin == "all-context" { _ = sendContext(context, title: "关闭全部标签", reader: reader) }
            else { reader.closeAllTabs(nil) }
        }
        pump(0.1)
        try expect(tabButtons(window).compactMap(\.tabID) == Array(original.prefix(2)), "batch cancellation stops later closes after the earlier explicit discard")
        try expect(sourceEditor(window)?.string == "批量 1 😀", "batch cancellation leaves the cancelled target active")
        try expect(draftIDs(support) == Set(original.prefix(2)), "batch discard removes only the first confirmed UUID draft")
        try expect(reader.confirmQuit(), "remaining batch contents save on quit without discard prompts")
        let restored = try load(support)
        try expect(restored.entries.map { $0.file.id } == Array(original.prefix(2)), "batch relaunch restores only unconfirmed documents in order")
        try expect(restored.entries.map { $0.file.text } == ["批量 0 😀", "批量 1 😀"], "batch relaunch retains both remaining texts")
    }

    private static func closeOthers(_ support: URL, origin: String) throws {
        print("RUN others entry: \(origin)")
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        try insert("保留标签", into: window)
        let keep = try require(tabButtons(window).first, "keep tab exists")
        for index in 1...2 { reader.newDocument(nil); try insert("其他 \(index)", into: window) }
        let ids = tabButtons(window).compactMap(\.tabID)
        keep.performClick(nil)
        reader.automaticSaveUntitledDocumentsForTests()
        try wait("other drafts saved") { draftIDs(support).count == 3 }
        try Answers(["丢弃临时文档", "取消"]).perform {
            if origin == "others-context" { _ = sendContext(keep, title: "关闭其他标签", reader: reader) }
            else { reader.closeOtherDocuments(nil) }
        }
        try expect(tabButtons(window).compactMap(\.tabID) == Array(ids.prefix(2)), "close others cancels without closing later targets or the keep tab")
        try expect(sourceEditor(window)?.string == "其他 1", "close others cancellation keeps the cancelled document active")
        try expect(draftIDs(support) == Set(ids.prefix(2)), "close others retains every unconfirmed recovery file")
        try expect(reader.confirmQuit(), "close-other remainder saves without extra discard confirmation")
    }

    private static func mixedBatch(_ support: URL) throws {
        print("RUN mixed clean/formal-dirty/temporary batch")
        let directory = support.deletingLastPathComponent()
        let cleanURL = directory.appendingPathComponent("mixed-clean.txt")
        let dirtyURL = directory.appendingPathComponent("mixed-dirty.txt")
        let cleanBytes = Data("CLEAN ORIGINAL\n".utf8), dirtyBytes = Data("DIRTY BASELINE\n".utf8)
        try cleanBytes.write(to: cleanURL); try dirtyBytes.write(to: dirtyURL)
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        reader.openURLs([cleanURL]); try wait("mixed clean open") { window.representedURL == cleanURL }
        reader.openURLs([dirtyURL]); try wait("mixed dirty open") { window.representedURL == dirtyURL }
        try insert("FORMAL EDIT", into: window)
        let dirtyID = try require(tabButtons(window).last?.tabID, "mixed formal UUID")
        reader.newDocument(nil); try insert("TEMPORARY EDIT", into: window)
        let tempID = try require(tabButtons(window).last?.tabID, "mixed temporary UUID")
        try wait("mixed dirty recovery exists") { draftIDs(support).contains(dirtyID) && draftIDs(support).contains(tempID) }
        try Answers(["丢弃临时文档", "取消"]).perform { reader.closeAllTabs(nil) }
        try expect(tabButtons(window).count == 2 && window.representedURL == dirtyURL, "mixed batch stops on formal cancellation and keeps earlier clean target")
        try expect(sourceEditor(window)?.string == "DIRTY BASELINE\nFORMAL EDIT" && window.isDocumentEdited, "mixed formal cancellation preserves text and dirty state")
        try expect(!draftIDs(support).contains(tempID) && draftIDs(support).contains(dirtyID), "mixed batch only deletes the explicitly discarded temporary draft")
        try expect(try Data(contentsOf: cleanURL) == cleanBytes && Data(contentsOf: dirtyURL) == dirtyBytes, "mixed cancellation never writes or deletes formal sources")
        try Answers(["不保存"]).perform { reader.closeAllTabs(nil) }
        try expect(!window.isVisible && !draftIDs(support).contains(dirtyID), "formal no-save then clean close finishes the mixed batch")
        try expect(try Data(contentsOf: cleanURL) == cleanBytes && Data(contentsOf: dirtyURL) == dirtyBytes, "mixed formal discard retains both original disk files")
        try expect(reader.confirmQuit(), "mixed batch flushes before recovery verification")
        try expect(try load(support).entries.isEmpty, "confirmed mixed closes leave no recoverable stale edits")
    }

    private static func readingCancel(_ support: URL) throws {
        print("RUN reading-mode close cancellation")
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        let text = "阅读选区应保留 😀\n第二行文字"
        try insert(text, into: window)
        reader.toggleReading(nil)
        let preview = try require(allViews(window.contentView).compactMap { $0 as? NSTextView }.first { !$0.isHiddenOrHasHiddenAncestor && $0.accessibilityLabel() == "阅读区" }, "reading view exists")
        let selected = NSRange(location: 1, length: 4); preview.setSelectedRange(selected)
        let id = try require(tabButtons(window).first?.tabID, "reading temporary UUID")
        reader.automaticSaveUntitledDocumentsForTests()
        try wait("reading draft exists") { draftIDs(support).contains(id) }
        try Answers(["取消"]).perform { reader.closeCurrent(nil) }
        try expect(preview.string == text && preview.selectedRange() == selected, "cancelled close preserves reading text and exact primary selection")
        try expect(!preview.isHiddenOrHasHiddenAncestor && window.isDocumentEdited && draftIDs(support).contains(id), "reading mode cancellation does not switch mode, clear dirty or remove its draft")
        try expect(reader.confirmQuit(), "reading temporary draft saves on quit without discard confirmation")
    }

    private static func formalFile(_ support: URL) throws {
        let directory = support.deletingLastPathComponent()
        let formal = directory.appendingPathComponent("formal-\(UUID().uuidString).txt")
        let disk = Data("原始正式文件\r\n".utf8); try disk.write(to: formal)
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        reader.openURLs([formal]); try wait("formal file opens") { window.representedURL == formal }
        try insert("编辑内容", into: window)
        try Answers(["取消"]).perform { reader.closeCurrent(nil) }
        try expect(window.representedURL == formal && window.isDocumentEdited, "formal dirty close cancellation retains the buffer")
        try expect(try Data(contentsOf: formal) == disk, "formal cancel never writes or deletes the file")
        let id = try require(tabButtons(window).first?.tabID, "formal UUID exists")
        try wait("formal dirty recovery exists") { draftIDs(support).contains(id) }
        try Answers(["ABORT"]).perform { reader.closeCurrent(nil) }
        try expect(window.isVisible && window.isDocumentEdited && sourceEditor(window)?.string.contains("编辑内容") == true, "aborted formal close fails closed and retains dirty contents")
        try expect(draftIDs(support).contains(id), "an unknown/aborted modal response retains recovery")
        try Answers(["不保存"]).perform { reader.closeCurrent(nil) }
        try expect(!draftIDs(support).contains(id), "formal no-save removes only its UUID recovery immediately")
        try expect(try Data(contentsOf: formal) == disk, "formal no-save closes without deleting or overwriting its file")
        reader.openURLs([formal]); try wait("formal reopens") { window.isVisible && window.representedURL == formal && !window.isDocumentEdited && sourceEditor(window)?.string == "原始正式文件\n" }
        try insert("保存内容", into: window)
        try Answers(["保存"]).perform { reader.closeCurrent(nil) }
        try expect(FileManager.default.fileExists(atPath: formal.path), "formal Save close does not delete the target")
        try expect(try Data(contentsOf: formal) == Data("原始正式文件\r\n保存内容".utf8), "formal Save close writes only user-approved edits with original newline style")
        try expect(reader.confirmQuit(), "formal close workspace flushes")
    }

    private static func lifecycle(_ support: URL) throws {
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        try insert("关闭窗口仍保留 😀", into: window)
        let id = try require(tabButtons(window).first?.tabID, "window draft UUID exists")
        try Answers([]).perform { window.performClose(nil) }
        try expect(!window.isVisible && draftIDs(support).contains(id), "red window close writes the draft synchronously without discard confirmation")
        reader.showWindow(nil)
        try expect(sourceEditor(window)?.string == "关闭窗口仍保留 😀", "reopening a window keeps its unsaved buffer")
        try Answers([]).perform { _ = reader.confirmQuit() }
        let loaded = try load(support)
        try expect(loaded.entries.count == 1 && loaded.entries[0].file.text == "关闭窗口仍保留 😀", "quit retains the final unnamed draft for a new process")
    }

    private static func queuedAutosave(_ support: URL) throws {
        let (reader, window) = try self.reader(at: support)
        defer { window.orderOut(nil) }
        try insert("队列草稿不能复活", into: window)
        let id = try require(tabButtons(window).first?.tabID, "queued draft UUID exists")
        // The public timer path queues disk writes. Submit multiple immutable
        // snapshots and immediately enter the actual discard confirmation.
        for _ in 0..<8 { reader.automaticSaveUntitledDocumentsForTests() }
        try Answers(["丢弃临时文档"]).perform { reader.closeCurrent(nil) }
        try expect(reader.confirmQuit(), "quit flushes every earlier automatic-save operation")
        try expect(!draftIDs(support).contains(id), "queued automatic save cannot resurrect an explicitly discarded draft")
        let loaded = try load(support)
        try expect(loaded.entries.allSatisfy { $0.file.id != id }, "recovery loader cannot find the discarded queued UUID")
    }

    private static func sendMenu(_ reader: ReaderWindow, title: String) -> Bool {
        let menus = ReaderMenus(reader: reader, applicationTarget: reader, aboutAction: #selector(ReaderWindow.showDiagnostics(_:)))
        let file = menus.mainMenu.items.first { $0.title == "文件" }?.submenu
        guard let item = file?.items.first(where: { $0.title == title }), let action = item.action else { return false }
        return app.sendAction(action, to: item.target, from: item)
    }
    /// Resolve the production menu's exact shortcut mapping, then dispatch its
    /// registered Objective-C action. Global keyboard injection would target
    /// the user's foreground app, so this isolated runner does not synthesize
    /// a host-level keystroke.
    private static func keyEquivalent(_ reader: ReaderWindow, key: String, modifiers: NSEvent.ModifierFlags) -> Bool {
        let menus = ReaderMenus(reader: reader, applicationTarget: reader, aboutAction: #selector(ReaderWindow.showDiagnostics(_:)))
        let file = menus.mainMenu.items.first { $0.title == "文件" }?.submenu
        guard let item = file?.items.first(where: { $0.keyEquivalent == key && $0.keyEquivalentModifierMask == modifiers }),
              let action = item.action else { return false }
        return app.sendAction(action, to: item.target, from: item)
    }
    private static func sendContext(_ tab: DraggableTabButton, title: String, reader: ReaderWindow) -> Bool {
        guard let item = tab.menu?.items.first(where: { $0.title == title }), let action = item.action else { return false }
        return app.sendAction(action, to: reader, from: item)
    }
    private static func tabButtons(_ window: NSWindow) -> [DraggableTabButton] { allViews(window.contentView).compactMap { $0 as? DraggableTabButton } }
    private static func allViews(_ view: NSView?) -> [NSView] { guard let view else { return [] }; return [view] + view.subviews.flatMap { allViews($0) } }
    private static func sourceEditor(_ window: NSWindow) -> NSTextView? {
        allViews(window.contentView).compactMap { $0 as? NSTextView }.first { !$0.isFieldEditor && $0.accessibilityLabel() == "文本编辑区" && !$0.isHiddenOrHasHiddenAncestor }
    }
    private static func draftIDs(_ root: URL) -> Set<UUID> {
        Set(((try? FileManager.default.contentsOfDirectory(at: root.appendingPathComponent("Drafts"), includingPropertiesForKeys: nil)) ?? []).compactMap { UUID(uuidString: $0.deletingPathExtension().lastPathComponent) })
    }
    private static func load(_ root: URL) throws -> WorkspaceLoadResult {
        let store = WorkspaceStore(root: root)
        var loaded: WorkspaceLoadResult?
        store.load { loaded = $0 }
        try wait("recovery loader") { loaded != nil }
        return loaded!
    }
    private static func wait(_ message: String, _ predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 8)
        while !predicate() { if Date() > deadline { throw error("Timed out: " + message) }; pump(0.01) }
    }
    private static func pump(_ interval: TimeInterval) {
        let deadline = Date(timeIntervalSinceNow: interval)
        repeat { _ = RunLoop.current.run(mode: .default, before: deadline) } while Date() < deadline
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw error(message) }; return value }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws { guard try value() else { throw error(message) }; checks += 1 }
    private static func error(_ message: String) -> NSError { NSError(domain: "CloseSafetyWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
