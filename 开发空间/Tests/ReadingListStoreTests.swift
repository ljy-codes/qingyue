import Foundation
import Darwin

@main
struct ReadingListStoreTests {
    private static var checks = 0
    private static var groups = 0

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-reading-list-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        func fixture(_ name: String) -> URL { root.appendingPathComponent(name) }

        try group("Legacy records migrate historical time without changing their position") {
            let path = fixture("legacy.txt"); try Data("one\ntwo\nthree".utf8).write(to: path)
            let support = fixture("legacy-support")
            try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
            let historical = Date(timeIntervalSince1970: 1_700_000_000)
            let legacy = ReadingListItem(id: UUID(), path: path.path, pinned: true, completed: false,
                                         progress: 0.4, sourceAnchor: 4, updatedAt: historical)
            let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
            // nil optionals are absent, matching pre-0.6.7 JSON.
            try encoder.encode([legacy]).write(to: support.appendingPathComponent("ReadingList.json"))
            let store = ReadingListStore(root: support)
            expect(store.load().isEmpty, "old JSON decodes")
            let migrated = store.item(for: path.path)!
            expect(migrated.lastOpenedAt == historical && migrated.sourceAnchor == 4 && migrated.lastLine == nil,
                   "migration uses original updatedAt and preserves unknown line/position")
            expect(migrated.fileIdentity != nil && store.hasUnsavedChanges, "identity baseline and migration are queued for save")
            let automatic = try store.upsert(path: path.path, pinned: false, sourceAnchor: 8,
                                             now: historical.addingTimeInterval(20), lastLine: 3)
            expect(automatic.lastOpenedAt == historical, "automatic position and pin updates do not refresh last choice")
            let selectedAt = historical.addingTimeInterval(30)
            let selected = try store.upsert(path: path.path, now: selectedAt, lastOpenedAt: selectedAt)
            expect(selected.lastOpenedAt == selectedAt, "explicit choice refreshes its separate timestamp")
            try store.save()
            let fresh = ReadingListStore(root: support)
            expect(fresh.load().isEmpty && !fresh.hasUnsavedChanges, "migration persists without recurring dirty state")
            expect(fresh.item(for: path.path)?.lastLine == 3 && fresh.item(for: path.path)?.lastOpenedAt == selectedAt,
                   "line and choice time round-trip")
        }

        try group("A same-path replacement while closed invalidates position and retains management state") {
            let path = fixture("replacement.txt"), support = fixture("replacement-support")
            try Data("old text".utf8).write(to: path)
            let store = ReadingListStore(root: support)
            let previous = try store.upsert(path: path.path, pinned: true, completed: true, sourceAnchor: 7,
                                            now: Date(timeIntervalSince1970: 1_700_000_010.25), lastLine: 4)
            expect(previous.fileIdentity != nil, "local filesystem supplies persistent identity")
            try store.save()
            try replace(path, with: "new text")
            let fresh = ReadingListStore(root: support)
            expect(fresh.load().isEmpty, "replacement detection is silent")
            let item = fresh.item(for: path.path)!
            expect(item.sourceAnchor == 0 && item.lastLine == 1, "old anchor and line are reset")
            expect(item.id == previous.id && item.pinned && item.completed && item.progress == 1,
                   "identity, pin, completion and progress survive")
            expect(item.lastOpenedAt == previous.lastOpenedAt && item.fileIdentity != previous.fileIdentity,
                   "new baseline does not change the user's historical choice")
            expect(fresh.invalidatedPaths.contains(path.path), "old session anchors remain invalidated")
            try fresh.save()
            try expect(try fresh.reconcileIdentity(path: path.path), "rechecking and saving cannot erase the startup invalidation")
            fresh.clearInvalidatedPaths()
            try expect(!(try fresh.reconcileIdentity(path: path.path)), "coordinator explicitly ends old recovery invalidation")
            let persisted = ReadingListStore(root: support)
            expect(persisted.load().isEmpty && persisted.item(for: path.path)?.sourceAnchor == 0,
                   "reset position persists across a second launch")
        }

