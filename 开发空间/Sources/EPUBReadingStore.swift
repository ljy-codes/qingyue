import Foundation

enum EPUBReadingTheme: String, Codable, CaseIterable {
    case paper, dark, light, black
}

struct EPUBReadingStyle: Codable, Equatable {
    var fontSize: Double = 20
    var lineHeight: Double = 1.8
    var maxWidth: Double = 760
    var theme: EPUBReadingTheme = .paper
    var fontFamily: String? = nil
}

/// Text anchors remain useful when a window or typography change moves a page.
/// Fractions provide a fallback when an individual anchor cannot be restored.
struct EPUBReadingLocation: Codable, Equatable {
    var chapterHref: String
    var elementID: String? = nil
    var textNodePath: [Int]? = nil
    var textOffset: Int? = nil
    var quote: String? = nil
    var prefix: String? = nil
    var suffix: String? = nil
    var fraction: Double = 0
    var progress: Double = 0
    /// Zero-based spine position, saved so the home page can show a chapter
    /// without reopening and parsing the book. Older records omit these keys.
    var chapterIndex: Int? = nil
    var chapterCount: Int? = nil
    var chapterTitle: String? = nil
}

struct EPUBReadingRecord: Codable, Equatable {
    var path: String
    var fingerprint: String
    var title: String
    var author: String
    var location: EPUBReadingLocation?
    var style: EPUBReadingStyle
    var lastOpenedAt: Date
    var updatedAt: Date
}

enum EPUBReadingStoreError: LocalizedError {
    case invalid(String)
    case tooManyRecords
    case tooLarge
    case missingRecord
    case staleBook
    case protectedStorage(String)

    var errorDescription: String? {
        switch self {
        case .invalid(let detail): return "EPUB 阅读记忆无效：\(detail)"
        case .tooManyRecords: return "EPUB 阅读记忆最多保存 \(EPUBReadingStore.maximumRecords) 本书。"
        case .tooLarge: return "EPUB 阅读记忆超过允许的文件大小。"
        case .missingRecord: return "请先打开这本 EPUB，再保存阅读记忆。"
        case .staleBook: return "EPUB 文件已改变，本次旧版本的阅读记忆没有保存。"
        case .protectedStorage(let detail): return "无法安全保存 EPUB 阅读记忆：\(detail)"
        }
    }
}

/// Synchronous persistence is intentional: window close / application termination
/// can flush a pending location without waiting for a background task.
/// Mutations only change memory. Call save() at a suitable debounce interval and
/// on close; a failed save keeps hasUnsavedChanges true and can be retried.
final class EPUBReadingStore {
    static let maximumRecords = 500
    static let maximumBytes = 4 * 1024 * 1024

    private struct Document: Codable {
        var version: Int
        var records: [EPUBReadingRecord]
    }

    private let supportDirectory: URL
    private var fileURL: URL { supportDirectory.appendingPathComponent("EpubReading.json") }
    private var pendingQuarantine = false
    /// An I/O failure says nothing about whether the saved bytes are valid.
    /// Keep the existing file in place and prevent this empty in-memory store
    /// from overwriting it during the remainder of the session.
    private var unreadableStorageReason: String?
    private var savedRecords: [EPUBReadingRecord] = []

    private(set) var records: [EPUBReadingRecord] = []
    private(set) var loadWarning: String?
    private(set) var lastSaveError: String?
    private(set) var hasUnsavedChanges = false
    private(set) var recoveryFileURL: URL?
    var isStorageProtected: Bool { unreadableStorageReason != nil }

    init(supportDirectory: URL) {
        self.supportDirectory = supportDirectory.standardizedFileURL
        load()
    }

    func record(for url: URL) -> EPUBReadingRecord? {
        guard let path = try? Self.canonicalPath(for: url) else { return nil }
        return records.first { $0.path == path }
    }

