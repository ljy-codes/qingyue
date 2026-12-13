import AppKit

/// Tests the same coordinator used by the application delegate, rather than a
/// second copy of home routing assembled only for tests.
@main
struct ReadingHomeWorkflowTests {
    private static var checks = 0

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-home-routing-\(UUID().uuidString)")
        let suite = "qingyue-home-routing-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(directory.path, forKey: "workspaceRoot")
        let protectedKeys: Set<String> = ["recent", "positions", "dark", "followSystemAppearance", "readerThemeID", "readingWidth", "workspaceRoot"]
        let standardBefore = UserDefaults.standard.dictionaryRepresentation().filter { protectedKeys.contains($0.key) }
        defer {
            NSApplication.shared.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        let support = directory.appendingPathComponent("Support")
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("initial homepage restoration") { !coordinator.reader.isRestoringForTests }
        coordinator.showHome()
        let home = try require(coordinator.home.window, "default homepage exists")
        let reader = try require(coordinator.reader.window, "reader remains available for opening files")
        let library = try require(coordinator.library.window, "file library exists without opening a document")
        try expect(home.isVisible && !reader.isVisible, "homepage is the default visible surface")
        try expect(coordinator.reader.documentCountForTests == 0, "default homepage does not create an untitled document")

        coordinator.chooseFiles = { nil }
        coordinator.openDocument()
        try expect(home.isVisible && !reader.isVisible, "cancelling the open panel leaves the user on the homepage")
        try expect(coordinator.reader.documentCountForTests == 0, "cancelled open does not change the tab collection")

        coordinator.showPreferences()
        try expect(home.isVisible && !reader.isVisible, "settings opens without switching the document context")
        try expect(coordinator.reader.documentCountForTests == 0, "settings creates no empty buffer")
        coordinator.showReadingList()
        try expect(library.isVisible && !home.isVisible && !reader.isVisible, "reading-list navigation opens the shared file library")
        try expect(coordinator.reader.documentCountForTests == 0, "reading-list management creates no empty buffer")
        coordinator.showAnnotations()
        try expect(library.isVisible && !home.isVisible && !reader.isVisible, "global annotations preserve the current file-library context")
        try expect(coordinator.reader.documentCountForTests == 0, "annotation navigation creates no empty buffer")
        coordinator.showWorkspace()
        try expect(library.isVisible && !home.isVisible && !reader.isVisible && coordinator.reader.documentCountForTests == 0 && coordinator.library.scope == "workspace", "an existing workspace opens in the library without an empty document")
        coordinator.quickOpen()
        try expect(library.isVisible && !reader.isVisible && coordinator.reader.documentCountForTests == 0, "command search preserves the current library without an empty buffer")
        try expect(coordinator.snapshot().documents.isEmpty, "home and library navigation use metadata without loading or rendering document contents")

        let documentURL = directory.appendingPathComponent("真实阅读.md")
        let source = (0..<120).map { index in "## 第 \(index + 1) 节\n\n这是一段带有中文与 Emoji 😀 的正文，保存真实源文位置。\n\n" }.joined()
        try Data(source.utf8).write(to: documentURL)
        let anchor = (source as NSString).range(of: "## 第 40 节").location
        coordinator.openLocation(path: documentURL.path, sourceAnchor: anchor)
        try wait("open document from homepage") { reader.representedURL?.standardizedFileURL == documentURL.standardizedFileURL }
        try expect(reader.isVisible && !home.isVisible, "successful file opening switches from homepage to the reader")
        try expect(coordinator.reader.documentCountForTests == 1, "one requested file creates exactly one document")
        try expect(coordinator.reader.sourceAnchorForTests == anchor, "homepage source anchor is restored into the active document")
        coordinator.showHome()
        try expect(home.isVisible && !reader.isVisible, "returning home hides the reader while preserving its documents")
        try expect(coordinator.reader.documentCountForTests == 1, "returning home keeps the existing file buffer")
        coordinator.chooseFiles = { nil }
        coordinator.openDocument()
        try expect(home.isVisible && !reader.isVisible && coordinator.reader.documentCountForTests == 1, "cancelled opening from home preserves an existing reading session")

        let missing = directory.appendingPathComponent("已经移动.md")
        coordinator.openLocation(path: missing.path, sourceAnchor: 17)
        try expect(home.isVisible && !reader.isVisible, "missing source keeps the recovery context visible")
        try expect(coordinator.reader.documentCountForTests == 1, "missing source never creates an empty tab")
        let homeText = home.contentView.map(visibleText) ?? ""
        try expect(homeText.contains("不存在") || homeText.contains("已移动") || homeText.contains("无法打开"), "missing source produces a visible error")

        let item = try require(coordinator.reader.homeReadings.first { $0.path == documentURL.path }, "opening a source creates a real reading record")
        let listURL = support.appendingPathComponent("ReadingList.json")
        let preserved = support.appendingPathComponent("ReadingList.previous.json")
        try FileManager.default.moveItem(at: listURL, to: preserved)
        try FileManager.default.createDirectory(at: listURL, withIntermediateDirectories: false)
        coordinator.remove(item)
        try expect((home.contentView.map(visibleText) ?? "").contains("保存失败"), "coordinator exposes metadata write failures on the homepage")
        try expect(!coordinator.reader.homeReadings.contains { $0.id == item.id }, "failed removal retains pending metadata in the shared store")
        try expect(!coordinator.confirmQuit(), "unresolved metadata writes prevent application termination")
        try expect(home.isVisible && !reader.isVisible, "a blocked quit leaves the retry surface visible")
        try expect(!coordinator.reader.homeReadings.contains { $0.path == documentURL.path }, "blocked quit preserves the pending removal instead of recreating its record")
        try FileManager.default.removeItem(at: listURL)
        try FileManager.default.moveItem(at: preserved, to: listURL)
        coordinator.retrySave()
        let reloaded = ReadingListStore(root: support)
        _ = reloaded.load()
        try expect(!reloaded.items.contains { $0.path == documentURL.path }, "coordinator retry persists the shared-store pending change")
        try expect(!(home.contentView.map(visibleText) ?? "").contains("保存失败"), "successful coordinator retry clears stale failure messages")
        try expect(try Data(contentsOf: documentURL) == Data(source.utf8), "home routing never modifies the original document")
        let standardAfter = UserDefaults.standard.dictionaryRepresentation().filter { protectedKeys.contains($0.key) }
        try expect(NSDictionary(dictionary: standardBefore).isEqual(NSDictionary(dictionary: standardAfter)), "isolated home workflows leave the real user's recent paths, positions, theme and width unchanged")
        try expect(coordinator.confirmQuit(), "clean session can finish persistence without saving prompts")

        // Queue a homepage jump while the previous workspace is still loading.
        // Its restored saved anchor must not overwrite the requested new one.
        defaults.set(true, forKey: "restoreSession")
        let resumed = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        let newAnchor = (source as NSString).range(of: "## 第 65 节").location
        resumed.openLocation(path: documentURL.path, sourceAnchor: newAnchor)
        try wait("resume restored session at the requested source anchor") { !resumed.reader.isRestoringForTests && resumed.reader.window?.representedURL?.standardizedFileURL == documentURL.standardizedFileURL }
        _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.1))
        try expect(resumed.reader.documentCountForTests == 1, "reopening a restored source does not duplicate its tab")
        try expect(resumed.reader.sourceAnchorForTests == newAnchor, "a queued home jump takes precedence over the restored session anchor")
        resumed.showHome()
        let resumedHome = try require(resumed.home.window?.contentView, "resumed homepage exists")
        let reading = try require(resumed.reader.homeReadings.first { $0.path == documentURL.path }, "resumed homepage has a real reading record")
        let continueButton = try require(descendants(resumedHome).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "HomeContinue" }, "resume has a native continue control")
        continueButton.performClick(nil)
        try expect(resumed.reader.window?.isVisible == true && resumed.home.window?.isVisible == false, "the actual homepage continue button routes back to the existing reader")
        try expect(resumed.reader.sourceAnchorForTests == reading.sourceAnchor, "the actual continue callback preserves the reading-list source anchor")
        try expect(resumed.confirmQuit(), "resumed clean state persists normally")
        try verifyRelocation(directory: directory, defaults: defaults)
        try verifyWorkspaceSwitch(directory: directory)
        print("ReadingHomeWorkflowTests: \(checks) checks passed")
    }

    private static func verifyWorkspaceSwitch(directory: URL) throws {
        let root = directory.appendingPathComponent("WorkspaceSwitch")
        let rootA = root.appendingPathComponent("Root-A"), rootB = root.appendingPathComponent("Root-B")
        try FileManager.default.createDirectory(at: rootA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rootB, withIntermediateDirectories: true)
        let fileA = rootA.appendingPathComponent("A-only.txt"), fileB = rootB.appendingPathComponent("B-only.txt")
        let bytesA = Data("A marker SCOPE_SWITCH_TOKEN\n".utf8), bytesB = Data("B marker SCOPE_SWITCH_TOKEN\n".utf8)
        try bytesA.write(to: fileA); try bytesB.write(to: fileB)
        let suite = "qingyue-workspace-switch-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(false, forKey: "restoreSession"); defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(rootA.path, forKey: "workspaceRoot")
        let coordinator = ReadingHomeCoordinator(supportDirectory: root.appendingPathComponent("Support"), defaults: defaults)
        try wait("workspace switch reader startup") { !coordinator.reader.isRestoringForTests }
        coordinator.openLocation(path: fileA.path, sourceAnchor: 0)
        try wait("read a source before workspace switching") { coordinator.reader.window?.representedURL?.standardizedFileURL == fileA.standardizedFileURL }
        coordinator.showHome()
        let readings = coordinator.reader.homeReadings
        let anchor = coordinator.reader.sourceAnchorForTests, count = coordinator.reader.documentCountForTests
        try searchWorkspace(coordinator.reader, root: rootA, expectedFile: fileA.lastPathComponent)
        coordinator.selectLibraryWorkspace(rootB)
        try wait("library switches to the new workspace") { coordinator.library.visiblePaths == [fileB.path] }
        try expect(defaults.string(forKey: "workspaceRoot") == rootB.path, "library workspace selection persists the same new root")
        try searchWorkspace(coordinator.reader, root: rootB, expectedFile: fileB.lastPathComponent)
        try expect(coordinator.reader.homeReadings.map(\.id) == readings.map(\.id) && coordinator.reader.homeReadings.map(\.lastOpenedAt) == readings.map(\.lastOpenedAt), "workspace selection and global searching never change reading identities or last-opened timestamps")
        try expect(coordinator.reader.sourceAnchorForTests == anchor && coordinator.reader.documentCountForTests == count && coordinator.reader.window?.representedURL?.standardizedFileURL == fileA.standardizedFileURL, "workspace switching preserves the active source, position and tabs")
        try expect(try Data(contentsOf: fileA) == bytesA && Data(contentsOf: fileB) == bytesB, "workspace switching and searching preserve both original source files")
        try expect(coordinator.confirmQuit(), "workspace switch test persists only its isolated clean session")
    }

    private static func searchWorkspace(_ reader: ReaderWindow, root: URL, expectedFile: String) throws {
        reader.globalSearch(nil)
        let window = try require(NSApp.windows.first { $0.isVisible && $0.title == "全局搜索 · " + root.lastPathComponent }, "global search opens the selected workspace rather than the cached previous root")
        defer { window.performClose(nil) }
        let content = try require(window.contentView, "global search has native content")
        try expect(descendants(content).compactMap { $0 as? NSTextField }.contains { $0.stringValue == root.path && $0.toolTip == root.path }, "global search exposes the exact current workspace path")
        let query = try require(descendants(content).compactMap { $0 as? NSSearchField }.first { $0.accessibilityLabel() == "工作区搜索内容" }, "workspace search has an actual native input")
        let table = try require(descendants(content).compactMap { $0 as? NSTableView }.first { $0.accessibilityLabel() == "全局搜索结果" }, "workspace search has an actual results table")
        query.stringValue = "SCOPE_SWITCH_TOKEN"
        try expect(query.action.map { NSApp.sendAction($0, to: query.target, from: query) } == true, "native search input dispatches its real search action")
        try wait("search returns the selected root's file") { table.numberOfRows == 1 }
        let result = try require(table.view(atColumn: 0, row: 0, makeIfNecessary: true) as? NSTextField, "workspace search renders its actual filename result")
        try expect(result.stringValue == expectedFile, "workspace search scans the selected root and excludes the previous workspace")
    }

    private static func verifyRelocation(directory: URL, defaults: UserDefaults) throws {
        let support = directory.appendingPathComponent("RelocationSupport")
        let originalURL = directory.appendingPathComponent("旧文件位置.md")
        let movedURL = directory.appendingPathComponent("新文件位置.md")
        let collisionURL = directory.appendingPathComponent("清单已有文件.md")
        let source = "# 原始正文\n\n阅读位置和批注必须随路径迁移。\n"
        try Data(source.utf8).write(to: movedURL)
        try Data("# 已有文件\n".utf8).write(to: collisionURL)
        let seed = ReadingListStore(root: support)
        let original = try seed.upsert(path: originalURL.path, pinned: true, completed: false, progress: 0.67, sourceAnchor: 23)
        _ = try seed.upsert(path: collisionURL.path, progress: 0.2, sourceAnchor: 5)
        try seed.save()
        let seedAnnotations = AnnotationStore(root: support)
        let annotation = try seedAnnotations.add(AnnotationDraft(documentID: UUID(), path: originalURL.path, sourceStart: 23, sourceEnd: 29, quote: "随路径迁移", note: "保留这条笔记"))
        try expect(seedAnnotations.save().errors.isEmpty, "relocation fixture persists its original annotation")
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("relocation fixture restoration") { !coordinator.reader.isRestoringForTests }
        coordinator.showHome()
        coordinator.relocate(original, to: movedURL)
        let moved = try require(coordinator.reader.homeReadings.first { $0.path == movedURL.path }, "relocation updates the shared reading-list path")
        try expect(moved.id == original.id && moved.pinned == original.pinned && moved.progress == 0.67 && moved.sourceAnchor == 0 && moved.lastLine == 1, "relocation preserves identity, pinning and progress while resetting the reading anchor")
        try expect(!coordinator.reader.homeReadings.contains { $0.path == originalURL.path }, "relocation removes the obsolete path without duplicating metadata")
        let updatedAnnotation = try require(coordinator.reader.homeAnnotations.first { $0.id == annotation.id }, "relocation retains the original annotation identity")
        try expect(updatedAnnotation.path == movedURL.path && updatedAnnotation.sourceStart == 23 && updatedAnnotation.note == annotation.note, "annotation source path migrates without losing its anchor or note")
        let persisted = ReadingListStore(root: support); _ = persisted.load()
        let persistedAnnotations = AnnotationStore(root: support); _ = persistedAnnotations.load()
        try expect(persisted.item(for: movedURL.path)?.id == original.id && persistedAnnotations.items.first { $0.id == annotation.id }?.path == movedURL.path, "relocation persists both reading records and annotations")
        let beforeCollision = coordinator.reader.homeReadings
        coordinator.relocate(moved, to: collisionURL)
        try expect(coordinator.reader.homeReadings == beforeCollision, "relocating onto another existing record is rejected without merging or deleting identities")
        try expect(try Data(contentsOf: movedURL) == Data(source.utf8), "metadata relocation never rewrites the source document")
        try expect(coordinator.confirmQuit(), "rejected metadata relocation can still exit after pending state is persisted")
    }

    private static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    private static func visibleText(_ root: NSView) -> String { descendants(root).compactMap { $0 as? NSTextField }.filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue).joined(separator: "\n") }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() {
            guard Date() < deadline else { throw failure("Timed out: " + description) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ReadingHomeWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
