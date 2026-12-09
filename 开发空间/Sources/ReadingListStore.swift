import Foundation
import Darwin

/// A persisted local identity must survive both app and system restarts.
/// NSURL's opaque resource/volume identifiers do not make that guarantee.
struct LocalFileIdentity: Codable, Equatable {
    let volumeUUID: String
    let fileNumber: UInt64
    var birthSeconds: Int64? = nil
    var birthNanoseconds: Int32? = nil

    func matches(_ other: LocalFileIdentity) -> Bool {
        guard volumeUUID == other.volumeUUID, fileNumber == other.fileNumber else { return false }
        if let seconds = birthSeconds, let otherSeconds = other.birthSeconds {
            guard seconds == otherSeconds else { return false }
            if let nanoseconds = birthNanoseconds, let otherNanoseconds = other.birthNanoseconds {
                return nanoseconds == otherNanoseconds
            }
        }
        return true
    }

    /// nil means this filesystem cannot supply a persistent identity. Actual
    /// access errors are thrown, so permission failures never look like deletion.
    static func read(path: String) throws -> LocalFileIdentity? {
        var info = stat()
        guard fstatat(AT_FDCWD, path, &info, 0) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno), userInfo: [NSFilePathErrorKey: path])
        }
        guard (info.st_mode & S_IFMT) == S_IFREG else { return nil }
        let values = try URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeUUIDStringKey])
        guard let uuid = values.volumeUUIDString, !uuid.isEmpty, info.st_ino != 0 else { return nil }
        let hasBirthTime = info.st_birthtimespec.tv_sec != 0 || info.st_birthtimespec.tv_nsec != 0
        return LocalFileIdentity(volumeUUID: uuid, fileNumber: UInt64(info.st_ino),
                                 birthSeconds: hasBirthTime ? Int64(info.st_birthtimespec.tv_sec) : nil,
                                 birthNanoseconds: hasBirthTime ? Int32(info.st_birthtimespec.tv_nsec) : nil)
    }

    static func isMissing(_ error: Error) -> Bool {
        let value = error as NSError
        if value.domain == NSPOSIXErrorDomain { return value.code == Int(ENOENT) || value.code == Int(ENOTDIR) }
        if value.domain == NSCocoaErrorDomain,
           value.code == NSFileNoSuchFileError || value.code == NSFileReadNoSuchFileError { return true }
        return (value.userInfo[NSUnderlyingErrorKey] as? Error).map(isMissing) ?? false
    }
}

struct ReadingListItem: Codable, Equatable {
    let id: UUID
    var path: String
    var pinned: Bool
    var completed: Bool
    var progress: Double
    var sourceAnchor: Int
    var updatedAt: Date
    var lastOpenedAt: Date? = nil
    var lastLine: Int? = nil
    var fileIdentity: LocalFileIdentity? = nil
}