    /// A replacement at the same path starts at the beginning. Its typography
    /// preference remains useful, but its old DOM / text anchors do not.
    @discardableResult
    func open(url: URL, fingerprint: String, title: String, author: String = "", now: Date = Date()) throws -> EPUBReadingRecord {
        let path = try Self.canonicalPath(for: url)
        let index = records.firstIndex { $0.path == path }
        var value = index.map { records[$0] } ?? EPUBReadingRecord(
            path: path, fingerprint: fingerprint, title: title, author: author,
            location: nil, style: EPUBReadingStyle(), lastOpenedAt: now, updatedAt: now)
        if value.fingerprint != fingerprint { value.location = nil }
        value.fingerprint = fingerprint
        value.title = title
        value.author = author
        value.lastOpenedAt = now
        value.updatedAt = now
        try Self.validate(value)
        if let index = index {
            records[index] = value
        } else {
            // Records are ordered by lastOpenedAt, with a stable path tie-break.
            // Validate the incoming record before evicting any saved memory.
            if records.count == Self.maximumRecords { records.removeLast() }
            records.append(value)
        }
        didMutate()
        return value
    }

    /// The fingerprint also guards delayed web-view callbacks from an earlier
    /// edition opened at the same path.
    func updateLocation(_ location: EPUBReadingLocation, for url: URL, fingerprint: String, now: Date = Date()) throws {
        let index = try requiredIndex(for: url)
        guard records[index].fingerprint == fingerprint else { throw EPUBReadingStoreError.staleBook }
        var value = records[index]
        value.location = location
        value.updatedAt = now
        try Self.validate(value)
        guard value != records[index] else { return }
        records[index] = value
        didMutate()
    }

    /// Style changes can arrive after a window has been replaced at the same
    /// path.  Require the opened file's fingerprint just like location writes
    /// so a delayed callback cannot overwrite the new book's preferences.
    func updateStyle(_ style: EPUBReadingStyle, for url: URL, fingerprint: String, now: Date = Date()) throws {
        let index = try requiredIndex(for: url)
        guard records[index].fingerprint == fingerprint else { throw EPUBReadingStoreError.staleBook }
        var value = records[index]
        value.style = style
        value.updatedAt = now
        try Self.validate(value)
        guard value != records[index] else { return }
        records[index] = value
        didMutate()
    }

    func remove(_ url: URL) throws {
        let path = try Self.canonicalPath(for: url)
        guard let index = records.firstIndex(where: { $0.path == path }) else { return }
        records.remove(at: index)
        didMutate()
    }

    /// Called only for an explicit clear-history action. Like other mutations,
    /// this does not touch the book files and needs save() to reach disk.
    func removeAll() throws {
        guard !records.isEmpty else { return }
        records.removeAll()
        didMutate()
    }

    /// Discard a failed/pending save without allowing it to be written by a
    /// later book. The protection of unreadable original storage is retained.
    func discardUnsavedChanges() {
        records = savedRecords
        hasUnsavedChanges = false
        lastSaveError = nil
    }

    func save() throws {
        guard hasUnsavedChanges else { return }
        do {
            if let reason = unreadableStorageReason {
                throw EPUBReadingStoreError.protectedStorage("原阅读记忆未能读取，已保留且不会覆盖。恢复访问后请重新打开应用：\(reason)")
            }
            try Self.validate(records)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .millisecondsSince1970
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let data = try encoder.encode(Document(version: 1, records: records))
            guard data.count <= Self.maximumBytes else { throw EPUBReadingStoreError.tooLarge }
            try FileManager.default.createDirectory(at: supportDirectory, withIntermediateDirectories: true)
            if pendingQuarantine { try quarantineExistingFile() }
            if let attributes = try existingAttributes(), attributes[.type] as? FileAttributeType != .typeRegular {
                throw EPUBReadingStoreError.protectedStorage("EpubReading.json 不是普通文件。")
            }
            try data.write(to: fileURL, options: .atomic)
            savedRecords = records
            hasUnsavedChanges = false
            lastSaveError = nil
        } catch {
            lastSaveError = error.localizedDescription
            throw error
        }
    }

    private func didMutate() {
        records.sort {
            if $0.lastOpenedAt != $1.lastOpenedAt { return $0.lastOpenedAt > $1.lastOpenedAt }
            return $0.path < $1.path
        }
        hasUnsavedChanges = true
    }

