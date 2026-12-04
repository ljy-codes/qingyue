import AppKit

/// Regression coverage for the default homepage. Fixtures and preferences live
/// under a temporary root; tests exercise actual controls and callbacks.
@main
struct ReadingHomeWindowTests {
    private static var checks = 0

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-home-\(UUID().uuidString)")
        let suite = "qingyue-home-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            NSApplication.shared.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try verifyRhythmRestoration(directory: directory)
        try verifyPresentation(directory: directory, defaults: defaults)
        try verifyRecoveryWarnings(directory: directory, defaults: defaults)
        try verifyMetadataRetry(directory: directory, defaults: defaults)
        print("ReadingHomeWindowTests: \(checks) checks passed")
    }

    private static func verifyRhythmRestoration(directory: URL) throws {
        let suite = "qingyue-home-rhythm-tests-" + UUID().uuidString
        let defaults = HomeRhythmTestDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let support = directory.appendingPathComponent("RhythmSupport")
        let cases: [(Any?, String)] = [(nil, "still"), ("unknown", "still"), (17, "still"), ("still", "still"), ("loom", "loom"), ("ink", "ink")]
        for (stored, expected) in cases {
            defaults.set(stored, forKey: ReadingRhythm.preferenceKey)
            let before = defaults.persistentDomain(forName: suite) ?? [:]
            defaults.writes = 0
            let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
            var callbacks: [String] = []
            home.onChangeRhythm = { callbacks.append($0) }
            let root = try require(home.window?.contentView, "restored rhythm has a homepage")
            home.reload()
            home.apply(snapshot: ReadingHomeSnapshot())
            home.showWindow(nil)
            try expect(home.rhythm == expected, "homepage restores valid rhythms and falls back for missing or invalid values")
            try expect((try region("HomeRhythm-" + expected, root) as? NSButton)?.state == .on, "restored rhythm is visibly selected")
            try expect((try region("HomeQuotes", root)).isHiddenOrHasHiddenAncestor == (expected == "still"), "restored rhythm controls the excerpt collection")
            try expect(callbacks.isEmpty && defaults.writes == 0, "construction, reload, snapshot refresh and showing never callback or write a rhythm")
            try expect(NSDictionary(dictionary: before).isEqual(to: defaults.persistentDomain(forName: suite) ?? [:]), "restoration leaves missing and invalid stored preferences unchanged")
            home.window?.orderOut(nil)
        }

        defaults.set("still", forKey: ReadingRhythm.preferenceKey)
        let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        let root = try require(home.window?.contentView, "rhythm interactions have native controls")
        defer { home.window?.orderOut(nil) }
        var callbacks: [String] = []
        // The reader also requests persistence when applying the selection.
        // Both components use the same idempotent preference operation.
        home.onChangeRhythm = {
            callbacks.append($0)
            ReadingRhythm(rawValue: $0)?.persist(in: defaults)
        }
        defaults.writes = 0
        try button("编织", root).performClick(nil)
        try button("编织", root).performClick(nil)
        home.reload()
        home.setRhythm("invalid")
        try expect(home.rhythm == "loom" && defaults.string(forKey: ReadingRhythm.preferenceKey) == "loom", "an explicit native selection persists and survives refresh")
        try expect(callbacks == ["loom"] && defaults.writes == 1, "selection invokes the reader once and repeated selection or refresh cannot duplicate writes")

        defaults.set("ink", forKey: ReadingRhythm.preferenceKey)
        defaults.writes = 0
        home.reload()
        try expect(home.rhythm == "ink" && (try button("纸感", root)).state == .on, "refresh observes a changed preference from the same defaults")
        try expect(callbacks == ["loom"] && defaults.writes == 0, "observing an external preference change is read-only")
    }

    private static func verifyPresentation(directory: URL, defaults: UserDefaults) throws {
        let documentURL = directory.appendingPathComponent("阅读札记.md")
        let otherURL = directory.appendingPathComponent("另一份文档.txt")
        let source = "# 阅读札记\n\n第一段，记录慢下来的片刻。\n\n## 茶与留白\n\n留白是下一段文字的起点。\n"
        try Data(source.utf8).write(to: documentURL)
        try Data("其他文件的引文\n".utf8).write(to: otherURL)
        let store = ReadingListStore(root: directory.appendingPathComponent("Support"))
        let item = try store.upsert(path: documentURL.path, progress: 0.42, sourceAnchor: 18)
        try store.save()
        let annotations = AnnotationStore(root: directory.appendingPathComponent("Support"))
        let annotation = try annotations.add(AnnotationDraft(documentID: UUID(), path: documentURL.path, sourceStart: 18, sourceEnd: 22, quote: "慢下来的片刻"))
        let crossDocument = try annotations.add(AnnotationDraft(documentID: UUID(), path: otherURL.path, sourceStart: 0, sourceEnd: 4, quote: "其他文件的引文"))
        let document = ReadingHomeDocument(path: documentURL.path, excerpt: "第一段，记录慢下来的片刻。", chapters: [
            ReadingHomeChapter(title: "阅读札记", sourceAnchor: 0),
            ReadingHomeChapter(title: "茶与留白", sourceAnchor: 32)
        ], sourceLength: source.utf16.count)
        var snapshot = ReadingHomeSnapshot(items: [item], annotations: [annotation, crossDocument], documents: [documentURL.path: document], theme: ReaderTheme(id: .inkBlue, dark: true), warnings: [])
        let home = ReadingHomeWindow(supportDirectory: directory.appendingPathComponent("Support"), defaults: defaults)
        home.snapshotProvider = { snapshot }
        var openedItems: [ReadingListItem] = []
        var openedLocations: [(String, Int)] = []
        var fileRequests = 0, settingsRequests = 0, workspaceRequests = 0, annotationRequests = 0
        home.onOpenItem = { openedItems.append($0) }
        home.onOpenLocation = { openedLocations.append(($0, $1)) }
        home.onOpenFile = { fileRequests += 1 }
        home.onOpenSettings = { settingsRequests += 1 }
        home.onOpenWorkspace = { workspaceRequests += 1 }
        home.onOpenAnnotations = { annotationRequests += 1 }
        home.showWindow(nil)
        let window = try require(home.window, "homepage has a native window")
        let root = try require(window.contentView, "homepage has native content")
        defer { window.orderOut(nil) }
        root.layoutSubtreeIfNeeded()
        try expect(text(root).contains("阅读札记"), "hero title is supplied by a real file record")
        try expect(text(root).contains("42%"), "homepage displays actual whole-document progress")
        let progress = try region("HomeProgress", root)
        try expect(progress.accessibilityLabel()?.contains("整本") == true, "progress has a descriptive accessible name")
        try expect((try region("HomeQuotes", root)).isHiddenOrHasHiddenAncestor, "default quiet rhythm hides the complete excerpt list")
        try button("继续阅读", root).performClick(nil)
        try expect(openedItems.last?.id == item.id && openedItems.last?.sourceAnchor == 18, "continue preserves the list record identity and source anchor")

        for size in [NSSize(width: 860, height: 620), NSSize(width: 1180, height: 760)] {
            window.setContentSize(size)
            root.layoutSubtreeIfNeeded()
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
            root.layoutSubtreeIfNeeded()
            try expect(abs(root.bounds.width - size.width) <= 1 && abs(root.bounds.height - size.height) <= 1, "homepage honors the requested \(Int(size.width))×\(Int(size.height)) viewport instead of expanding to fit content")
            let header = try region("HomeHeader", root), rail = try region("HomeRail", root)
            let headerFrame = header.convert(header.bounds, to: root), railFrame = rail.convert(rail.bounds, to: root)
            try expect(!headerFrame.intersects(railFrame), "rail stays below the brand header at \(Int(size.width))×\(Int(size.height))")
            for control in descendants(rail).compactMap({ $0 as? NSButton }).filter({ !$0.isHiddenOrHasHiddenAncestor }) {
                let rect = control.convert(control.bounds, to: root)
                try expect(rect.minX >= railFrame.minX - 1 && rect.maxX <= railFrame.maxX + 1, "rail controls fit their track at \(Int(size.width)) points")
            }
            for regionID in ["HomeHero", "HomeRhythm", "HomeChapters"] {
                let view = try region(regionID, root)
                let rect = view.convert(view.bounds, to: root)
                try expect(rect.minX >= -1 && rect.maxX <= root.bounds.maxX + 1 && rect.width > 0, "\(regionID) fits the available window width")
            }
        }

        try button("编织", root).performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expect(!(try region("HomeQuotes", root)).isHiddenOrHasHiddenAncestor, "weaving rhythm reveals the real excerpt collection")
        let chapterButton = try region("HomeChapter-1", root) as? NSButton
        try require(chapterButton, "real headings create chapter controls").performClick(nil)
        try expect(openedLocations.last?.0 == documentURL.path && openedLocations.last?.1 == 32, "chapter controls open the real document source anchor")
        try expect(text(root).contains("42%"), "chapter navigation never rewrites whole-document progress")
        let quoteButton = try region("HomeQuote-" + crossDocument.id.uuidString, root) as? NSButton
        try require(quoteButton, "cross-document excerpts retain their identity").performClick(nil)
        try expect(openedLocations.last?.0 == otherURL.path && openedLocations.last?.1 == 0, "cross-document excerpts open their own source file and offset")
        try button("纸感", root).performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expect(try button("纸感", root).state == .on, "paper rhythm remains a visible selection")
        let paperExcerpt = descendants(try region("HomeHero", root)).compactMap { $0 as? NSTextField }.first { $0.stringValue.contains("第一段，记录慢下来的片刻") }
        try expect(paperExcerpt?.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont != nil && (paperExcerpt?.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 18, "paper rhythm uses the larger reading typography")

        snapshot = ReadingHomeSnapshot(items: [item], annotations: [annotation, crossDocument], documents: [documentURL.path: document], theme: ReaderTheme(id: .coffee, dark: false), warnings: [])
        home.reload()
        root.layoutSubtreeIfNeeded()
        let hero = try region("HomeHero", root)
        let stage = ReaderTheme(id: .coffee, dark: true)
        for field in descendants(hero).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
            guard let color = field.textColor else { throw failure("hero text has an explicit theme color") }
            try expect(color.readerContrastRatio(with: stage.editor) >= 4.5, "hero text remains legible after switching to the light theme")
        }
        let lightTheme = ReaderTheme(id: .coffee, dark: false)
        for field in descendants(try region("HomeQuotes", root)).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
            guard let color = field.textColor else { throw failure("excerpt text has an explicit theme color") }
            try expect(color.readerContrastRatio(with: lightTheme.panel) >= 4.5, "side-panel text uses readable light-theme foregrounds")
        }
        try button("打开文件", root).performClick(nil)
        try buttonWithLabel("设置", root).performClick(nil)
        try buttonWithLabel("书库", root).performClick(nil)
        try buttonWithLabel("摘录", root).performClick(nil)
        try expect(fileRequests == 1 && settingsRequests == 1 && workspaceRequests == 1 && annotationRequests == 1, "visible navigation delegates real actions exactly once")

        let missing = ReadingListItem(id: UUID(), path: directory.appendingPathComponent("已移动.md").path, pinned: false, completed: false, progress: 0.5, sourceAnchor: 14, updatedAt: Date())
        snapshot = ReadingHomeSnapshot(items: [missing], annotations: [], documents: [:], theme: ReaderTheme(id: .classic, dark: false), warnings: [])
        home.reload()
        root.layoutSubtreeIfNeeded()
        try expect(text(root).contains("不存在") || text(root).contains("已移动"), "missing source gets an explicit visible explanation")
        var relocated: ReadingListItem?, removed: ReadingListItem?
        home.onRelocateItem = { relocated = $0 }; home.onRemoveItem = { removed = $0 }
        try button("重新定位", root).performClick(nil)
        try button("移除记录", root).performClick(nil)
        try expect(relocated?.id == missing.id && removed?.id == missing.id, "missing-file recovery actions preserve the list item identity")

        snapshot = ReadingHomeSnapshot(items: [], annotations: [], documents: [:], theme: ReaderTheme(id: .classic, dark: false), warnings: [])
        home.reload()
        root.layoutSubtreeIfNeeded()
        try expect(text(root).contains("还没有") || text(root).contains("打开"), "empty homepage explains the next step")
        try expect(visibleButtons(root).contains { $0.title == "打开文件" || $0.title == "选择工作区" }, "empty homepage retains an actionable file or workspace entry")
        try expect(try Data(contentsOf: documentURL) == Data(source.utf8), "homepage actions never rewrite original documents")
    }

    private static func verifyRecoveryWarnings(directory: URL, defaults: UserDefaults) throws {
        let support = directory.appendingPathComponent("BrokenSupport")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data("{ malformed reading records".utf8).write(to: support.appendingPathComponent("ReadingList.json"))
        let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        home.showWindow(nil)
        let content = try require(home.window?.contentView, "malformed reading list still creates a homepage")
        defer { home.window?.orderOut(nil) }
        try expect(text(content).contains("无法读取"), "corrupt reading-list warning survives initial construction and showing")
        home.reload()
        try expect(text(content).contains("无法读取"), "reload does not silently erase a quarantined-data warning")
        try expect(try FileManager.default.contentsOfDirectory(atPath: support.path).contains { $0.contains("corrupt") }, "damaged metadata is retained for recovery instead of overwritten")
    }

    private static func verifyMetadataRetry(directory: URL, defaults: UserDefaults) throws {
        let support = directory.appendingPathComponent("RetrySupport")
        let missingPath = directory.appendingPathComponent("缺失但有阅读记录.md").path
        let initial = ReadingListStore(root: support)
        _ = try initial.upsert(path: missingPath, progress: 0.5, sourceAnchor: 23)
        try initial.save()
        let listURL = support.appendingPathComponent("ReadingList.json")
        let preserved = support.appendingPathComponent("ReadingList.preserved.json")
        let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        home.showWindow(nil)
        let root = try require(home.window?.contentView, "metadata retry fixture has a homepage")
        defer { home.window?.orderOut(nil) }
        // Preserve the valid file and block only its destination so saving
        // fails deterministically even under a privileged test account.
        try FileManager.default.moveItem(at: listURL, to: preserved)
        try FileManager.default.createDirectory(at: listURL, withIntermediateDirectories: false)
        try button("移除记录", root).performClick(nil)
        try expect(text(root).contains("保存失败") && text(root).contains("保留"), "failed metadata save explains that pending changes are retained")
        try expect(try button("重试保存", root).isEnabled, "metadata save failure exposes an enabled retry action")
        let oldBytes = try Data(contentsOf: preserved)
        try expect(!oldBytes.isEmpty, "the previous valid reading-list snapshot survives a failed write")
        try FileManager.default.removeItem(at: listURL)
        try FileManager.default.moveItem(at: preserved, to: listURL)
        try button("重试保存", root).performClick(nil)
        let reloaded = ReadingListStore(root: support)
        _ = reloaded.load()
        try expect(reloaded.items.isEmpty, "retry persists the pending removal after storage recovers")
        try expect(!text(root).contains("保存失败"), "successful retry clears the persistent failure state")
    }

    private static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    private static func visibleButtons(_ root: NSView) -> [NSButton] { descendants(root).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor } }
    private static func text(_ root: NSView) -> String { descendants(root).compactMap { $0 as? NSTextField }.filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue).joined(separator: "\n") }
    private static func region(_ id: String, _ root: NSView) throws -> NSView { try require(descendants(root).first { $0.identifier?.rawValue == id }, "region \(id) exists") }
    private static func button(_ title: String, _ root: NSView) throws -> NSButton { try require(visibleButtons(root).first { $0.title == title }, "button \(title) exists") }
    private static func buttonWithLabel(_ label: String, _ root: NSView) throws -> NSButton { try require(visibleButtons(root).first { $0.accessibilityLabel()?.contains(label) == true || $0.title == label }, "navigation \(label) exists") }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ReadingHomeWindowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

private final class HomeRhythmTestDefaults: UserDefaults {
    var writes = 0
    override func set(_ value: Any?, forKey defaultName: String) {
        writes += 1
        super.set(value, forKey: defaultName)
    }
}