extension ReadingListItem {
    private enum CodingKeys: String, CodingKey {
        case id, path, pinned, completed, progress, sourceAnchor, updatedAt, lastOpenedAt, lastLine, fileIdentity
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        path = try container.decode(String.self, forKey: .path)
        pinned = try container.decode(Bool.self, forKey: .pinned)
        completed = try container.decode(Bool.self, forKey: .completed)
        progress = try container.decode(Double.self, forKey: .progress)
        sourceAnchor = try container.decode(Int.self, forKey: .sourceAnchor)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        lastLine = try container.decodeIfPresent(Int.self, forKey: .lastLine)
        fileIdentity = try container.decodeIfPresent(LocalFileIdentity.self, forKey: .fileIdentity)
        if let seconds = try? container.decode(Double.self, forKey: .lastOpenedAt) {
            guard seconds.isFinite else {
                throw DecodingError.dataCorruptedError(forKey: .lastOpenedAt, in: container, debugDescription: "选择时间无效。")
            }
            lastOpenedAt = Date(timeIntervalSince1970: seconds)
        } else {
            lastOpenedAt = try container.decodeIfPresent(Date.self, forKey: .lastOpenedAt)
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(path, forKey: .path)
        try container.encode(pinned, forKey: .pinned)
        try container.encode(completed, forKey: .completed)
        try container.encode(progress, forKey: .progress)
        try container.encode(sourceAnchor, forKey: .sourceAnchor)
        // Keep the old field's date strategy for older application versions.
        try container.encode(updatedAt, forKey: .updatedAt)
        // JSONEncoder.iso8601 discards fractions. Keep the new field's precision
        // independently of the caller's date strategy, including direct decoding.
        try container.encodeIfPresent(lastOpenedAt?.timeIntervalSince1970, forKey: .lastOpenedAt)
        try container.encodeIfPresent(lastLine, forKey: .lastLine)
        try container.encodeIfPresent(fileIdentity, forKey: .fileIdentity)
    }
}

enum ReadingListStoreError: LocalizedError {
    case invalid(String), tooMany, tooLarge
    var errorDescription: String? {
        switch self {
        case .invalid(let message): return message
        case .tooMany: return "阅读清单超过 500 条上限。"
        case .tooLarge: return "阅读清单文件超过容量上限。"
        }
    }
}

final class ReadingListStore {
    static let maximumItems = 500
    private static let maximumBytes = 2 * 1024 * 1024
    private let root: URL
    private var fileURL: URL { root.appendingPathComponent("ReadingList.json") }
    private(set) var items: [ReadingListItem] = []
    private(set) var lastWarning: String?
    private(set) var hasUnsavedChanges = false
    /// Retained even after updating the identity baseline or saving the list,
    /// until callers have finished rejecting every old session/home anchor.
    private(set) var invalidatedPaths = Set<String>()