    private func requiredIndex(for url: URL) throws -> Int {
        let path = try Self.canonicalPath(for: url)
        guard let index = records.firstIndex(where: { $0.path == path }) else { throw EPUBReadingStoreError.missingRecord }
        return index
    }

    private func load() {
        let data: Data
        do {
            guard let attributes = try existingAttributes() else { return }
            guard attributes[.type] as? FileAttributeType == .typeRegular else {
                throw EPUBReadingStoreError.protectedStorage("EpubReading.json 不是普通文件。")
            }
            guard let size = attributes[.size] as? NSNumber else {
                throw EPUBReadingStoreError.protectedStorage("无法确认 EpubReading.json 的文件大小。")
            }
            if size.int64Value > Int64(Self.maximumBytes) {
                quarantineCorruptStorage(after: EPUBReadingStoreError.tooLarge)
                return
            }
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }
            data = try handle.read(upToCount: Self.maximumBytes + 1) ?? Data()
        } catch {
            unreadableStorageReason = error.localizedDescription
            loadWarning = "EPUB 阅读记忆未能载入：\(error.localizedDescription) 原文件已保留，本次启动期间不会覆盖。恢复访问后请重新打开应用。"
            return
        }
        do {
            guard data.count <= Self.maximumBytes else { throw EPUBReadingStoreError.tooLarge }
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .millisecondsSince1970
            let document = try decoder.decode(Document.self, from: data)
            guard document.version == 1 else { throw EPUBReadingStoreError.invalid("不支持的存储版本。") }
            try Self.validate(document.records)
            records = document.records.sorted {
                if $0.lastOpenedAt != $1.lastOpenedAt { return $0.lastOpenedAt > $1.lastOpenedAt }
                return $0.path < $1.path
            }
            savedRecords = records
        } catch {
            quarantineCorruptStorage(after: error)
        }
    }

    /// Only parsing / schema failures reach this path.  Opening or reading an
    /// existing file must never be mistaken for evidence of corrupt content.
    private func quarantineCorruptStorage(after error: Error) {
        records = []
        pendingQuarantine = true
        let reason = error.localizedDescription
        do {
            try quarantineExistingFile()
            loadWarning = "EPUB 阅读记忆未能载入：\(reason) 原文件已保留至 \(recoveryFileURL?.lastPathComponent ?? "恢复文件")。"
        } catch {
            loadWarning = "EPUB 阅读记忆未能载入：\(reason) 原文件仍保留，保存前将重试隔离：\(error.localizedDescription)"
        }
    }

    private func existingAttributes() throws -> [FileAttributeKey: Any]? {
        do { return try FileManager.default.attributesOfItem(atPath: fileURL.path) }
        catch {
            let value = error as NSError
            if value.domain == NSCocoaErrorDomain,
               value.code == NSFileNoSuchFileError || value.code == NSFileReadNoSuchFileError { return nil }
            throw error
        }
    }

    private func quarantineExistingFile() throws {
        guard let attributes = try existingAttributes() else { pendingQuarantine = false; return }
        guard attributes[.type] as? FileAttributeType == .typeRegular else {
            throw EPUBReadingStoreError.protectedStorage("保留了不是普通文件的 EpubReading.json，请检查存储目录。")
        }
        let recovery = supportDirectory.appendingPathComponent("EpubReading-\(UUID().uuidString).corrupt.json")
        try FileManager.default.moveItem(at: fileURL, to: recovery)
        recoveryFileURL = recovery
        pendingQuarantine = false
    }

    private static func canonicalPath(for url: URL) throws -> String {
        guard url.isFileURL else { throw EPUBReadingStoreError.invalid("图书地址必须是本地文件。") }
        let path = url.standardizedFileURL.resolvingSymlinksInPath().path
        try validateText(path, name: "图书路径", maximum: 32_768, allowEmpty: false)
        guard path.hasPrefix("/") else { throw EPUBReadingStoreError.invalid("图书路径必须是绝对路径。") }
        return path
    }

    private static func validate(_ records: [EPUBReadingRecord]) throws {
        guard records.count <= maximumRecords else { throw EPUBReadingStoreError.tooManyRecords }
        var paths = Set<String>()
        for record in records {
            try validate(record)
            guard paths.insert(record.path).inserted else { throw EPUBReadingStoreError.invalid("出现重复图书路径。") }
        }
    }

    private static func validate(_ record: EPUBReadingRecord) throws {
        try validateText(record.path, name: "图书路径", maximum: 32_768, allowEmpty: false)
        guard record.path.hasPrefix("/"), URL(fileURLWithPath: record.path).standardizedFileURL.path == record.path else {
            throw EPUBReadingStoreError.invalid("图书路径未规范化。")
        }
        try validateText(record.fingerprint, name: "文件指纹", maximum: 1_024, allowEmpty: false)
        try validateText(record.title, name: "书名", maximum: 4_096)
        try validateText(record.author, name: "作者", maximum: 4_096)
        guard record.lastOpenedAt.timeIntervalSince1970.isFinite, record.updatedAt.timeIntervalSince1970.isFinite else {
            throw EPUBReadingStoreError.invalid("时间无效。")
        }
        try validate(record.style)
        if let location = record.location { try validate(location) }
    }

    private static func validate(_ style: EPUBReadingStyle) throws {
        guard style.fontSize.isFinite, (8...72).contains(style.fontSize),
              style.lineHeight.isFinite, (1...3).contains(style.lineHeight),
              style.maxWidth.isFinite, (320...1_600).contains(style.maxWidth) else {
            throw EPUBReadingStoreError.invalid("字号、行距或版心宽度超出范围。")
        }
        if let family = style.fontFamily { try validateText(family, name: "字体", maximum: 256, allowEmpty: false) }
    }

    private static func validate(_ location: EPUBReadingLocation) throws {
        try validateText(location.chapterHref, name: "章节路径", maximum: 4_096, allowEmpty: false)
        let components = location.chapterHref.components(separatedBy: "/")
        guard !location.chapterHref.hasPrefix("/"), !location.chapterHref.contains("\\"),
              !location.chapterHref.contains(":"), !location.chapterHref.contains("#"),
              !location.chapterHref.contains("?"), !components.contains(".."), !components.contains("."),
              !components.contains("") else { throw EPUBReadingStoreError.invalid("章节路径必须是包内相对路径。") }
        guard location.fraction.isFinite, (0...1).contains(location.fraction),
              location.progress.isFinite, (0...1).contains(location.progress) else {
            throw EPUBReadingStoreError.invalid("阅读进度必须位于 0 到 1 之间。")
        }
        if let id = location.elementID { try validateText(id, name: "段落标识", maximum: 1_024, allowEmpty: false) }
        if let path = location.textNodePath {
            guard !path.isEmpty, path.count <= 128, path.allSatisfy({ (0...1_000_000).contains($0) }) else {
                throw EPUBReadingStoreError.invalid("文本节点路径无效。")
            }
        }
        if let offset = location.textOffset, !(0...100_000_000).contains(offset) {
            throw EPUBReadingStoreError.invalid("文本偏移无效。")
        }
        if let quote = location.quote { try validateText(quote, name: "定位文本", maximum: 1_024) }
        if let prefix = location.prefix { try validateText(prefix, name: "定位前文", maximum: 512) }
        if let suffix = location.suffix { try validateText(suffix, name: "定位后文", maximum: 512) }
        if let index = location.chapterIndex, !(0..<1_000_000).contains(index) {
            throw EPUBReadingStoreError.invalid("章节序号无效。")
        }
        if let count = location.chapterCount, !(1...1_000_000).contains(count) {
            throw EPUBReadingStoreError.invalid("章节总数无效。")
        }
        if let index = location.chapterIndex, let count = location.chapterCount, index >= count {
            throw EPUBReadingStoreError.invalid("章节序号超出章节总数。")
        }
        if let title = location.chapterTitle { try validateText(title, name: "章节标题", maximum: 4_096) }
    }

    private static func validateText(_ value: String, name: String, maximum: Int, allowEmpty: Bool = true) throws {
        guard (allowEmpty || !value.isEmpty), value.utf8.count <= maximum, !value.contains("\0") else {
            throw EPUBReadingStoreError.invalid("\(name)为空、过长或含有无效字符。")
        }
    }
}
