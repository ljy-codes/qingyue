import AppKit

@main struct BoundaryRepro {
    static func wait(_ name: String, _ predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 15)
        while !predicate() {
            if Date() > deadline { throw NSError(domain: name, code: 1) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-boundary-" + UUID().uuidString)
        let support = base.appendingPathComponent("Support")
        let suite = "qingyue-boundary-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: base)
        }
        let oldURL = base.appendingPathComponent("BeforeMove.md")
        let newURL = base.appendingPathComponent("AfterMove.md")
        let content = (0..<60).map { "## Section \($0)\n\nSome body text.\n\n" }.joined()
        try content.write(to: oldURL, atomically: true, encoding: .utf8)
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("initial restore") { !coordinator.reader.isRestoringForTests }
        coordinator.openLocation(path: oldURL.path, sourceAnchor: 100)
        try wait("document open") { coordinator.reader.documentCountForTests == 1 }
        coordinator.showHome()
        let oldItem = coordinator.reader.homeReadings.first { $0.path == oldURL.path }!
        try FileManager.default.moveItem(at: oldURL, to: newURL)
        coordinator.relocate(oldItem, to: newURL)
        print("RELOCATION immediately after move: records=" + coordinator.reader.homeReadings.map { URL(fileURLWithPath: $0.path).lastPathComponent }.joined(separator: ","))
        print("RELOCATION reader representedURL=" + (coordinator.reader.window?.representedURL?.lastPathComponent ?? "nil"))
        coordinator.showHome()
        print("RELOCATION after returning home again: records=" + coordinator.reader.homeReadings.map { URL(fileURLWithPath: $0.path).lastPathComponent }.joined(separator: ","))
        let records = ReadingListStore(root: support); _ = records.load()
        print("RELOCATION persisted records=" + records.items.map { URL(fileURLWithPath: $0.path).lastPathComponent }.joined(separator: ","))
        coordinator.openLocation(path: newURL.path, sourceAnchor: oldItem.sourceAnchor)
        try wait("relocated document open") { coordinator.reader.window?.representedURL?.path == newURL.path }
        print("RELOCATION tab count after continue=" + String(coordinator.reader.documentCountForTests))

        coordinator.reader.markCurrentRead(nil)
        let marked = coordinator.reader.homeReadings.first { $0.path == newURL.path }!
        print("COMPLETED before home: completed=\(marked.completed) progress=\(marked.progress)")
        coordinator.showHome()
        let afterHome = coordinator.reader.homeReadings.first { $0.path == newURL.path }!
        print("COMPLETED after home: completed=\(afterHome.completed) progress=\(afterHome.progress)")

        coordinator.home.setRhythm("ink")
        print("RHYTHM current=" + coordinator.home.rhythm + " stored=" + (defaults.string(forKey: "homeRhythm") ?? "nil"))
        let freshHome = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        print("RHYTHM fresh home=" + freshHome.rhythm)
        freshHome.window?.orderOut(nil)
        print("BoundaryRepro completed without touching original application data")
    }
}