    init(root: URL) { self.root = root.standardizedFileURL }
    func item(for path: String) -> ReadingListItem? {
        guard let canonical = try? Self.canonicalPath(path) else { return nil }
        return items.first { $0.path == canonical }
    }
    @discardableResult func load() -> [String] {
        hasUnsavedChanges = false
        lastWarning = nil
        invalidatedPaths.removeAll()
        guard FileManager.default.fileExists(atPath: fileURL.path) else { items = []; return [] }
        do {
            let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw ReadingListStoreError.invalid("阅读清单不是普通文件。") }
            guard (attributes[.size] as? NSNumber)?.intValue ?? Int.max <= Self.maximumBytes else { throw ReadingListStoreError.tooLarge }
            let handle = try FileHandle(forReadingFrom: fileURL); defer { try? handle.close() }
            let data = try handle.read(upToCount: Self.maximumBytes + 1) ?? Data()
            guard data.count <= Self.maximumBytes else { throw ReadingListStoreError.tooLarge }
            let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([ReadingListItem].self, from: data)
            guard decoded.count <= Self.maximumItems else { throw ReadingListStoreError.tooMany }
            let validated = try decoded.map { value -> ReadingListItem in
                var migrated = try Self.validate(value)
                if migrated.lastOpenedAt == nil { migrated.lastOpenedAt = value.updatedAt }
                return migrated
            }
            guard Set(validated.map(\.id)).count == validated.count, Set(validated.map(\.path)).count == validated.count else { throw ReadingListStoreError.invalid("阅读清单含有重复条目。") }
            items = validated
            hasUnsavedChanges = validated != decoded
            var warnings: [String] = []
            for path in items.map(\.path) {
                do { try reconcileIdentity(path: path) }
                catch { warnings.append("未能检查阅读记录 \(URL(fileURLWithPath: path).lastPathComponent)：\(error.localizedDescription)") }
            }
            lastWarning = warnings.isEmpty ? nil : warnings.joined(separator: "\n")
            return warnings
        } catch {
            var warning = "阅读清单无法读取：\(error.localizedDescription)"
            let target = root.appendingPathComponent("ReadingList-\(UUID().uuidString).corrupt.json")
            do { try FileManager.default.moveItem(at: fileURL, to: target); warning += "（已隔离）" }
            catch { warning += "（原文件保留：\(error.localizedDescription)）" }
            lastWarning = warning; items = []
            return [warning]
        }
    }
    @discardableResult
    func upsert(path: String, pinned: Bool? = nil, completed: Bool? = nil, progress: Double? = nil, sourceAnchor: Int? = nil,
                now: Date = Date(), lastLine: Int? = nil, lastOpenedAt: Date? = nil) throws -> ReadingListItem {
        let canonical = try Self.canonicalPath(path)
        if let progress, !progress.isFinite { throw ReadingListStoreError.invalid("阅读进度必须是有限数值。") }
        guard sourceAnchor == nil || sourceAnchor! >= 0 else { throw ReadingListStoreError.invalid("阅读位置无效。") }
        guard lastLine == nil || lastLine! >= 1 else { throw ReadingListStoreError.invalid("阅读行号无效。") }
        if let index = items.firstIndex(where: { $0.path == canonical }) {
            hasUnsavedChanges = true
            if let pinned { items[index].pinned = pinned }
            if let completed { items[index].completed = completed }
            if let progress { items[index].progress = min(1, max(0, progress)) }
            if let sourceAnchor { items[index].sourceAnchor = sourceAnchor }
            if let lastLine { items[index].lastLine = lastLine }
            // Freeze an old in-memory record's historical ordering before any
            // position, pin or completion operation changes updatedAt.
            if items[index].lastOpenedAt == nil { items[index].lastOpenedAt = items[index].updatedAt }
            if let lastOpenedAt { items[index].lastOpenedAt = lastOpenedAt }
            // Whole-document completion is independent of the last source
            // position. Automatic position updates must not undo completion.
            if items[index].completed { items[index].progress = 1 }
            items[index].updatedAt = now
            return items[index]
        }
        guard items.count < Self.maximumItems else { throw ReadingListStoreError.tooMany }
        let item = ReadingListItem(id: UUID(), path: canonical, pinned: pinned ?? false, completed: completed ?? false,
                                  progress: completed == true ? 1 : min(1, max(0, progress ?? 0)), sourceAnchor: sourceAnchor ?? 0,
                                  updatedAt: now, lastOpenedAt: lastOpenedAt ?? now, lastLine: lastLine,
                                  fileIdentity: try? LocalFileIdentity.read(path: canonical))
        items.append(item)
        hasUnsavedChanges = true
        return item
    }
    @discardableResult func remove(path: String) -> Bool {
        guard let canonical = try? Self.canonicalPath(path), let index = items.firstIndex(where: { $0.path == canonical }) else { return false }
        items.remove(at: index); invalidatedPaths.remove(canonical); hasUnsavedChanges = true; return true
    }
    func relocate(path: String, to newPath: String, now: Date = Date()) throws {
        let old = try Self.canonicalPath(path), destination = try Self.canonicalPath(newPath)
        guard let index = items.firstIndex(where: { $0.path == old }) else {
            throw ReadingListStoreError.invalid("这条阅读记录已变化，请刷新后重试。")
        }
        guard !items.enumerated().contains(where: { $0.offset != index && $0.element.path == destination }) else {
            throw ReadingListStoreError.invalid("目标文件已有阅读记录，请选择原文件，避免覆盖其他阅读进度。")
        }
        items[index].path = destination
        items[index].sourceAnchor = 0
        items[index].lastLine = 1
        items[index].fileIdentity = try? LocalFileIdentity.read(path: destination)
        if items[index].lastOpenedAt == nil { items[index].lastOpenedAt = items[index].updatedAt }
        items[index].updatedAt = now
        invalidatedPaths.insert(old)
        invalidatedPaths.insert(destination)
        hasUnsavedChanges = true
    }

