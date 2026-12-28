import CryptoKit
import Foundation

struct LocalHistorySnapshotMeta: Codable, Equatable {
    let id: UUID
    let createdAt: Date
    let trigger: String // "manual" or "auto"
    let wordCount: Int
    let byteCount: Int
    let deltaLines: Int
    let sha256: String

    var triggerLabel: String { trigger == "manual" ? "手动保存" : "自动快照" }
}

enum HistoryDiffKind: Equatable {
    case equal, added, removed
}

struct HistoryDiffLine: Equatable {
    let kind: HistoryDiffKind
    let text: String
}

/// Persists bounded local history snapshots for saved documents under
/// `<supportRoot>/History/<sha256(path)>/`. Never modifies user source files.
final class LocalHistoryStore {
    static let maxSnapshotsPerFile = 50
    private let rootURL: URL
    private let fileManager = FileManager.default
    private let queue = DispatchQueue(label: "qingyue.local-history", qos: .utility)

    init(supportDirectory: URL) {
        self.rootURL = supportDirectory.appendingPathComponent("History", isDirectory: true)
    }

    private func directory(forPath path: String) -> URL {
        let normalized = URL(fileURLWithPath: path).standardizedFileURL.path
        let hash = SHA256.hash(data: Data(normalized.utf8)).map { String(format: "%02x", $0) }.joined()
        return rootURL.appendingPathComponent(hash, isDirectory: true)
    }

    private func indexURL(in dir: URL) -> URL { dir.appendingPathComponent("index.json") }
    private func contentURL(in dir: URL, id: UUID) -> URL { dir.appendingPathComponent("\(id.uuidString).txt") }

