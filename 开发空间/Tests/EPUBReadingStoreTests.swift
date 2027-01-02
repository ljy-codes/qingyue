import Foundation
import Darwin

@main
struct EPUBReadingStoreTests {
    private static var checks = 0
    private static var groups = 0

    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("EPUBReadingStoreTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let bookURL = root.appendingPathComponent("book.epub")
        try Data("fixture".utf8).write(to: bookURL)
        func support(_ name: String) -> URL { root.appendingPathComponent(name) }

        try group("Locations and styles round-trip and replacement editions reset anchors") {
            let directory = support("round-trip")
            let store = EPUBReadingStore(supportDirectory: directory)
            let openedAt = Date(timeIntervalSince1970: 1_700_000_000.25)
            _ = try store.open(url: bookURL, fingerprint: "first", title: "测试书", author: "作者", now: openedAt)
            let location = EPUBReadingLocation(chapterHref: "OPS/chapter.xhtml", elementID: "p3", quote: "阅读定位", fraction: 0.4, progress: 0.7, chapterIndex: 6, chapterCount: 10, chapterTitle: "第七章")
            let style = EPUBReadingStyle(fontSize: 24, lineHeight: 2, maxWidth: 800, theme: .dark, fontFamily: "Songti SC")
            try store.updateLocation(location, for: bookURL, fingerprint: "first", now: openedAt.addingTimeInterval(1))
            try store.updateStyle(style, for: bookURL, fingerprint: "first", now: openedAt.addingTimeInterval(2))
            try store.save()
            expect(!store.hasUnsavedChanges && store.lastSaveError == nil, "successful save clears dirty state")

            let fresh = EPUBReadingStore(supportDirectory: directory)
            let restored = fresh.record(for: bookURL)
            expect(fresh.loadWarning == nil && !fresh.isStorageProtected && restored?.location == location && restored?.style == style, "position, chapter metadata and style survive a fresh store")
            expect(restored?.lastOpenedAt == openedAt, "subsecond open time survives")
            var blackStyle = style; blackStyle.theme = .black
            try fresh.updateStyle(blackStyle, for: bookURL, fingerprint: "first", now: openedAt.addingTimeInterval(3))
            try fresh.save()
            expect(EPUBReadingStore(supportDirectory: directory).record(for: bookURL)?.style.theme == .black, "black-on-white theme persists across store reloads")
            try fresh.updateStyle(style, for: bookURL, fingerprint: "first", now: openedAt.addingTimeInterval(4))
            try fresh.save()
            let replacement = try fresh.open(url: bookURL, fingerprint: "second", title: "新版本")
            expect(replacement.location == nil && replacement.style == style, "new content clears anchors and keeps typography")
            let before = fresh.records
            expectStoreError(.staleBook, "stale location callback is rejected") {
                try fresh.updateLocation(location, for: bookURL, fingerprint: "first")
            }
            expectStoreError(.staleBook, "stale style callback is rejected") {
                try fresh.updateStyle(EPUBReadingStyle(fontSize: 30), for: bookURL, fingerprint: "first")
            }
            expect(fresh.records == before, "rejected callbacks cannot partially modify the new edition")
            expectStoreError(.invalid(""), "invalid style is rejected") {
                try fresh.updateStyle(EPUBReadingStyle(fontSize: .nan), for: bookURL, fingerprint: "second")
            }
            expect(fresh.records == before, "validation failure leaves the record unchanged")
        }

        try group("Older version-one locations decode without chapter metadata") {
            let directory = support("legacy-location")
            let store = EPUBReadingStore(supportDirectory: directory)
            _ = try store.open(url: bookURL, fingerprint: "legacy", title: "旧版记录")
            let location = EPUBReadingLocation(chapterHref: "OPS/old.xhtml", elementID: "old", textNodePath: [0, 2], textOffset: 3, quote: "保留旧定位", fraction: 0.3, progress: 0.2)
            try store.updateLocation(location, for: bookURL, fingerprint: "legacy")
            try store.save()
            let file = directory.appendingPathComponent("EpubReading.json")
            var document = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
            var records = document["records"] as! [[String: Any]]
            var legacyLocation = records[0]["location"] as! [String: Any]
            for key in ["chapterIndex", "chapterCount", "chapterTitle"] { legacyLocation.removeValue(forKey: key) }
            records[0]["location"] = legacyLocation
            document["records"] = records
            try JSONSerialization.data(withJSONObject: document).write(to: file)

            let fresh = EPUBReadingStore(supportDirectory: directory)
            expect(fresh.loadWarning == nil && fresh.record(for: bookURL)?.location == location, "legacy location retains all text anchors and progress")
            expect(fresh.record(for: bookURL)?.location?.chapterIndex == nil && fresh.record(for: bookURL)?.location?.chapterCount == nil && fresh.record(for: bookURL)?.location?.chapterTitle == nil, "absent metadata stays absent")
            var enriched = location
            enriched.chapterIndex = 1
            enriched.chapterCount = 5
            enriched.chapterTitle = "第二章"
            try fresh.updateLocation(enriched, for: bookURL, fingerprint: "legacy")
            try fresh.save()
            expect(EPUBReadingStore(supportDirectory: directory).record(for: bookURL)?.location == enriched, "legacy record can gain chapter metadata without losing its anchor")

            let before = fresh.records
            for invalid in [EPUBReadingLocation(chapterHref: "one.xhtml", chapterIndex: -1),
                            EPUBReadingLocation(chapterHref: "one.xhtml", chapterCount: 0),
                            EPUBReadingLocation(chapterHref: "one.xhtml", chapterIndex: 5, chapterCount: 5),
                            EPUBReadingLocation(chapterHref: "one.xhtml", chapterTitle: "bad\0title")] {
                expectStoreError(.invalid(""), "invalid chapter metadata is rejected") {
                    try fresh.updateLocation(invalid, for: bookURL, fingerprint: "legacy")
                }
                expect(fresh.records == before && !fresh.hasUnsavedChanges, "invalid chapter metadata cannot mutate or dirty a saved record")
            }
        }

        try group("The 501st book evicts the least recently opened book and clear is explicit") {
            let directory = support("lru")
            let store = EPUBReadingStore(supportDirectory: directory)
            let base = Date(timeIntervalSince1970: 1_700_000_000)
            let urls = (0...EPUBReadingStore.maximumRecords).map { root.appendingPathComponent("lru-\($0).epub") }
            for index in 0..<EPUBReadingStore.maximumRecords {
                _ = try store.open(url: urls[index], fingerprint: "book-\(index)", title: "书 \(index)", now: base.addingTimeInterval(Double(index)))
            }
            try store.save()
            expect(store.records.count == 500, "500 books are retained")
            let before = store.records
            expectStoreError(.invalid(""), "an invalid 501st book is rejected before eviction") {
                _ = try store.open(url: urls[500], fingerprint: "", title: "无效")
            }
            expect(store.records == before && !store.hasUnsavedChanges, "a failed open cannot evict an existing book")
            _ = try store.open(url: urls[0], fingerprint: "book-0", title: "再次打开", now: base.addingTimeInterval(1_000))
            // Location writes do not count as opening a book for the LRU order.
            try store.updateLocation(EPUBReadingLocation(chapterHref: "one.xhtml", fraction: 0.5), for: urls[1], fingerprint: "book-1", now: base.addingTimeInterval(2_000))
            _ = try store.open(url: urls[500], fingerprint: "book-500", title: "第501本", now: base.addingTimeInterval(3_000))
            expect(store.records.count == 500 && store.record(for: urls[1]) == nil, "the least recently opened book is evicted at capacity")
            expect(store.record(for: urls[0]) != nil && store.record(for: urls[500]) != nil, "reopening protects a book and the new book is retained")
            try store.save()
            let fresh = EPUBReadingStore(supportDirectory: directory)
            expect(fresh.loadWarning == nil && fresh.records == store.records, "LRU replacement survives restart")
            try fresh.removeAll()
            expect(fresh.records.isEmpty && fresh.hasUnsavedChanges, "explicit clear removes only the in-memory records until saved")
            expect(EPUBReadingStore(supportDirectory: directory).records.count == 500, "clear waits for the caller's save")
            try fresh.save()
            let empty = EPUBReadingStore(supportDirectory: directory)
            expect(empty.loadWarning == nil && empty.records.isEmpty && !empty.hasUnsavedChanges, "explicit clear persists an empty valid history")
            try empty.removeAll()
            expect(!empty.hasUnsavedChanges, "clearing an empty history is a no-op")
            try expect(try Data(contentsOf: bookURL) == Data("fixture".utf8), "clear never removes or edits a book file")
        }

        try group("Discard restores the latest successful snapshot after a failed save") {
            let directory = support("discard")
            let store = EPUBReadingStore(supportDirectory: directory)
            _ = try store.open(url: bookURL, fingerprint: "first", title: "已保存")
            let location = EPUBReadingLocation(chapterHref: "one.xhtml", fraction: 0.1)
            try store.updateLocation(location, for: bookURL, fingerprint: "first")
            try store.save()
            let saved = store.records
            let file = directory.appendingPathComponent("EpubReading.json")
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
            try store.updateLocation(EPUBReadingLocation(chapterHref: "two.xhtml", fraction: 0.9), for: bookURL, fingerprint: "first")
            expectStoreError(.protectedStorage(""), "a replacement storage directory makes a pending save fail") { try store.save() }
            store.discardUnsavedChanges()
            expect(store.records == saved && !store.hasUnsavedChanges && store.lastSaveError == nil, "discard restores the last successful save and clears the failed pending state")
            try FileManager.default.removeItem(at: file)
            let other = root.appendingPathComponent("other.epub")
            _ = try store.open(url: other, fingerprint: "other", title: "另一本")
            try store.save()
            expect(EPUBReadingStore(supportDirectory: directory).record(for: bookURL)?.location == location, "saving a later book cannot resurrect discarded progress")
            let fresh = EPUBReadingStore(supportDirectory: directory)
            let loaded = fresh.records
            try fresh.removeAll()
            fresh.discardUnsavedChanges()
            expect(fresh.records == loaded && !fresh.hasUnsavedChanges, "discard also restores a snapshot loaded from disk")
        }

        try group("Unreadable saved bytes stay in place and cannot be replaced by an empty store") {
            guard geteuid() != 0 else { return }
            let directory = support("permission-file")
            let original = EPUBReadingStore(supportDirectory: directory)
            _ = try original.open(url: bookURL, fingerprint: "first", title: "保留阅读记忆")
            try original.updateLocation(EPUBReadingLocation(chapterHref: "one.xhtml", fraction: 0.6, progress: 0.6), for: bookURL, fingerprint: "first")
            try original.save()
            let file = directory.appendingPathComponent("EpubReading.json")
            let originalBytes = try Data(contentsOf: file)
            guard chmod(file.path, 0) == 0 else { throw posixError() }
            defer { _ = chmod(file.path, 0o600) }
            let blocked = EPUBReadingStore(supportDirectory: directory)
            expect(blocked.isStorageProtected && blocked.loadWarning != nil && blocked.records.isEmpty, "read permission failure exposes protected storage")
            expect(blocked.recoveryFileURL == nil && FileManager.default.fileExists(atPath: file.path), "permission failure never quarantines the original file")
            _ = try blocked.open(url: bookURL, fingerprint: "second", title: "新的内存记录")
            expectStoreError(.protectedStorage(""), "a later save cannot overwrite unreadable original bytes") { try blocked.save() }
            expect(blocked.hasUnsavedChanges && blocked.lastSaveError != nil, "failed save keeps the pending in-memory state")
            guard chmod(file.path, 0o600) == 0 else { throw posixError() }
            expectStoreError(.protectedStorage(""), "restoring permissions does not turn an unverified empty snapshot into authority") { try blocked.save() }
            try blocked.removeAll()
            expectStoreError(.protectedStorage(""), "an explicit clear cannot bypass unreadable-storage protection") { try blocked.save() }
            blocked.discardUnsavedChanges()
            expect(blocked.isStorageProtected && blocked.records.isEmpty && !blocked.hasUnsavedChanges, "discard does not release unreadable-storage protection")
            try expect(try Data(contentsOf: file) == originalBytes, "saved bytes remain exact")
            try expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["EpubReading.json"], "no misleading corrupt recovery file is created")
            let recovered = EPUBReadingStore(supportDirectory: directory)
            expect(recovered.record(for: bookURL)?.location?.fraction == 0.6 && recovered.loadWarning == nil && !recovered.isStorageProtected, "a fresh store reads the original memory after access is restored")
        }