        try group("In-place content changes and our own atomic save preserve reading position") {
            let path = fixture("save.txt"), support = fixture("save-support")
            try Data("old content".utf8).write(to: path)
            let store = ReadingListStore(root: support)
            let original = try store.upsert(path: path.path, progress: 0.5, sourceAnchor: 5,
                                            now: Date(timeIntervalSince1970: 1_700_000_020.5), lastLine: 2)
            let handle = try FileHandle(forWritingTo: path)
            try handle.truncate(atOffset: 0); try handle.write(contentsOf: Data("new content, same inode".utf8)); try handle.close()
            try expect(!(try store.reconcileIdentity(path: path.path)), "content length/mtime do not define identity")
            expect(store.item(for: path.path)?.sourceAnchor == 5, "in-place update preserves anchor")
            try replace(path, with: "our atomic save")
            try store.refreshIdentityAfterSave(path: path.path)
            try expect(!(try store.reconcileIdentity(path: path.path)), "own successful save adopts its replacement identity")
            try store.save()
            let fresh = ReadingListStore(root: support)
            expect(fresh.load().isEmpty && fresh.item(for: path.path)?.sourceAnchor == 5 && fresh.item(for: path.path)?.lastLine == 2,
                   "own atomic save retains position after reopening")
            expect(fresh.item(for: path.path)?.lastOpenedAt == original.lastOpenedAt, "save does not count as a user selection")
        }

        try group("Missing files are silent and relocation starts at the first line") {
            let path = fixture("missing.txt"), support = fixture("missing-support")
            try Data("saved file".utf8).write(to: path)
            let store = ReadingListStore(root: support)
            let original = try store.upsert(path: path.path, progress: 0.7, sourceAnchor: 8,
                                            now: Date(timeIntervalSince1970: 1_700_000_040.25), lastLine: 3)
            try store.save(); try FileManager.default.removeItem(at: path)
            let fresh = ReadingListStore(root: support)
            expect(fresh.load().isEmpty && fresh.hasUnsavedChanges, "missing path resets without a startup warning")
            expect(fresh.item(for: path.path)?.sourceAnchor == 0 && fresh.item(for: path.path)?.lastLine == 1,
                   "missing record is retained at the first line")
            let destination = fixture("relocated.txt"); try Data("found file".utf8).write(to: destination)
            try fresh.relocate(path: path.path, to: destination.path)
            let moved = fresh.item(for: destination.path)!
            expect(moved.id == original.id && moved.sourceAnchor == 0 && moved.lastLine == 1 && moved.fileIdentity != nil,
                   "relocation binds a fresh identity without an old anchor")
            expect(moved.lastOpenedAt == original.lastOpenedAt, "relocation alone does not alter explicit selection time")
        }

        try group("Permission failures never masquerade as deletion or corrupt the reading list") {
            let privateFolder = fixture("inaccessible"), support = fixture("permission-support")
            try FileManager.default.createDirectory(at: privateFolder, withIntermediateDirectories: true)
            let path = privateFolder.appendingPathComponent("file.txt")
            try Data("keep position".utf8).write(to: path)
            let store = ReadingListStore(root: support)
            _ = try store.upsert(path: path.path, sourceAnchor: 5, lastLine: 2); try store.save()
            if geteuid() != 0 {
                guard chmod(privateFolder.path, 0) == 0 else { fatalError("Could not create permission fixture") }
                defer { _ = chmod(privateFolder.path, 0o700) }
                let fresh = ReadingListStore(root: support)
                expect(!fresh.load().isEmpty, "permission failure remains visible")
                expect(fresh.item(for: path.path)?.sourceAnchor == 5 && fresh.item(for: path.path)?.lastLine == 2,
                       "permission failure keeps position")
                expect(fresh.invalidatedPaths.isEmpty && FileManager.default.fileExists(atPath: support.appendingPathComponent("ReadingList.json").path),
                       "permission failure does not invalidate or quarantine the list")
            }
            expect(!LocalFileIdentity.isMissing(NSError(domain: NSPOSIXErrorDomain, code: Int(EACCES))),
                   "EACCES is not classified as missing")
        }