    private func loadIndexSync(in dir: URL) -> [LocalHistorySnapshotMeta] {
        let url = indexURL(in: dir)
        guard let data = try? Data(contentsOf: url) else { return [] }
        let decoder = JSONDecoder(); decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([LocalHistorySnapshotMeta].self, from: data)) ?? []
    }

    private func saveIndexSync(_ items: [LocalHistorySnapshotMeta], in dir: URL) throws {
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601; encoder.outputFormatting = [.prettyPrinted]
        let data = try encoder.encode(items)
        try data.write(to: indexURL(in: dir), options: .atomic)
    }

    @discardableResult
    func recordSnapshot(forPath path: String, text: String, trigger: String, now: Date = Date()) -> LocalHistorySnapshotMeta? {
        queue.sync {
            let dir = directory(forPath: path)
            let data = Data(text.utf8)
            // Keep snapshots bounded to 16 MiB per snapshot to stay lightweight.
            guard data.count <= 16 * 1024 * 1024 else { return nil }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            var items = loadIndexSync(in: dir)
            if let latest = items.first, latest.sha256 == digest {
                return nil
            }
            let currentLines = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
            let prevLines: Int
            if let latest = items.first,
               let prevData = try? Data(contentsOf: contentURL(in: dir, id: latest.id)),
               let prevText = String(data: prevData, encoding: .utf8) {
                prevLines = prevText.isEmpty ? 0 : prevText.components(separatedBy: "\n").count
            } else {
                prevLines = 0
            }
            let meta = LocalHistorySnapshotMeta(
                id: UUID(),
                createdAt: now,
                trigger: trigger,
                wordCount: WritingStatsCalculator.wordCount(of: text),
                byteCount: data.count,
                deltaLines: items.isEmpty ? currentLines : (currentLines - prevLines),
                sha256: digest
            )
            do {
                try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
                try data.write(to: contentURL(in: dir, id: meta.id), options: .atomic)
                items.insert(meta, at: 0)
                if items.count > Self.maxSnapshotsPerFile {
                    let evicted = items.dropFirst(Self.maxSnapshotsPerFile)
                    for old in evicted { try? fileManager.removeItem(at: contentURL(in: dir, id: old.id)) }
                    items = Array(items.prefix(Self.maxSnapshotsPerFile))
                }
                try saveIndexSync(items, in: dir)
                return meta
            } catch {
                return nil
            }
        }
    }

    func recordSnapshotAsync(forPath path: String, text: String, trigger: String, completion: ((LocalHistorySnapshotMeta?) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self else { return }
            let dir = self.directory(forPath: path)
            let data = Data(text.utf8)
            guard data.count <= 16 * 1024 * 1024 else {
                DispatchQueue.main.async { completion?(nil) }; return
            }
            let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            var items = self.loadIndexSync(in: dir)
            if let latest = items.first, latest.sha256 == digest {
                DispatchQueue.main.async { completion?(nil) }; return
            }
            let currentLines = text.isEmpty ? 0 : text.components(separatedBy: "\n").count
            let prevLines: Int
            if let latest = items.first,
               let prevData = try? Data(contentsOf: self.contentURL(in: dir, id: latest.id)),
               let prevText = String(data: prevData, encoding: .utf8) {
                prevLines = prevText.isEmpty ? 0 : prevText.components(separatedBy: "\n").count
            } else {
                prevLines = 0
            }
            let meta = LocalHistorySnapshotMeta(
                id: UUID(),
                createdAt: Date(),
                trigger: trigger,
                wordCount: WritingStatsCalculator.wordCount(of: text),
                byteCount: data.count,
                deltaLines: items.isEmpty ? currentLines : (currentLines - prevLines),
                sha256: digest
            )
            var saved: LocalHistorySnapshotMeta?
            do {
                try self.fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
                try data.write(to: self.contentURL(in: dir, id: meta.id), options: .atomic)
                items.insert(meta, at: 0)
                if items.count > Self.maxSnapshotsPerFile {
                    let evicted = items.dropFirst(Self.maxSnapshotsPerFile)
                    for old in evicted { try? self.fileManager.removeItem(at: self.contentURL(in: dir, id: old.id)) }
                    items = Array(items.prefix(Self.maxSnapshotsPerFile))
                }
                try self.saveIndexSync(items, in: dir)
                saved = meta
            } catch { saved = nil }
            DispatchQueue.main.async { completion?(saved) }
        }
    }

    func listSnapshots(forPath path: String) -> [LocalHistorySnapshotMeta] {
        queue.sync {
            loadIndexSync(in: directory(forPath: path))
        }
    }

    func loadSnapshotText(forPath path: String, id: UUID) -> String? {
        queue.sync {
            let url = contentURL(in: directory(forPath: path), id: id)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return String(data: data, encoding: .utf8)
        }
    }

    func deleteSnapshot(forPath path: String, id: UUID) {
        queue.sync {
            let dir = directory(forPath: path)
            var items = loadIndexSync(in: dir)
            items.removeAll { $0.id == id }
            try? fileManager.removeItem(at: contentURL(in: dir, id: id))
            try? saveIndexSync(items, in: dir)
        }
    }

    /// Computes a readable line-by-line diff from `old` (snapshot) to `new` (current).
    static func lineDiff(old: String, new: String) -> [HistoryDiffLine] {
        let a = old.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let b = new.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        // Trim common prefix and suffix first for speed.
        var prefix = 0
        let minLen = min(a.count, b.count)
        while prefix < minLen && a[prefix] == b[prefix] { prefix += 1 }
        var suffix = 0
        while suffix < (minLen - prefix) && a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }

        var result: [HistoryDiffLine] = []
        result.reserveCapacity(max(a.count, b.count))
        for i in 0..<prefix { result.append(HistoryDiffLine(kind: .equal, text: a[i])) }

        let midA = Array(a[prefix..<(a.count - suffix)])
        let midB = Array(b[prefix..<(b.count - suffix)])

        if midA.count * midB.count <= 250_000 {
            let m = midA.count, n = midB.count
            var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
            for i in stride(from: m - 1, through: 0, by: -1) {
                for j in stride(from: n - 1, through: 0, by: -1) {
                    if midA[i] == midB[j] { dp[i][j] = dp[i + 1][j + 1] + 1 }
                    else { dp[i][j] = max(dp[i + 1][j], dp[i][j + 1]) }
                }
            }
            var i = 0, j = 0
            while i < m && j < n {
                if midA[i] == midB[j] {
                    result.append(HistoryDiffLine(kind: .equal, text: midA[i])); i += 1; j += 1
                } else if dp[i + 1][j] >= dp[i][j + 1] {
                    result.append(HistoryDiffLine(kind: .removed, text: midA[i])); i += 1
                } else {
                    result.append(HistoryDiffLine(kind: .added, text: midB[j])); j += 1
                }
            }
            while i < m { result.append(HistoryDiffLine(kind: .removed, text: midA[i])); i += 1 }
            while j < n { result.append(HistoryDiffLine(kind: .added, text: midB[j])); j += 1 }
        } else {
            // Bounded fallback for very large edits.
            for line in midA { result.append(HistoryDiffLine(kind: .removed, text: line)) }
            for line in midB { result.append(HistoryDiffLine(kind: .added, text: line)) }
        }

        for i in (a.count - suffix)..<a.count { result.append(HistoryDiffLine(kind: .equal, text: a[i])) }
        return result
    }
}