        try group("Directory access failures preserve saved bytes and block later writes") {
            guard geteuid() != 0 else { return }
            let directory = support("permission-directory")
            let original = EPUBReadingStore(supportDirectory: directory)
            _ = try original.open(url: bookURL, fingerprint: "first", title: "目录权限测试")
            try original.save()
            let file = directory.appendingPathComponent("EpubReading.json")
            let originalBytes = try Data(contentsOf: file)
            guard chmod(directory.path, 0) == 0 else { throw posixError() }
            defer { _ = chmod(directory.path, 0o700) }
            let blocked = EPUBReadingStore(supportDirectory: directory)
            expect(blocked.isStorageProtected && blocked.loadWarning != nil && blocked.recoveryFileURL == nil, "metadata permission failure is reported without quarantine")
            _ = try blocked.open(url: bookURL, fingerprint: "second", title: "暂存")
            expectStoreError(.protectedStorage(""), "metadata read failure blocks writes") { try blocked.save() }
            guard chmod(directory.path, 0o700) == 0 else { throw posixError() }
            try expect(try Data(contentsOf: file) == originalBytes, "metadata failure does not change the original")
        }

        try group("Confirmed malformed data is preserved separately before a new store is saved") {
            let directory = support("corrupt")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let file = directory.appendingPathComponent("EpubReading.json")
            let invalidBytes = Data("{truncated".utf8)
            try invalidBytes.write(to: file)
            let store = EPUBReadingStore(supportDirectory: directory)
            expect(store.loadWarning != nil && store.recoveryFileURL != nil, "parse failure is visible and has a recovery copy")
            try expect(try Data(contentsOf: store.recoveryFileURL!) == invalidBytes, "quarantine preserves exact malformed bytes")
            _ = try store.open(url: bookURL, fingerprint: "new", title: "可保存新记忆")
            try store.save()
            expect(EPUBReadingStore(supportDirectory: directory).record(for: bookURL)?.fingerprint == "new", "new valid memory saves after confirmed corruption")
            try expect(try Data(contentsOf: store.recoveryFileURL!) == invalidBytes, "later save retains recovery bytes")
        }