        try group("Invalid line updates cannot partially mutate a record") {
            let path = fixture("validation.txt"); try Data("text".utf8).write(to: path)
            let store = ReadingListStore(root: fixture("validation-support"))
            _ = try store.upsert(path: path.path, sourceAnchor: 2, lastLine: 1)
            let before = store.items
            do { _ = try store.upsert(path: path.path, pinned: true, lastLine: 0); fatalError("Expected invalid line rejection") }
            catch ReadingListStoreError.invalid { checks += 1 }
            expect(store.items == before, "failed update leaves all fields unchanged")
            let known = LocalFileIdentity(volumeUUID: "test-volume", fileNumber: 7, birthSeconds: 1, birthNanoseconds: 5)
            let reused = LocalFileIdentity(volumeUUID: "test-volume", fileNumber: 7, birthSeconds: 2, birthNanoseconds: 5)
            expect(!known.matches(reused), "birth time catches a reused file number")
        }
        try group("Two choices within the same second retain their order on disk") {
            let support = fixture("subsecond-support"), store = ReadingListStore(root: support)
            let a = fixture("fast-a.txt"), b = fixture("fast-b.txt")
            try Data("a".utf8).write(to: a); try Data("b".utf8).write(to: b)
            let first = Date(timeIntervalSince1970: 1_700_000_030.25), last = first.addingTimeInterval(0.25)
            _ = try store.upsert(path: a.path, now: first, lastOpenedAt: first)
            _ = try store.upsert(path: b.path, now: last, lastOpenedAt: last)
            try store.save()
            let fresh = ReadingListStore(root: support)
            expect(fresh.load().isEmpty, "precise choice timestamps decode")
            expect(fresh.item(for: a.path)?.lastOpenedAt == first && fresh.item(for: b.path)?.lastOpenedAt == last,
                   "choice timestamps preserve subsecond precision")
            let latest = fresh.items.max { ($0.lastOpenedAt ?? $0.updatedAt) < ($1.lastOpenedAt ?? $1.updatedAt) }
            expect(latest?.path == b.path, "last explicit file remains newest after restarting")
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let disk = try Data(contentsOf: support.appendingPathComponent("ReadingList.json"))
            let decoded = try decoder.decode([ReadingListItem].self, from: disk)
            expect(decoded.last?.lastOpenedAt == last, "direct ISO decoder also accepts the new numeric field")
            var legacyObjects = try JSONSerialization.jsonObject(with: disk) as! [[String: Any]]
            legacyObjects[0]["lastOpenedAt"] = "2023-11-14T22:13:20Z"
            let legacyData = try JSONSerialization.data(withJSONObject: legacyObjects)
            let legacyDecoded = try decoder.decode([ReadingListItem].self, from: legacyData)
            expect(legacyDecoded.first?.lastOpenedAt == Date(timeIntervalSince1970: 1_700_000_000),
                   "previous ISO timestamps remain compatible")
        }
        print("ReadingListStoreTests: \(groups) groups, \(checks) checks passed")
    }

    private static func replace(_ url: URL, with text: String) throws {
        let temporary = url.deletingLastPathComponent().appendingPathComponent("replacement-\(UUID().uuidString).txt")
        try Data(text.utf8).write(to: temporary)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard rename(temporary.path, url.path) == 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    }
    private static func group(_ title: String, _ body: () throws -> Void) rethrows { try body(); groups += 1; print("PASS \(title)") }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ title: String) rethrows {
        guard try condition() else { fatalError(title) }; checks += 1
    }
}
