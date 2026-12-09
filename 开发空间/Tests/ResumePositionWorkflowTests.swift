import AppKit

/// Exercise real reader selection delegates and synchronous quit persistence.
/// Every source, support store and generated fixture lives under TMPDIR.
@main
struct ResumePositionWorkflowTests {
    private static var checks = 0

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-resume-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            NSApplication.shared.windows.forEach { $0.orderOut(nil) }
            try? FileManager.default.removeItem(at: directory)
        }
        try verifyPlainClick(directory: directory, reading: false)
        try verifyPlainClick(directory: directory, reading: true)
        try verifyLastSelection(directory: directory)
        try verifyMarkdownBlock(directory: directory)
        try verifySwitchAndClose(directory: directory)
        try verifyReplacement(directory: directory)
        try verifyCommittedListBeforeSession(directory: directory)
        try verifyMissingActiveFallback(directory: directory)
        print("ResumePositionWorkflowTests: \(checks) checks passed")
    }

    private static func verifyPlainClick(directory: URL, reading: Bool) throws {
        try fixture(directory: directory, name: reading ? "PlainReading" : "PlainEditing") { root, support, defaults in
            let url = root.appendingPathComponent("点击后直接退出.txt")
            let source = (1...18).map { "第 \($0) 行 😀 保留 UTF-16 源文位置。\n" }.joined()
            let offset = (source as NSString).range(of: "第 6 行").location
            try Data(source.utf8).write(to: url)
            try withReader(support: support, defaults: defaults) { reader in
                if reading { reader.homeOpenLocation(path: url.path, sourceAnchor: 0) }
                else { reader.openURLs([url]) }
                try wait("open TXT") { reader.window?.representedURL == url }
                drain()
                let view = try textView(reader, label: reading ? "阅读区" : "文本编辑区")
                let origin = view.enclosingScrollView?.contentView.bounds.origin
                select(reader, view: view, offset: offset)
                try expect(view.enclosingScrollView?.contentView.bounds.origin == origin, "a caret click records its source location without requiring a scroll")
                try expect(reader.sourceAnchorForTests == offset, "TXT click stores an exact UTF-16 source offset in \(reading ? "reading" : "editing") mode")
                try expect(reader.confirmQuit(), "direct quit synchronously persists the click before the debounce fires")
            }
            let item = try savedItem(support, path: url.path)
            try expect(item.sourceAnchor == offset && item.lastLine == 6, "the persisted reading list contains the clicked source line after direct quit")
            let selectedAt = item.lastOpenedAt
            defaults.set(true, forKey: "restoreSession")
            try withReader(support: support, defaults: defaults) { reader in
                drain()
                try expect(reader.window?.representedURL == url && reader.sourceAnchorForTests == offset, "session restoration preserves the exact TXT click")
                try expect(reader.confirmQuit(), "a restored clean session can immediately quit")
            }
            let restored = try savedItem(support, path: url.path)
            try expect(restored.lastOpenedAt == selectedAt, "automatic restore and immediate quit preserve the historical selection time")
            try expect(restored.sourceAnchor == offset && restored.lastLine == 6, "restore and quit do not replace the click with an older or top-of-page anchor")
            try expect(try Data(contentsOf: url) == Data(source.utf8), "resume metadata never rewrites original TXT bytes")
        }
    }

    private static func verifyLastSelection(directory: URL) throws {
        try fixture(directory: directory, name: "LastSelection") { root, support, defaults in
            let first = root.appendingPathComponent("固定的 A.txt"), last = root.appendingPathComponent("最后选择 B.txt")
            try Data("A 第一行\nA 第二行\n".utf8).write(to: first)
            try Data("B 第一行\nB 第二行\nB 第三行\n".utf8).write(to: last)
            try withReader(support: support, defaults: defaults) { reader in
                reader.openURLs([first]); try wait("open A") { reader.window?.representedURL == first }
                reader.addCurrentToReadingList(nil)
                reader.openURLs([last]); try wait("open B") { reader.window?.representedURL == last }
                reader.previousTab(nil)
                try expect(reader.window?.representedURL == first, "the native previous-tab action explicitly selects A")
                reader.nextTab(nil)
                try expect(reader.window?.representedURL == last, "the native next-tab action explicitly selects B")
                let editor = try textView(reader, label: "文本编辑区")
                select(reader, view: editor, offset: (editor.string as NSString).range(of: "B 第二行").location)
                try expect(reader.confirmQuit(), "tab selection and click persist on direct quit")
            }
            let firstRecord = try savedItem(support, path: first.path), lastRecord = try savedItem(support, path: last.path)
            try expect(firstRecord.pinned, "the older file remains pinned in reading-list management")
            defaults.set(true, forKey: "restoreSession")
            let resumed = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
            defer { resumed.reader.window?.orderOut(nil); resumed.home.window?.orderOut(nil) }
            try wait("restore latest selection") { !resumed.reader.isRestoringForTests }
            drain(); resumed.showHome()
            let hero = try homeHero(resumed.home)
            try expect(visibleText(hero).contains("最后选择 B") && !visibleText(hero).contains("固定的 A"), "a pinned A cannot displace the last explicitly selected B on restart")
            try expect(resumed.reader.window?.representedURL == last, "the restored activity is the same B selected on the homepage")
            try expect(resumed.confirmQuit(), "returning home then quitting also persists cleanly")
            try expect(try savedItem(support, path: last.path).lastOpenedAt == lastRecord.lastOpenedAt, "return-home and quit do not refresh B's historical selection time")
            try expect(try savedItem(support, path: first.path).lastOpenedAt == firstRecord.lastOpenedAt, "restoring an inactive pinned tab does not make it a new explicit selection")
        }
    }

    private static func verifyMarkdownBlock(directory: URL) throws {
        try fixture(directory: directory, name: "MarkdownBlock") { root, support, defaults in
            let url = root.appendingPathComponent("块级续读.md")
            let source = "# 标题\n\n首段第一行。\n首段第二行含目标文字。\n\n## 次节\n\n下一段。\n"
            let blockStart = (source as NSString).range(of: "首段第二行").location
            try Data(source.utf8).write(to: url)
            try withReader(support: support, defaults: defaults) { reader in
                reader.openURLs([url]); try wait("render Markdown") { reader.window?.representedURL == url }
                drain()
                let preview = try textView(reader, label: "阅读区")
                let clicked = (preview.string as NSString).range(of: "目标文字").location
                try expect(clicked != NSNotFound, "the real rendered Markdown contains the target inside a multi-line paragraph")
                select(reader, view: preview, offset: clicked)
                try expect(reader.sourceAnchorForTests == blockStart, "Markdown click maps to the existing renderer's source block start rather than an intra-block character")
                try expect(reader.confirmQuit(), "Markdown block position persists on direct quit")
            }
            let item = try savedItem(support, path: url.path)
            try expect(item.sourceAnchor == blockStart && item.lastLine == 4, "Markdown reading persists the renderer block's source start line")
            defaults.set(true, forKey: "restoreSession")
            try withReader(support: support, defaults: defaults) { reader in
                drain()
                try expect(reader.sourceAnchorForTests == blockStart, "Markdown restart restores the same source block")
                try expect(reader.confirmQuit(), "restored Markdown session quits without a content prompt")
            }
            try expect(try Data(contentsOf: url) == Data(source.utf8), "Markdown continuation preserves every source byte")
        }
    }

    private static func verifyReplacement(directory: URL) throws {
        try fixture(directory: directory, name: "Replacement") { root, support, defaults in
            let url = root.appendingPathComponent("同名文件.txt")
            let source = (1...16).map { "原文第 \($0) 行\n" }.joined()
            try Data(source.utf8).write(to: url)
            try withReader(support: support, defaults: defaults) { reader in
                reader.openURLs([url]); try wait("open replacement baseline") { reader.window?.representedURL == url }
                let editor = try textView(reader, label: "文本编辑区")
                select(reader, view: editor, offset: (source as NSString).range(of: "原文第 7 行").location)
                try expect(reader.confirmQuit(), "replacement baseline persists a nonzero session and list anchor")
            }
            let original = try savedItem(support, path: url.path)
            try expect(original.fileIdentity != nil && original.sourceAnchor > 0, "local replacement coverage has a persisted file identity and an observable old position")
            // Allocate a different file while the old inode is still live, then
            // delete and recreate the original path while no reader is active.
            let replacement = root.appendingPathComponent("replacement.txt")
            let newSource = (1...20).map { "新文第 \($0) 行\n" }.joined()
            try Data(newSource.utf8).write(to: replacement)
            try FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: replacement, to: url)
            defaults.set(true, forKey: "restoreSession")
            try withReader(support: support, defaults: defaults) { reader in
                drain()
                try expect(reader.window?.representedURL == url && reader.sourceAnchorForTests == 0, "same-path replacement invalidates the old session anchor before restoration")
                try expect(reader.homeWarnings.isEmpty, "a detected replacement does not produce a restore warning")
                try expect(reader.confirmQuit(), "the replacement's new initial state persists")
            }
            let restored = try savedItem(support, path: url.path)
            try expect(restored.sourceAnchor == 0 && restored.lastLine == 1, "the replacement starts at source line one in the saved reading list")
            try expect(restored.lastOpenedAt == original.lastOpenedAt, "automatic replacement handling does not invent a fresh explicit selection time")
            let session = try JSONDecoder().decode(WorkspaceSession.self, from: Data(contentsOf: support.appendingPathComponent("Session.json")))
            try expect(session.entries.first { $0.path == url.path }?.sourceAnchor == 0, "a later session save cannot reintroduce the superseded anchor")
            try expect(try Data(contentsOf: url) == Data(newSource.utf8), "replacement detection leaves the replacement bytes intact")
        }
    }

    private static func verifySwitchAndClose(directory: URL) throws {
        try fixture(directory: directory, name: "SwitchAndClose") { root, support, defaults in
            let first = root.appendingPathComponent("阅读 A.md"), second = root.appendingPathComponent("阅读 B.md")
            let firstSource = "# 阅读 A\n\nA 段落开头。\n这一行有段内目标 A。\n\nA 结尾。\n"
            let secondSource = "# 阅读中的 B 标题更长\n\nB 段落开头。\n这一行有段内目标 B。\n\nB 结尾。\n"
            let firstAnchor = (firstSource as NSString).range(of: "这一行有段内目标 A").location
            let secondAnchor = (secondSource as NSString).range(of: "这一行有段内目标 B").location
            try Data(firstSource.utf8).write(to: first)
            try Data(secondSource.utf8).write(to: second)
            try withReader(support: support, defaults: defaults) { reader in
                reader.openURLs([first]); try wait("open reading A") { reader.window?.representedURL == first }
                let firstView = try textView(reader, label: "阅读区")
                select(reader, view: firstView, offset: (firstView.string as NSString).range(of: "段内目标 A").location)
                reader.openURLs([second]); try wait("open reading B") { reader.window?.representedURL == second }
                let secondView = try textView(reader, label: "阅读区")
                select(reader, view: secondView, offset: (secondView.string as NSString).range(of: "段内目标 B").location)
                reader.previousTab(nil)
                try expect(reader.window?.representedURL == first && reader.sourceAnchorForTests == firstAnchor, "clearing B's rendered view during a tab switch cannot zero A's saved block")
                try expect(reader.confirmQuit(), "switching back to reading A can immediately quit without losing the block")
            }
            try expect(try savedItem(support, path: first.path).sourceAnchor == firstAnchor, "A's block survives synchronous quit and presentation teardown")
            try withReader(support: support, defaults: defaults) { reader in
                drain()
                try expect(reader.window?.representedURL == first && reader.sourceAnchorForTests == firstAnchor, "A's clicked block survives restart after switching through B")
                reader.nextTab(nil)
                try expect(reader.window?.representedURL == second && reader.sourceAnchorForTests == secondAnchor, "returning to B preserves its own block rather than A's selection")
                let content = try require(reader.window?.contentView, "reader has native tab controls")
                let close = try require(descendants(content).compactMap { $0 as? NSButton }.first { $0.accessibilityLabel() == "关闭 " + first.lastPathComponent }, "A has a native close-tab control")
                close.performClick(nil)
                try expect(reader.documentCountForTests == 1 && reader.window?.representedURL == second, "closing A keeps B as the remaining active document")
                try expect(reader.sourceAnchorForTests == secondAnchor, "closing another reading tab cannot reset B when preview text is cleared")
                try expect(reader.confirmQuit(), "closing A preserves B's position on direct quit")
            }
            try withReader(support: support, defaults: defaults) { reader in
                drain()
                try expect(reader.documentCountForTests == 1 && reader.sourceAnchorForTests == secondAnchor, "the remaining B restores its block after closing A and restarting")
                try expect(reader.confirmQuit(), "single remaining reading tab persists cleanly")
            }
        }
    }

    private static func verifyCommittedListBeforeSession(directory: URL) throws {
        try fixture(directory: directory, name: "CommittedListBeforeSession") { root, support, defaults in
            let url = root.appendingPathComponent("清单先落盘.txt")
            let source = (1...18).map { "第 \($0) 行，跨文件提交窗口。\n" }.joined()
            let oldAnchor = (source as NSString).range(of: "第 7 行").location
            try Data(source.utf8).write(to: url)
            try withReader(support: support, defaults: defaults) { reader in
                reader.openURLs([url]); try wait("open partial-commit fixture") { reader.window?.representedURL == url }
                select(reader, view: try textView(reader, label: "文本编辑区"), offset: oldAnchor)
                try expect(reader.confirmQuit(), "partial-commit baseline stores an ordinary nonzero session position")
            }
            let sessionURL = support.appendingPathComponent("Session.json")
            let oldSessionBytes = try Data(contentsOf: sessionURL)
            let oldSession = try JSONDecoder().decode(WorkspaceSession.self, from: oldSessionBytes)
            try expect(oldSession.entries.first { $0.path == url.path }?.sourceAnchor == oldAnchor, "the baseline session contains the stale nonzero anchor that must not win later")

            let replacement = root.appendingPathComponent("replacement-before-session.txt")
            try Data(source.utf8).write(to: replacement)
            try FileManager.default.removeItem(at: url)
            try FileManager.default.moveItem(at: replacement, to: url)
            let metadata = ReadingListStore(root: support)
            try expect(metadata.load().isEmpty, "replacement reconciliation loads without a warning")
            try expect(metadata.invalidatedPaths.contains(url.path) && metadata.item(for: url.path)?.sourceAnchor == 0, "replacement clears the old position in the reading-list transaction")
            try metadata.save()
            try expect(try Data(contentsOf: sessionURL) == oldSessionBytes, "only the new-identity reading list has committed; Session is deliberately still stale")

            // A fresh store no longer observes an identity mismatch. The next
            // reader must use the committed list, not an in-memory tombstone.
            let fresh = ReadingListStore(root: support)
            try expect(fresh.load().isEmpty && fresh.invalidatedPaths.isEmpty, "the next process has no identity invalidation in memory")
            try expect(fresh.item(for: url.path)?.fileIdentity != nil && fresh.item(for: url.path)?.lastLine == 1, "the zero position belongs to the replacement's already-committed identity")
            try withReader(support: support, defaults: defaults) { reader in
                drain()
                try expect(reader.window?.representedURL == url && reader.sourceAnchorForTests == 0, "a committed reading-list zero overrides stale Session even when file identity already matches")
                try expect(reader.confirmQuit(), "restart after the partial commit persists normally")
            }
            let restored = try savedItem(support, path: url.path)
            try expect(restored.sourceAnchor == 0 && restored.lastLine == 1, "quit after partial-commit recovery cannot resurrect the superseded anchor")
            let repairedSession = try JSONDecoder().decode(WorkspaceSession.self, from: Data(contentsOf: sessionURL))
            try expect(repairedSession.entries.first { $0.path == url.path }?.sourceAnchor == 0, "the next successful session save repairs the stale session position")
        }
    }

    private static func verifyMissingActiveFallback(directory: URL) throws {
        try fixture(directory: directory, name: "MissingActive") { root, support, defaults in
            let older = root.appendingPathComponent("较旧首标签.txt"), recent = root.appendingPathComponent("最近可读.txt"), deleted = root.appendingPathComponent("最后但已删除.txt")
            for url in [older, recent, deleted] { try Data((url.lastPathComponent + "\n第二行\n").utf8).write(to: url) }
            try withReader(support: support, defaults: defaults) { reader in
                for url in [older, recent, deleted] {
                    reader.openURLs([url]); try wait("open fallback fixture") { reader.window?.representedURL == url }
                    if url == older { reader.addCurrentToReadingList(nil) }
                    if url == deleted {
                        let editor = try textView(reader, label: "文本编辑区")
                        select(reader, view: editor, offset: (editor.string as NSString).range(of: "第二行").location)
                    }
                }
                try expect(reader.confirmQuit(), "missing-active fixture persists its three-tab ordering")
            }
            // Distinct historical times make this assertion independent of wall
            // clock delays and of the rapid-tab precision covered above.
            let seed = ReadingListStore(root: support); _ = seed.load()
            for (index, url) in [older, recent, deleted].enumerated() {
                _ = try seed.upsert(path: url.path, lastOpenedAt: Date(timeIntervalSince1970: Double(100 + index)))
            }
            try seed.save()
            try FileManager.default.removeItem(at: deleted)
            defaults.set(true, forKey: "restoreSession")
            let resumed = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
            defer { resumed.reader.window?.orderOut(nil); resumed.home.window?.orderOut(nil) }
            try wait("fallback to most recent readable document") { !resumed.reader.isRestoringForTests }
            drain(); resumed.showHome()
            try expect(resumed.reader.window?.representedURL == recent, "missing activity falls back to the most recent readable record rather than the first restored tab")
            try expect(visibleText(try homeHero(resumed.home)).contains("最近可读"), "home and the restored active tab agree on the readable fallback")
            try expect(resumed.reader.homeWarnings.isEmpty, "startup silently skips the deleted session source")
            try expect(resumed.confirmQuit(), "the missing-source fallback persists without a warning prompt")
            try expect(try savedItem(support, path: recent.path).lastOpenedAt == Date(timeIntervalSince1970: 101), "automatic fallback preserves the actual history instead of becoming a new selection")
            let missing = try savedItem(support, path: deleted.path)
            try expect(missing.sourceAnchor == 0 && missing.lastLine == 1, "the skipped missing record retains its identity with a cleared source position")
        }
    }

    private static func fixture(directory: URL, name: String, _ body: (URL, URL, UserDefaults) throws -> Void) throws {
        let root = directory.appendingPathComponent(name), support = root.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = ReaderDefaults.make(supportDirectory: support)
        defaults.set(true, forKey: "restoreSession"); defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark"); defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(true, forKey: "wrapping")
        defer { ReaderDefaults.removeIsolatedDomain(for: support) }
        try body(root, support, defaults)
    }
    private static func withReader(support: URL, defaults: UserDefaults, _ body: (ReaderWindow) throws -> Void) throws {
        let reader = ReaderWindow(supportDirectory: support, defaults: defaults, createsInitialDocument: false)
        defer { reader.window?.orderOut(nil) }
        try wait("initial workspace load") { !reader.isRestoringForTests }
        reader.showWindow(nil); reader.window?.contentView?.layoutSubtreeIfNeeded()
        try body(reader)
    }
    private static func select(_ reader: ReaderWindow, view: NSTextView, offset: Int) {
        view.setSelectedRange(NSRange(location: offset, length: 0))
        reader.textViewDidChangeSelection(Notification(name: NSTextView.didChangeSelectionNotification, object: view))
    }
    private static func textView(_ reader: ReaderWindow, label: String) throws -> NSTextView {
        let root = try require(reader.window?.contentView, "reader has native content")
        return try require(descendants(root).compactMap { $0 as? NSTextView }.first { $0.accessibilityLabel() == label && !$0.isHiddenOrHasHiddenAncestor }, "visible native \(label) exists")
    }
    private static func homeHero(_ home: ReadingHomeWindow) throws -> NSView {
        let root = try require(home.window?.contentView, "home has native content")
        return try require(descendants(root).first { $0.identifier?.rawValue == "HomeHero" }, "home has a continuation hero")
    }
    private static func savedItem(_ support: URL, path: String) throws -> ReadingListItem {
        let list = ReadingListStore(root: support)
        try expect(list.load().isEmpty, "saved reading list loads without warnings")
        return try require(list.item(for: path), "saved reading record exists for \(URL(fileURLWithPath: path).lastPathComponent)")
    }
    private static func drain() { _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.05)) }
    private static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    private static func visibleText(_ root: NSView) -> String { descendants(root).compactMap { $0 as? NSTextField }.filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue).joined(separator: "\n") }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func wait(_ message: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() {
            guard Date() < deadline else { throw failure("Timed out: " + message) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ResumePositionWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