    /// Returns true whenever this path's pre-reconciliation position must not
    /// be applied, including repeated calls during the same startup recovery.
    @discardableResult func reconcileIdentity(path: String) throws -> Bool {
        let canonical = try Self.canonicalPath(path)
        guard let index = items.firstIndex(where: { $0.path == canonical }) else { return invalidatedPaths.contains(canonical) }
        do {
            if let current = try LocalFileIdentity.read(path: canonical) {
                if let previous = items[index].fileIdentity, !previous.matches(current) { invalidatePosition(at: index) }
                if items[index].fileIdentity != current {
                    items[index].fileIdentity = current
                    hasUnsavedChanges = true
                }
            }
        } catch {
            guard LocalFileIdentity.isMissing(error) else { throw error }
            invalidatePosition(at: index)
        }
        return invalidatedPaths.contains(canonical)
    }

    /// A successful save may atomically replace the file. Adopt that identity
    /// without classifying our own replacement as an external file change.
    func refreshIdentityAfterSave(path: String) throws {
        let canonical = try Self.canonicalPath(path)
        guard let index = items.firstIndex(where: { $0.path == canonical }) else { return }
        let identity = try LocalFileIdentity.read(path: canonical)
        if let identity, items[index].fileIdentity != identity {
            items[index].fileIdentity = identity
            hasUnsavedChanges = true
        }
    }

    func clearInvalidatedPaths() { invalidatedPaths.removeAll() }

    /// After explicitly opening this document and consuming its stale pending
    /// anchors, future user visits may use positions recorded in this process.
    func acknowledgeInvalidation(path: String) {
        guard let canonical = try? Self.canonicalPath(path) else { return }
        invalidatedPaths.remove(canonical)
    }

    private func invalidatePosition(at index: Int) {
        invalidatedPaths.insert(items[index].path)
        if items[index].sourceAnchor != 0 || items[index].lastLine != 1 {
            items[index].sourceAnchor = 0
            items[index].lastLine = 1
            hasUnsavedChanges = true
        }
    }
    func save() throws {
        _ = try items.map(Self.validate)
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(items)
        guard data.count <= Self.maximumBytes else { throw ReadingListStoreError.tooLarge }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let temp = root.appendingPathComponent(".ReadingList.\(UUID().uuidString).tmp")
        defer { try? FileManager.default.removeItem(at: temp) }
        try data.write(to: temp, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temp.path)
        if FileManager.default.fileExists(atPath: fileURL.path) {
            let attributes = try FileManager.default.attributesOfItem(atPath: fileURL.path)
            guard attributes[.type] as? FileAttributeType == .typeRegular else { throw ReadingListStoreError.invalid("阅读清单不是普通文件。") }
            _ = try FileManager.default.replaceItemAt(fileURL, withItemAt: temp, backupItemName: nil, options: .usingNewMetadataOnly)
        } else { try FileManager.default.moveItem(at: temp, to: fileURL) }
        hasUnsavedChanges = false
    }
    private static func validate(_ value: ReadingListItem) throws -> ReadingListItem {
        guard value.progress.isFinite, value.progress >= 0, value.progress <= 1, value.sourceAnchor >= 0,
              value.lastLine == nil || value.lastLine! >= 1 else { throw ReadingListStoreError.invalid("阅读清单条目无效。") }
        if let identity = value.fileIdentity {
            guard !identity.volumeUUID.isEmpty, identity.volumeUUID.utf8.count <= 128, identity.fileNumber > 0,
                  identity.birthNanoseconds == nil || (0..<1_000_000_000).contains(identity.birthNanoseconds!) else {
                throw ReadingListStoreError.invalid("阅读清单文件身份无效。")
            }
        }
        var result = value
        result.path = try canonicalPath(value.path)
        if result.completed { result.progress = 1 }
        return result
    }
    private static func canonicalPath(_ value: String) throws -> String {
        guard value.hasPrefix("/"), !value.contains("\0"), value.utf8.count <= 4096 else { throw ReadingListStoreError.invalid("阅读清单需要有效的本机绝对路径。") }
        return URL(fileURLWithPath: value).standardizedFileURL.path
    }
}
