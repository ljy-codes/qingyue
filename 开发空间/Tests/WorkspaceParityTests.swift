import Foundation

@main
struct WorkspaceParityTests {
    private static var checks = 0
    static func main() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-workspace-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root.appendingPathComponent("src"), withIntermediateDirectories: true)
        try Data("needle one\n".utf8).write(to: root.appendingPathComponent("src/a.md"))
        try Data("other needle\n".utf8).write(to: root.appendingPathComponent("src/b.txt"))
        try Data("ignored needle\n".utf8).write(to: root.appendingPathComponent("src/c.swift"))
        let files = try WorkspaceScanner.scan(root: root)
        expect(files.count == 2, "工作区扫描默认只收录文本扩展名")
        let epubURL = root.appendingPathComponent("src/searchable-looking.EPUB")
        let epubBytes = Data("needle must never be decoded or replaced as text".utf8)
        try epubBytes.write(to: epubURL)
        let withEPUB = try WorkspaceScanner.scan(root: root)
        expect(withEPUB.contains { $0.path == epubURL.path }, "工作区收录 EPUB 供书库浏览")
        try expect(try GlobalSearchEngine.search(files: withEPUB, query: "needle").count == 2, "全局文本查找主动跳过 EPUB")
        let epubReplacement = try GlobalSearchEngine.previewReplacements(files: withEPUB.filter { $0.path == epubURL.path }, query: "needle", replacement: "modified")
        try expect(epubReplacement.isEmpty && (try Data(contentsOf: epubURL)) == epubBytes, "批量替换排除 EPUB 并保留原字节")
        let matches = try GlobalSearchEngine.search(files: files, query: "needle")
        expect(matches.count == 2 && matches.allSatisfy { $0.line == 1 && $0.column > 0 }, "全局搜索返回文件、行列和预览")
        let filtered = try GlobalSearchEngine.search(files: files, query: "needle", options: WorkspaceSearchOptions(fileNameContains: "a.md"))
        expect(filtered.count == 1 && filtered[0].file.relativePath.hasSuffix("a.md"), "全局搜索支持文件名过滤")
        let store = ReadingListStore(root: root.appendingPathComponent("Support"))
        let item = try store.upsert(path: root.appendingPathComponent("src/a.md").path, pinned: true, progress: 0.42, sourceAnchor: 7)
        try store.save()
        let reloaded = ReadingListStore(root: root.appendingPathComponent("Support")); _ = reloaded.load()
        expect(reloaded.items.first?.id == item.id && reloaded.items.first?.pinned == true && reloaded.items.first?.progress == 0.42, "阅读清单重启后保留固定和进度")
        _ = reloaded.remove(path: item.path); expect(reloaded.items.isEmpty, "阅读清单可以移除路径")
        try extendedChecks(root: root)
        try? FileManager.default.removeItem(at: root)
        print("WorkspaceParityTests: \(checks) checks passed")
    }
    private static func extendedChecks(root: URL) throws {
        let fixtures = root.appendingPathComponent("fixtures")
        try FileManager.default.createDirectory(at: fixtures.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try Data("needle ignored".utf8).write(to: fixtures.appendingPathComponent(".git/secret.md"))
        let unicode = "首行\r\n😀 needle\r\n末行"
        try TextCodec.utf16LE.encode(unicode).write(to: fixtures.appendingPathComponent("utf16.md"))
        try TextCodec.gb18030.encode("中文 needle\n").write(to: fixtures.appendingPathComponent("gb.txt"))
        try Data([0, 0, 1, 2]).write(to: fixtures.appendingPathComponent("binary.txt"))
        try FileManager.default.createSymbolicLink(at: fixtures.appendingPathComponent("linked.md"), withDestinationURL: fixtures.appendingPathComponent("utf16.md"))
        try FileManager.default.createSymbolicLink(at: fixtures.appendingPathComponent("linked-folder"), withDestinationURL: root.appendingPathComponent("src"))
        let files = try WorkspaceScanner.scan(root: fixtures)
        expect(files.count == 3 && !files.contains { $0.relativePath.contains("linked") || $0.relativePath.contains(".git") }, "扫描排除链接与版本控制目录")
        let results = try GlobalSearchEngine.search(files: files, query: "needle")
        expect(results.count == 2, "搜索支持 UTF-16/BOM 与 GB18030，跳过二进制")
        let utf16 = results.first { $0.file.relativePath == "utf16.md" }!
        expect(utf16.line == 2 && utf16.column == 4 && utf16.range.location == 6, "UTF-16 位置与编辑器规范化 LF/emoji 坐标一致")
        var context = WorkspaceSearchOptions(); context.contextLines = 1
        let around = try GlobalSearchEngine.search(files: files, query: "needle", options: context)
        expect(around.first { $0.file.relativePath == "utf16.md" }!.preview.contains("首行\n😀 needle\n末行"), "搜索上下文包含相邻行")
        var bytes = WorkspaceSearchOptions(); bytes.maximumFileBytes = 1
        try expect(try GlobalSearchEngine.search(files: files, query: "needle", options: bytes).isEmpty, "读取前执行单文件字节预算")
        do { var regex = WorkspaceSearchOptions(); regex.search.regularExpression = true; _ = try GlobalSearchEngine.search(files: [], query: "[", options: regex); fatalError("应拒绝无效正则") }
        catch { checks += 1 }
        let many = fixtures.appendingPathComponent("many.txt")
        try Data(String(repeating: "needle\n", count: 5_000).utf8).write(to: many)
        let manyFiles = try WorkspaceScanner.scan(root: fixtures)
        var bounded = WorkspaceSearchOptions(); bounded.fileNameContains = "many"; bounded.maximumResults = 100
        let boundedMatches = try GlobalSearchEngine.search(files: manyFiles, query: "needle", options: bounded)
        expect(boundedMatches.count == 100 && boundedMatches.last?.line == 100, "大量匹配使用线性索引并受结果预算限制")
        let store = ReadingListStore(root: root.appendingPathComponent("FreshSupport"))
        let path = root.appendingPathComponent("src/a.md").path
        _ = try store.upsert(path: path, progress: 0.5)
        try store.save()
        _ = try store.upsert(path: path, completed: true, progress: 1)
        try store.save()
        let reload = ReadingListStore(root: root.appendingPathComponent("FreshSupport")); _ = reload.load()
        expect(reload.item(for: path)?.completed == true && reload.item(for: path)?.progress == 1, "首次和覆盖保存均可重新读取")
        do { _ = try reload.upsert(path: ""); fatalError("空路径应被拒绝") } catch { checks += 1 }
        do { _ = try reload.upsert(path: "relative.md"); fatalError("相对路径应被拒绝") } catch { checks += 1 }
        let previous = reload.items
        do { _ = try reload.upsert(path: path, progress: .nan); fatalError("NaN 进度应被拒绝") } catch { checks += 1 }
        expect(reload.items == previous, "无效更新不会部分修改清单")
        try completionProgressChecks(root: root)
        let replaceURL = fixtures.appendingPathComponent("replace.txt")
        try TextCodec.utf16LE.encode("needle\r\nkeep\r\n").write(to: replaceURL)
        let replacementFiles = try WorkspaceScanner.scan(root: fixtures)
        var replaceOptions = WorkspaceSearchOptions(); replaceOptions.fileNameContains = "replace.txt"
        let plan = try GlobalSearchEngine.previewReplacements(files: replacementFiles, query: "needle", replacement: "changed", options: replaceOptions)
        expect(plan.count == 1 && plan[0].matchCount == 1, "替换预览生成不可变文件基线")
        let beforePreview = try TextFile.open(replaceURL)
        expect(beforePreview.text.hasPrefix("needle"), "替换预览不改磁盘文件")
        try GlobalSearchEngine.apply(plan[0])
        let afterReplacement = try TextFile.open(replaceURL)
        expect(afterReplacement.text == "changed\nkeep\n" && afterReplacement.codec == .utf16LE && afterReplacement.lineEnding == .crlf, "应用替换保留 UTF-16 编码 BOM 和 CRLF")
        do { try GlobalSearchEngine.apply(plan[0]); fatalError("同一预览不能重复应用") } catch { checks += 1 }
        let conflictPlan = try GlobalSearchEngine.previewReplacements(files: replacementFiles, query: "changed", replacement: "replaced", options: replaceOptions)
        try TextCodec.utf16LE.encode("external\r\n").write(to: replaceURL)
        do { try GlobalSearchEngine.apply(conflictPlan[0]); fatalError("应拒绝外部变更") } catch { checks += 1 }
        let untouched = try TextFile.open(replaceURL)
        expect(untouched.text == "external\n", "磁盘冲突后保留外部文本")
        let target = root.appendingPathComponent("outside.json")
        try Data("keep".utf8).write(to: target)
        let unsafeRoot = root.appendingPathComponent("UnsafeSupport")
        try FileManager.default.createDirectory(at: unsafeRoot, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: unsafeRoot.appendingPathComponent("ReadingList.json"), withDestinationURL: target)
        let unsafe = ReadingListStore(root: unsafeRoot)
        try expect(!unsafe.load().isEmpty && (try Data(contentsOf: target)) == Data("keep".utf8), "清单链接隔离不读取或改写链接目标")
    }
    private static func completionProgressChecks(root: URL) throws {
        let support = root.appendingPathComponent("CompletionSupport")
        let path = root.appendingPathComponent("src/a.md").path
        let store = ReadingListStore(root: support)
        let original = try store.upsert(path: path, pinned: true, progress: 0.42, sourceAnchor: 7)
        // Product rule: completed means 100% of the whole document; the source
        // anchor remains a separate position for reopening or marking unread.
        let marked = try store.upsert(path: path, completed: true)
        expect(marked.progress == 1 && marked.sourceAnchor == 7 && marked.id == original.id && marked.pinned,
               "标已读统一为整本100%，保留独立锚点与记录身份")
        let automatic = try store.upsert(path: path, progress: 0.2, sourceAnchor: 9)
        expect(automatic.completed && automatic.progress == 1 && automatic.sourceAnchor == 9,
               "自动阅读位置更新不能降低已读整本进度，仍更新锚点")
        let previous = store.items
        do { _ = try store.upsert(path: path, progress: .nan); fatalError("已读条目也应拒绝NaN进度") } catch { checks += 1 }
        expect(store.items == previous, "无效已读更新不改变任何元数据")
        try store.save()
        let reload = ReadingListStore(root: support)
        expect(reload.load().isEmpty && reload.item(for: path)?.progress == 1 && reload.item(for: path)?.sourceAnchor == 9,
               "已读100%与独立锚点重启后同时保留")
        let unread = try reload.upsert(path: path, completed: false, progress: 0.3)
        expect(!unread.completed && unread.progress == 0.3 && unread.sourceAnchor == 9,
               "标未读允许恢复位置比例并保留锚点")
        let later = try reload.upsert(path: path, progress: 0.6, sourceAnchor: 10)
        expect(!later.completed && later.progress == 0.6 && later.sourceAnchor == 10,
               "未读条目继续正常更新进度与锚点")
        let anotherPath = root.appendingPathComponent("src/b.txt").path
        let created = try reload.upsert(path: anotherPath, completed: true, progress: 0.1, sourceAnchor: 5)
        expect(created.completed && created.progress == 1 && created.sourceAnchor == 5,
               "直接创建已读条目也遵循整本100%规则")

        let legacySupport = root.appendingPathComponent("LegacyCompletionSupport")
        try FileManager.default.createDirectory(at: legacySupport, withIntermediateDirectories: true)
        var legacy = original; legacy.completed = true; legacy.progress = 0.35
        let pendingUnread = ReadingListItem(id: UUID(), path: anotherPath, pinned: false, completed: false,
                                           progress: 0.22, sourceAnchor: 3, updatedAt: Date(timeIntervalSince1970: 20))
        let encoder = JSONEncoder(); encoder.dateEncodingStrategy = .iso8601
        let legacyURL = legacySupport.appendingPathComponent("ReadingList.json")
        try encoder.encode([legacy, pendingUnread]).write(to: legacyURL)
        let migrated = ReadingListStore(root: legacySupport)
        expect(migrated.load().isEmpty && migrated.hasUnsavedChanges, "旧已读进度可无损读取并排队持久化规范值")
        let corrected = migrated.item(for: path)!
        expect(corrected.completed && corrected.progress == 1 && corrected.id == legacy.id && corrected.sourceAnchor == legacy.sourceAnchor && corrected.pinned,
               "旧已读条目恢复100%，不改变身份、固定与源文锚点")
        var migratedUnread = pendingUnread
        migratedUnread.lastOpenedAt = pendingUnread.updatedAt
        migratedUnread.fileIdentity = try LocalFileIdentity.read(path: anotherPath)
        expect(migrated.item(for: anotherPath) == migratedUnread, "旧未读条目仅补历史选择时间与文件身份，不改变阅读状态")
        try migrated.save()
        let persisted = ReadingListStore(root: legacySupport)
        expect(persisted.load().isEmpty && !persisted.hasUnsavedChanges && persisted.item(for: path)?.progress == 1,
               "旧记录规范化实际写盘，后续加载不反复产生待保存状态")
    }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) rethrows { guard try value() else { fatalError(message) }; checks += 1 }
}
