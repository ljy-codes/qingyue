import AppKit

/// State combinations missed by the original homepage routing tests. All file
/// choices are explicit URLs; no system picker or production defaults are used.
@main
struct ReadingHomeStateTests {
    private static var checks = 0
    private static var suites: [String] = []
    private static let source = (0..<300).map { "第 \($0) 段，阅读位置与未保存正文需要独立保留。 ABC 😀\n\n" }.joined()

    private struct Fixture {
        let root: URL
        let support: URL
        let old: URL
        let moved: URL
        let other: URL
        let defaults: UserDefaults
        let coordinator: ReadingHomeCoordinator
        var reader: ReaderWindow { coordinator.reader }
    }

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-home-state-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let protected: Set<String> = ["recent", "positions", "homeRhythm", "readingFont", "lineSpacing", "paragraphSpacing", "readingWidth", "workspaceRoot"]
        let before = UserDefaults.standard.dictionaryRepresentation().filter { protected.contains($0.key) }
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            suites.forEach { UserDefaults(suiteName: $0)?.removePersistentDomain(forName: $0) }
            try? FileManager.default.removeItem(at: root)
        }
        print("RUN completed progress across home, scrolling, tabs and restart")
        try completedProgress(root)
        for background in [false, true] {
            print("RUN relocation with \(background ? "background" : "active") source tab")
            try cleanRelocation(root, background: background)
        }
        for blocked in ["none", "ReadingList.json", "Annotations.json", "Bookmarks.json", "Session.json"] {
            print("RUN dirty relocation with blocked \(blocked)")
            try dirtyRelocation(root, blocked: blocked)
        }
        for target in ["clean-tab", "dirty-tab", "symlink-tab", "reading-record"] {
            print("RUN relocation conflict with \(target)")
            try relocationConflict(root, target: target)
        }
        print("RUN dangling source alias with a real-path tab")
        try sourceAliasRelocation(root, duplicateRecord: false)
        print("RUN duplicate source alias records are rejected")
        try sourceAliasRelocation(root, duplicateRecord: true)
        print("RUN retargeted source alias cannot migrate unrelated metadata")
        try retargetedSourceAlias(root)
        for rhythm in ReadingRhythm.allCases {
            print("RUN coordinator typography restoration: \(rhythm.rawValue)")
            try rhythmRestoration(root, rhythm: rhythm)
        }
        let after = UserDefaults.standard.dictionaryRepresentation().filter { protected.contains($0.key) }
        try expect(NSDictionary(dictionary: before).isEqual(to: after), "all state combinations leave standard application preferences unchanged")
        print("ReadingHomeStateTests: \(checks) checks passed")
    }

    private static func fixture(_ base: URL, _ name: String, rhythm: ReadingRhythm = .still) throws -> Fixture {
        let root = base.appendingPathComponent(name)
        let support = root.appendingPathComponent("Support")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let old = root.appendingPathComponent("Before.txt"), moved = root.appendingPathComponent("After.txt"), other = root.appendingPathComponent("Other.txt")
        try Data(source.utf8).write(to: old)
        try Data("另一份干净文档。\n".utf8).write(to: other)
        let suite = "qingyue-home-state-" + UUID().uuidString
        suites.append(suite)
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(true, forKey: "restoreSession")
        defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defaults.set(rhythm.rawValue, forKey: ReadingRhythm.preferenceKey)
        defaults.set("PingFang SC", forKey: "readingFont")
        defaults.set(12.0, forKey: "lineSpacing")
        defaults.set(21.0, forKey: "paragraphSpacing")
        defaults.set(840.0, forKey: "readingWidth")
        defaults.set([old.path: [0.0, 0, 0, 0, 0, 1, 120]], forKey: "positions")
        let list = ReadingListStore(root: support)
        _ = try list.upsert(path: old.path, pinned: true, progress: 0.42, sourceAnchor: 120)
        try list.save()
        let seedID = UUID()
        let annotations = AnnotationStore(root: support)
        _ = try annotations.add(AnnotationDraft(documentID: seedID, path: old.path, sourceStart: 0, sourceEnd: 5, quote: "第 0 段", note: "迁移后仍保留"))
        try expect(annotations.save().errors.isEmpty, "state fixture stores its annotation")
        let bookmarks = BookmarkStore(root: support)
        _ = try bookmarks.add(documentID: seedID, path: old.path, sourceAnchor: 120, text: source)
        try bookmarks.save()
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("initial workspace restoration") { !coordinator.reader.isRestoringForTests }
        return Fixture(root: root, support: support, old: old, moved: moved, other: other, defaults: defaults, coordinator: coordinator)
    }

    private static func open(_ fixture: Fixture, _ url: URL, anchor: Int = 120) throws {
        fixture.coordinator.openLocation(path: url.path, sourceAnchor: anchor)
        try wait("open " + url.lastPathComponent) { fixture.reader.window?.representedURL?.standardizedFileURL == url.standardizedFileURL }
        fixture.reader.window?.contentView?.layoutSubtreeIfNeeded()
        pump(0.05)
    }

    private static func completedProgress(_ base: URL) throws {
        let fixture = try Self.fixture(base, "completed")
        try open(fixture, fixture.old, anchor: source.utf16.count / 3)
        fixture.reader.markCurrentRead(nil)
        try completed(fixture, "explicit mark")
        fixture.coordinator.showHome()
        try completed(fixture, "return home")
        try open(fixture, fixture.old, anchor: source.utf16.count / 2)
        try completed(fixture, "reopen completed source")
        try open(fixture, fixture.other, anchor: 0)
        fixture.reader.previousTab(nil)
        try wait("switch back to completed source") { fixture.reader.window?.representedURL == fixture.old }
        try completed(fixture, "switch tabs")

        let preview = try Self.preview(fixture.reader)
        let scroll = try require(preview.enclosingScrollView, "reading preview has an actual scroll view")
        preview.layoutManager?.ensureLayout(forCharacterRange: NSRange(location: 0, length: preview.string.utf16.count))
        let oldAnchor = fixture.reader.sourceAnchorForTests
        let y = max(0, (preview.frame.height - scroll.contentSize.height) * 0.75)
        try expect(y > 100, "long reading fixture can really scroll")
        preview.setSelectedRange(NSRange(location: preview.string.utf16.count, length: 0))
        scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
        scroll.reflectScrolledClipView(scroll.contentView)
        NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        try wait("actual preview scroll updates its source anchor") { fixture.reader.sourceAnchorForTests != oldAnchor && fixture.reader.sourceAnchorForTests > 0 }
        fixture.coordinator.showHome()
        try completed(fixture, "real preview scrolling")
        let savedAnchor = try item(fixture, fixture.old).sourceAnchor
        try expect(savedAnchor != oldAnchor, "completion preserves the newly scrolled source anchor")
        try expect(fixture.coordinator.confirmQuit(), "clean completed workspace can persist for restart")
        let restarted = ReadingHomeCoordinator(supportDirectory: fixture.support, defaults: fixture.defaults)
        try wait("restart completed workspace") { !restarted.reader.isRestoringForTests && restarted.reader.documentCountForTests == 2 }
        let record = try require(restarted.reader.homeReadings.first { $0.path == fixture.old.path }, "restart retains completed reading record")
        try expect(record.completed && record.progress == 1 && record.sourceAnchor == savedAnchor, "restart retains completed progress and the last source anchor independently")
        restarted.openLocation(path: fixture.old.path, sourceAnchor: record.sourceAnchor)
        try wait("continue completed source after restart") { restarted.reader.window?.representedURL == fixture.old }
        try expect(restarted.reader.sourceAnchorForTests == savedAnchor && restarted.reader.documentCountForTests == 2, "continue after restart preserves the exact anchor without another tab")
        try expect(restarted.confirmQuit(), "restarted completed workspace exits cleanly")
    }

    private static func completed(_ fixture: Fixture, _ context: String) throws {
        let live = try item(fixture, fixture.old)
        let disk = ReadingListStore(root: fixture.support); _ = disk.load()
        let persisted = try require(disk.item(for: fixture.old.path), "completed reading persists: " + context)
        try expect(live.completed && live.progress == 1 && persisted.completed && persisted.progress == 1, "whole progress stays complete after " + context)
    }

    private static func cleanRelocation(_ base: URL, background: Bool) throws {
        let fixture = try Self.fixture(base, background ? "background" : "active")
        try open(fixture, fixture.old)
        let id = try documentID(fixture.reader, path: fixture.old)
        if background { try open(fixture, fixture.other, anchor: 0) }
        fixture.coordinator.showHome()
        let count = fixture.reader.documentCountForTests
        let original = try item(fixture, fixture.old)
        try FileManager.default.moveItem(at: fixture.old, to: fixture.moved)
        try fixture.reader.homeRelocateReading(original, to: fixture.moved)
        try expect(try item(fixture, fixture.moved).id == original.id, "relocation preserves the original reading-record UUID")
        try expect(fixture.reader.window?.representedURL == (background ? fixture.other : fixture.moved), "relocation updates active identity while preserving an unrelated active tab")
        try migrated(fixture, id: id)
        fixture.coordinator.showHome()
        try expect(!fixture.reader.homeReadings.contains { $0.path == fixture.old.path }, "reentering home cannot resurrect the old source path")
        try open(fixture, fixture.moved, anchor: 240)
        try expect(fixture.reader.documentCountForTests == count && fixture.reader.sourceAnchorForTests == 240, "continuing a relocated source reuses its existing tab and requested anchor")
        try expect(try documentID(fixture.reader, path: fixture.moved) == id, "relocation preserves the source document UUID")
        try expect(try Data(contentsOf: fixture.moved) == Data(source.utf8), "clean relocation leaves all original bytes unchanged")
        try expect(fixture.coordinator.confirmQuit(), "clean relocated workspace persists normally")
        let restarted = ReadingHomeCoordinator(supportDirectory: fixture.support, defaults: fixture.defaults)
        try wait("restart relocated workspace") { !restarted.reader.isRestoringForTests }
        try expect(restarted.reader.documentCountForTests == count && restarted.reader.homeOpenDocumentText[fixture.old.path] == nil && restarted.reader.homeOpenDocumentText[fixture.moved.path] == source, "restart restores the new document path without an obsolete buffer")
        try expect(restarted.confirmQuit(), "restarted relocated workspace exits cleanly")
    }

    private static func dirtyRelocation(_ base: URL, blocked: String) throws {
        let fixture = try Self.fixture(base, "dirty-" + blocked)
        try open(fixture, fixture.old)
        fixture.reader.toggleReading(nil)
        let editor = try Self.editor(fixture.reader)
        let id = try documentID(fixture.reader, path: fixture.old)
        editor.breakUndoCoalescing()
        editor.insertText("未保存的追加内容 😀", replacementRange: NSRange(location: editor.string.utf16.count, length: 0))
        editor.breakUndoCoalescing()
        let modified = editor.string
        try expect(fixture.reader.window?.isDocumentEdited == true, "real editor insertion creates a dirty source buffer")
        let original = try item(fixture, fixture.old)
        try FileManager.default.moveItem(at: fixture.old, to: fixture.moved)
        let blockedURL = fixture.support.appendingPathComponent(blocked)
        let preservedURL = fixture.support.appendingPathComponent(blocked + ".preserved")
        if blocked != "none" {
            if FileManager.default.fileExists(atPath: blockedURL.path) { try FileManager.default.moveItem(at: blockedURL, to: preservedURL) }
            try FileManager.default.createDirectory(at: blockedURL, withIntermediateDirectories: false)
        }
        var failed = false
        do { try fixture.reader.homeRelocateReading(original, to: fixture.moved) } catch { failed = true }
        try expect(failed == (blocked != "none"), "relocation reports the actual persistence outcome for " + blocked)
        try expect(fixture.reader.homeOpenDocumentText[fixture.moved.path] == modified && fixture.reader.homeOpenDocumentText[fixture.old.path] == nil, "a failed metadata write still keeps the rebound dirty buffer and removes its old identity")
        if blocked != "none" {
            try expect(fixture.reader.homeHasPendingMetadata, "failed relocation retains pending state for retry")
            fixture.coordinator.showHome()
            try expect(!fixture.reader.homeReadings.contains { $0.path == fixture.old.path }, "returning home during a save failure cannot recreate the old record")
            try expect(!fixture.coordinator.confirmQuit(), "pending relocation write failures prevent quitting without opening a document panel")
            try FileManager.default.removeItem(at: blockedURL)
            if FileManager.default.fileExists(atPath: preservedURL.path) { try FileManager.default.moveItem(at: preservedURL, to: blockedURL) }
            fixture.coordinator.retrySave()
        }
        try expect(!fixture.reader.homeHasPendingMetadata, "successful retry clears every relocation persistence failure")
        try expect(try item(fixture, fixture.moved).id == original.id, "dirty relocation and retry retain the original reading-record UUID")
        try migrated(fixture, id: id)
        let draftURL = fixture.support.appendingPathComponent("Drafts/" + id.uuidString + ".json")
        let draft = try JSONDecoder().decode(TextFile.RecoverySnapshot.self, from: Data(contentsOf: draftURL))
        try expect(draft.id == id && draft.path == fixture.moved.path && draft.text == modified && draft.baselineText == source, "relocation immediately persists the same UUID draft with new path, dirty text and original baseline")
        try expect(try Data(contentsOf: fixture.moved) == Data(source.utf8), "dirty relocation and retries never save editor text into the original file")
        fixture.reader.undoEdit(nil)
        try expect(editor.string == source && fixture.reader.window?.isDocumentEdited == false, "the original undo manager survives relocation and metadata retry")
        fixture.reader.redoEdit(nil)
        try expect(editor.string == modified && fixture.reader.window?.isDocumentEdited == true, "redo also survives the rebound buffer")
        fixture.reader.undoEdit(nil)
        try expect(fixture.coordinator.confirmQuit(), "the now-clean relocated source can finish its isolated session")
    }

    private static func migrated(_ fixture: Fixture, id: UUID) throws {
        let disk = ReadingListStore(root: fixture.support); _ = disk.load()
        try expect(disk.item(for: fixture.old.path) == nil && disk.item(for: fixture.moved.path)?.id == fixture.reader.homeReadings.first { $0.path == fixture.moved.path }?.id, "only the new reading-list identity is durable")
        let annotations = AnnotationStore(root: fixture.support); _ = annotations.load()
        let bookmarks = BookmarkStore(root: fixture.support); _ = bookmarks.load()
        try expect(!annotations.items.isEmpty && annotations.items.allSatisfy { $0.path == fixture.moved.path && $0.documentID == id && $0.note == "迁移后仍保留" }, "annotation paths and document identity migrate together")
        try expect(!bookmarks.items.isEmpty && bookmarks.items.allSatisfy { $0.path == fixture.moved.path && $0.documentID == id && $0.sourceAnchor == 120 }, "bookmark paths, UUID and anchors migrate together")
        let session = try Self.session(fixture.support)
        try expect(session.entries.contains { $0.id == id && $0.path == fixture.moved.path } && !session.entries.contains { $0.path == fixture.old.path }, "new path and same UUID are persisted in Session.json before relocation returns")
        let recent = fixture.defaults.stringArray(forKey: "recent") ?? []
        let positions = fixture.defaults.dictionary(forKey: "positions") ?? [:]
        try expect(recent.contains(fixture.moved.path) && !recent.contains(fixture.old.path) && positions[fixture.old.path] == nil && positions[fixture.moved.path] != nil, "recent files and saved positions migrate without an obsolete path")
    }

    private static func relocationConflict(_ base: URL, target: String) throws {
        let fixture = try Self.fixture(base, "conflict-" + target)
        try open(fixture, fixture.old)
        try Data(source.utf8).write(to: fixture.moved)
        var targetEditor: EditorTextView?
        if target == "reading-record" {
            // Reload a coordinator seeded with an independent destination
            // record, without keeping any destination document open.
            try expect(fixture.coordinator.confirmQuit(), "record conflict fixture flushes its clean source")
            let disk = ReadingListStore(root: fixture.support); _ = disk.load()
            _ = try disk.upsert(path: fixture.moved.path, progress: 0.2, sourceAnchor: 7); try disk.save()
            let restarted = ReadingHomeCoordinator(supportDirectory: fixture.support, defaults: fixture.defaults)
            try wait("record collision workspace") { !restarted.reader.isRestoringForTests }
            try FileManager.default.removeItem(at: fixture.old)
            try reject(restarted.reader, item: try require(restarted.reader.homeReadings.first { $0.path == fixture.old.path }, "source record survives restart"), to: fixture.moved, expectedReason: "目标文件已有标签或阅读记录")
            try expect(restarted.reader.documentCountForTests == 1, "record-only destination collision does not create a destination tab")
            try expect(restarted.confirmQuit(), "record conflict can finish its clean session")
            return
        }
        let targetURL: URL
        if target == "symlink-tab" {
            targetURL = fixture.root.appendingPathComponent("TargetAlias.txt")
            try FileManager.default.createSymbolicLink(at: targetURL, withDestinationURL: fixture.moved)
        } else { targetURL = fixture.moved }
        try open(fixture, targetURL)
        // Keep the destination tab open but remove its reading record, so the
        // tab conflict guard is exercised independently of record collisions.
        for item in fixture.reader.homeReadings where item.path != fixture.old.path { try fixture.reader.homeRemoveReading(item) }
        if target == "dirty-tab" {
            fixture.reader.toggleReading(nil)
            targetEditor = try editor(fixture.reader)
            targetEditor?.insertText("目标标签自己的未保存内容", replacementRange: NSRange(location: 0, length: 0))
            targetEditor?.breakUndoCoalescing()
        }
        let original = try item(fixture, fixture.old)
        let targetText = targetEditor?.string
        // The destination is a byte-identical copy. Remove the original only
        // after both tabs load, so rejection must come from the target guard.
        try FileManager.default.removeItem(at: fixture.old)
        try reject(fixture.reader, item: original, to: fixture.moved, expectedReason: "目标文件已有标签或阅读记录")
        try expect(fixture.reader.documentCountForTests == 2 && targetEditor?.string == targetText, "destination collision preserves clean or dirty target tabs and their text")
        try expect(try Data(contentsOf: fixture.moved) == Data(source.utf8), "rejected relocation leaves destination bytes unchanged")
        if targetEditor != nil { fixture.reader.undoEdit(nil) }
        try expect(fixture.coordinator.confirmQuit(), "rejected destination collision leaves an otherwise clean session usable")
    }

    private static func reject(_ reader: ReaderWindow, item: ReadingListItem, to destination: URL, expectedReason: String? = nil) throws {
        let beforeItems = reader.homeReadings
        let beforeText = reader.homeOpenDocumentText
        let beforeURL = reader.window?.representedURL
        let beforeIDs = tabButtons(reader).compactMap(\.tabID)
        var failed = false
        var message: String?
        do { try reader.homeRelocateReading(item, to: destination) } catch { failed = true; message = error.localizedDescription }
        try expect(failed, "destination collision rejects relocation explicitly")
        if let expectedReason { try expect(message?.contains(expectedReason) == true, "relocation rejects for the intended preflight reason: " + expectedReason) }
        try expect(reader.homeReadings == beforeItems && reader.homeOpenDocumentText == beforeText && reader.window?.representedURL == beforeURL && tabButtons(reader).compactMap(\.tabID) == beforeIDs, "collision preflight leaves all live identities, records and document buffers unchanged")
    }

    private static func sourceAliasRelocation(_ base: URL, duplicateRecord: Bool) throws {
        let initial = try fixture(base, duplicateRecord ? "source-alias-conflict" : "source-alias")
        let alias = initial.root.appendingPathComponent("SourceAlias.txt")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: initial.old)
        try expect(initial.coordinator.confirmQuit(), "alias fixture can finish before seeding a separate alias reading record")
        let seed = ReadingListStore(root: initial.support); _ = seed.load()
        _ = seed.remove(path: initial.old.path)
        _ = try seed.upsert(path: alias.path, pinned: true, progress: 0.42, sourceAnchor: 120)
        try seed.save()
        let coordinator = ReadingHomeCoordinator(supportDirectory: initial.support, defaults: initial.defaults)
        try wait("source alias restoration") { !coordinator.reader.isRestoringForTests }
        let fixture = Fixture(root: initial.root, support: initial.support, old: initial.old, moved: initial.moved, other: initial.other, defaults: initial.defaults, coordinator: coordinator)
        try open(fixture, fixture.old)
        let id = try documentID(fixture.reader, path: fixture.old)
        if !duplicateRecord, let automatic = fixture.reader.homeReadings.first(where: { $0.path == fixture.old.path }) {
            try fixture.reader.homeRemoveReading(automatic)
        }
        let aliasItem = try item(fixture, alias)
        try FileManager.default.moveItem(at: fixture.old, to: fixture.moved)
        try expect(!FileManager.default.fileExists(atPath: alias.path), "the source alias is actually dangling after the physical file moves")
        if duplicateRecord {
            try reject(fixture.reader, item: aliasItem, to: fixture.moved, expectedReason: "原文件存在多条别名阅读记录")
        } else {
            try fixture.reader.homeRelocateReading(aliasItem, to: fixture.moved)
            try expect(try item(fixture, fixture.moved).id == aliasItem.id, "alias relocation preserves the selected reading-record UUID")
            try expect(fixture.reader.window?.representedURL == fixture.moved && fixture.reader.documentCountForTests == 1, "relocating a dangling alias rebinds the existing real-path tab")
            fixture.coordinator.showHome()
            try expect(!fixture.reader.homeReadings.contains { $0.path == alias.path || $0.path == fixture.old.path }, "neither the dangling alias nor its old real path can resurrect a reading record")
            try migrated(fixture, id: id)
            try open(fixture, fixture.moved)
            try expect(fixture.reader.documentCountForTests == 1 && (try documentID(fixture.reader, path: fixture.moved)) == id, "continuing the alias relocation reuses its original document UUID")
        }
        try expect(try Data(contentsOf: fixture.moved) == Data(source.utf8), "source alias handling never rewrites the physical file")
        try expect(fixture.coordinator.confirmQuit(), "source alias handling leaves a clean session usable")
    }

    private static func retargetedSourceAlias(_ base: URL) throws {
        let initial = try fixture(base, "source-alias-retargeted")
        let alias = initial.root.appendingPathComponent("SourceAlias.txt")
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: initial.old)
        try expect(initial.coordinator.confirmQuit(), "retargeted alias fixture can finish before seeding independent metadata")
        let list = ReadingListStore(root: initial.support); _ = list.load()
        _ = list.remove(path: initial.old.path)
        _ = try list.upsert(path: alias.path, progress: 0.42, sourceAnchor: 120)
        try list.save()
        let annotations = AnnotationStore(root: initial.support); _ = annotations.load()
        let sourceID = try require(annotations.items.first?.documentID, "retargeted alias fixture has source metadata")
        _ = annotations.migratePath(documentID: sourceID, oldPath: initial.old.path, newPath: alias.path)
        let otherID = UUID()
        _ = try annotations.add(AnnotationDraft(documentID: otherID, path: initial.other.path, sourceStart: 0, sourceEnd: 3, quote: "另一份", note: "独立文件的批注"))
        try expect(annotations.save().errors.isEmpty, "independent source and destination annotations are seeded")
        let bookmarks = BookmarkStore(root: initial.support); _ = bookmarks.load()
        _ = bookmarks.migratePath(documentID: sourceID, oldPath: initial.old.path, newPath: alias.path)
        _ = try bookmarks.add(documentID: otherID, path: initial.other.path, sourceAnchor: 2, label: "独立文件的书签", text: "另一份干净文档。\n")
        try bookmarks.save()
        let coordinator = ReadingHomeCoordinator(supportDirectory: initial.support, defaults: initial.defaults)
        try wait("retargeted alias workspace restoration") { !coordinator.reader.isRestoringForTests }
        let fixture = Fixture(root: initial.root, support: initial.support, old: initial.old, moved: initial.moved, other: initial.other, defaults: initial.defaults, coordinator: coordinator)
        try open(fixture, alias)
        let original = try item(fixture, alias)
        let beforeAnnotations = fixture.reader.homeAnnotations
        let metadataNames = ["ReadingList.json", "Annotations.json", "Bookmarks.json"]
        let beforeMetadata = try metadataNames.map { try Data(contentsOf: fixture.support.appendingPathComponent($0)) }
        let otherBytes = try Data(contentsOf: fixture.other)
        try FileManager.default.moveItem(at: fixture.old, to: fixture.moved)
        try FileManager.default.removeItem(at: alias)
        try FileManager.default.createSymbolicLink(at: alias, withDestinationURL: fixture.other)
        try reject(fixture.reader, item: original, to: fixture.moved, expectedReason: "原位置仍有文件，或链接目标已改变")
        let afterMetadata = try metadataNames.map { try Data(contentsOf: fixture.support.appendingPathComponent($0)) }
        try expect(fixture.reader.homeAnnotations == beforeAnnotations && afterMetadata == beforeMetadata, "retargeted source rejection preserves both files' live annotations and all durable metadata bytes")
        try expect(fixture.reader.homeOpenDocumentText[alias.path] == source && fixture.reader.documentCountForTests == 1, "retargeting cannot replace or rebind the original open source buffer")
        try expect(try Data(contentsOf: fixture.moved) == Data(source.utf8) && Data(contentsOf: fixture.other) == otherBytes, "retargeted source rejection leaves original and unrelated file bytes unchanged")
        try expect(fixture.coordinator.confirmQuit(), "retargeted source rejection leaves the isolated clean session usable")
    }

    private static func rhythmRestoration(_ base: URL, rhythm: ReadingRhythm) throws {
        let fixture = try Self.fixture(base, "rhythm-" + rhythm.rawValue, rhythm: rhythm)
        // Prose typography belongs to Markdown. Literal TXT keeps source-editor
        // geometry even while the homepage uses the paper reading rhythm.
        let prose = fixture.root.appendingPathComponent("自有阅读节奏.md")
        try Data("Reading rhythm fixture.\n\n这里验证 Markdown 的阅读字体、行距、段距与版心。\n".utf8).write(to: prose)
        try expect(fixture.coordinator.home.rhythm == rhythm.rawValue, "complete coordinator restores the selected homepage rhythm")
        try open(fixture, prose, anchor: 0)
        print("CHECK initial restored typography: " + rhythm.rawValue)
        try typography(fixture.reader, expected: rhythm.typography(in: fixture.defaults))
        let baseBefore = ReadingTypography.base(in: fixture.defaults)
        fixture.coordinator.showHome()
        try chooseRhythm(fixture, mode: .ink, commit: false)
        try expect(ReadingRhythm.stored(in: fixture.defaults) == rhythm, "cancelled rhythm draft leaves the stored reading preference unchanged")
        try chooseRhythm(fixture, mode: .ink, commit: true)
        try open(fixture, prose, anchor: 0)
        print("CHECK applied paper typography")
        try typography(fixture.reader, expected: ReadingRhythm.ink.typography(in: fixture.defaults))
        for mode in [ReadingRhythm.still, .loom] {
            fixture.coordinator.showHome()
            try chooseRhythm(fixture, mode: mode, commit: true)
            try open(fixture, prose, anchor: 0)
            print("CHECK restored base typography: " + mode.rawValue)
            try typography(fixture.reader, expected: baseBefore)
            try expect(ReadingTypography.base(in: fixture.defaults) == baseBefore, "switching away from paper preserves the user's base typography")
        }
        try expect(fixture.coordinator.confirmQuit(), "rhythm restoration leaves a clean isolated session")
    }

    private static func chooseRhythm(_ fixture: Fixture, mode: ReadingRhythm, commit: Bool) throws {
        let before = ReadingRhythm.stored(in: fixture.defaults)
        fixture.coordinator.showPreferences()
        let window = try require(NSApp.windows.first { $0.isVisible && $0.contentView?.accessibilityIdentifier() == "preferences-content" }, "coordinator presents the real settings window")
        let root = try require(window.contentView, "rhythm settings has native controls")
        let reading = try require(views(root).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == "preferences-section-reading" }, "reading preferences have a native section")
        reading.performClick(nil)
        let popup = try require(views(root).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityIdentifier() == "preferences-rhythm" }, "rhythm moved to the real reading settings")
        popup.selectItem(at: ReadingRhythm.allCases.firstIndex(of: mode)!)
        if let action = popup.action { _ = NSApp.sendAction(action, to: popup.target, from: popup) }
        try expect(ReadingRhythm.stored(in: fixture.defaults) == before, "editing the rhythm preview never persists before Apply")
        let actionID = commit ? "preferences-apply" : "preferences-cancel"
        let action = try require(views(root).compactMap { $0 as? NSButton }.first { $0.accessibilityIdentifier() == actionID }, "settings exposes the intended commit action")
        action.performClick(nil)
        try expect(ReadingRhythm.stored(in: fixture.defaults) == (commit ? mode : before), "only Apply commits the chosen reading rhythm")
    }

    private static func typography(_ reader: ReaderWindow, expected: ReadingTypography) throws {
        let preview = try Self.preview(reader)
        let text = try require(preview.textStorage, "preview has attributed content")
        try expect(text.length > 0, "actual reading preview is populated")
        let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
        let expectedFont = NSFont(name: expected.fontName, size: 15) ?? .systemFont(ofSize: 15)
        let paragraph = text.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle
        try expect(font?.fontName == expectedFont.fontName && paragraph?.lineSpacing == expected.lineSpacing && paragraph?.paragraphSpacing == expected.paragraphSpacing, "actual preview font and paragraph spacing match the selected effective rhythm")
        let scroll = try require(preview.enclosingScrollView, "preview has a layout viewport")
        let expectedWidth = min(max(100, scroll.contentSize.width - 48), expected.width)
        // AppKit may round the split-view divider by one point in its final
        // layout pass; preserve the formula against the actual viewport.
        try expect(abs((preview.textContainer?.containerSize.width ?? 0) - expectedWidth) <= 1, "actual preview width matches its effective rhythm and viewport: actual=\(preview.textContainer?.containerSize.width ?? 0), expected=\(expectedWidth), viewport=\(scroll.contentSize.width), configured=\(expected.width), rhythm=\(ReadingRhythm.stored(in: reader.preferenceDefaults).rawValue), window=\(reader.window?.frame ?? .zero), preview=\(preview.frame)")
    }

    private static func item(_ fixture: Fixture, _ url: URL) throws -> ReadingListItem { try require(fixture.reader.homeReadings.first { $0.path == url.path }, "reading record exists for " + url.lastPathComponent) }
    private static func session(_ support: URL) throws -> WorkspaceSession { try JSONDecoder().decode(WorkspaceSession.self, from: Data(contentsOf: support.appendingPathComponent("Session.json"))) }
    private static func views(_ view: NSView?) -> [NSView] { guard let view else { return [] }; return [view] + view.subviews.flatMap { views($0) } }
    private static func tabButtons(_ reader: ReaderWindow) -> [DraggableTabButton] { views(reader.window?.contentView).compactMap { $0 as? DraggableTabButton } }
    private static func documentID(_ reader: ReaderWindow, path: URL) throws -> UUID { try require(tabButtons(reader).first { $0.toolTip == path.path }?.tabID, "document tab exposes its stable UUID") }
    private static func editor(_ reader: ReaderWindow) throws -> EditorTextView { try require(views(reader.window?.contentView).compactMap { $0 as? EditorTextView }.first, "reader has a real source editor") }
    private static func preview(_ reader: ReaderWindow) throws -> ReadingTextView { try require(views(reader.window?.contentView).compactMap { $0 as? ReadingTextView }.first, "reader has a real reading preview") }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() {
            guard Date() < deadline else { throw failure("Timed out: " + description) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func pump(_ seconds: TimeInterval) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ReadingHomeStateTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