        try group("A nonregular saved path is never moved or replaced") {
            let directory = support("nonregular")
            let file = directory.appendingPathComponent("EpubReading.json")
            try FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
            let marker = file.appendingPathComponent("keep")
            try Data("keep".utf8).write(to: marker)
            let store = EPUBReadingStore(supportDirectory: directory)
            expect(store.isStorageProtected && store.loadWarning != nil && store.recoveryFileURL == nil, "nonregular storage remains in place")
            _ = try store.open(url: bookURL, fingerprint: "new", title: "不会替换目录")
            expectStoreError(.protectedStorage(""), "nonregular storage blocks saves") { try store.save() }
            try expect(try Data(contentsOf: marker) == Data("keep".utf8), "directory and child contents survive")
        }
        print("EPUBReadingStoreTests: \(groups) groups, \(checks) checks passed")
    }

    private static func posixError() -> NSError { NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
    private static func group(_ title: String, _ body: () throws -> Void) rethrows { try body(); groups += 1; print("PASS \(title)") }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ title: String) rethrows {
        guard try condition() else { fatalError(title) }; checks += 1
    }
    private static func expectStoreError(_ expected: EPUBReadingStoreError, _ title: String, _ body: () throws -> Void) {
        do { try body(); fatalError(title) }
        catch {
            let matches: Bool
            switch (expected, error) {
            case (.staleBook, EPUBReadingStoreError.staleBook),
                 (.invalid, EPUBReadingStoreError.invalid),
                 (.protectedStorage, EPUBReadingStoreError.protectedStorage): matches = true
            default: matches = false
            }
            guard matches else { fatalError("\(title): unexpected \(error)") }
            checks += 1
        }
    }
}
