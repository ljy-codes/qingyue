import AppKit

/// Reproducible native screenshots of the fixed short-document workflow.
/// Uses only a synthetic JSON file, disposable support root and private suite.
/// Run from the repository root, or pass that root as the first argument.
@main
struct ShortJSONVisualRepro {
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let repository = URL(fileURLWithPath: CommandLine.arguments.dropFirst().first
            ?? FileManager.default.currentDirectoryPath, isDirectory: true)
        let screenshots = repository.appendingPathComponent("docs/screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: screenshots, withIntermediateDirectories: true)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-short-json-visual-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        let suite = "qingyue-short-json-visual-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defaults.set("still", forKey: "homeRhythm")
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: temporary)
        }

        let source = "{\n  \"name\": \"完整 JSON 😀\",\n  \"enabled\": true\n}"
        let file = temporary.appendingPathComponent("阅读显示示例.json")
        try Data(source.utf8).write(to: file)
        let coordinator = ReadingHomeCoordinator(supportDirectory: temporary.appendingPathComponent("Support"), defaults: defaults)
        try wait("initial restoration") { !coordinator.reader.isRestoringForTests }
        coordinator.showHome()
        coordinator.openLocation(path: file.path, sourceAnchor: source.utf16.count)
        try wait("synthetic JSON opening") { coordinator.reader.window?.representedURL == file }
        let window = try require(coordinator.reader.window, "native reader window")
        window.setContentSize(NSSize(width: 1180, height: 760))
        coordinator.reader.showWindow(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        pump(0.25)
        let editor = try require(views(window.contentView).compactMap { $0 as? EditorTextView }.first, "source editor")
        let preview = try require(views(window.contentView).compactMap { $0 as? ReadingTextView }.first, "reading preview")
        guard !editor.isHiddenOrHasHiddenAncestor, editor.string == source else { throw failure("JSON did not open for editing") }
        try checkGeometry(editor, reader: coordinator.reader, sourceLength: source.utf16.count, mode: "edit")
        try capture(window, to: screenshots.appendingPathComponent("qingyue-build26-json-edit.png"))

        // Keep the caret at EOF; scrolling must be constrained independently
        // so the opening brace and all four source lines remain visible.
        editor.setSelectedRange(NSRange(location: source.utf16.count, length: 0))
        coordinator.reader.toggleReading(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        pump(0.15)
        guard !preview.isHiddenOrHasHiddenAncestor, preview.string == source else { throw failure("explicit JSON preview did not retain all source lines") }
        try checkGeometry(preview, reader: coordinator.reader, sourceLength: source.utf16.count, mode: "preview-at-EOF")
        try capture(window, to: screenshots.appendingPathComponent("qingyue-build26-json-preview-eof.png"))
        guard try Data(contentsOf: file) == Data(source.utf8) else { throw failure("source bytes changed") }
        guard coordinator.confirmQuit() else { throw failure("isolated workspace did not persist") }
        print("PASS native edit and EOF-preview screenshots; source bytes unchanged; no production document or file panel used")
    }

    private static func checkGeometry(_ view: NSTextView, reader: ReaderWindow, sourceLength: Int, mode: String) throws {
        let manager = try require(view.layoutManager, "layout manager")
        let container = try require(view.textContainer, "text container")
        let scroll = try require(view.enclosingScrollView, "native scroll view")
        manager.ensureLayout(for: container)
        let visible = view.visibleRect.insetBy(dx: -1, dy: -1)
        for location in [0, sourceLength - 1] {
            let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: location, length: 1), actualCharacterRange: nil)
            let rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
                .offsetBy(dx: view.textContainerOrigin.x, dy: view.textContainerOrigin.y)
            guard visible.contains(rect) else { throw failure("first or last source line is clipped in " + mode) }
        }
        guard abs(scroll.contentView.bounds.minY) < 1,
              view.selectedRange() == NSRange(location: sourceLength, length: 0),
              reader.sourceAnchorForTests == sourceLength else { throw failure("scrolling changed EOF anchor or left an invalid short-document origin in " + mode) }
        print("GEOMETRY \(mode): originY=\(scroll.contentView.bounds.minY), viewportHeight=\(scroll.contentSize.height), documentHeight=\(view.frame.height), sourceAnchor=\(reader.sourceAnchorForTests), caret=\(view.selectedRange().location), firstAndLastVisible=true")
    }

    private static func capture(_ window: NSWindow, to destination: URL) throws {
        let view = try require(window.contentView, "window content")
        view.layoutSubtreeIfNeeded()
        let bitmap = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds), "native window bitmap")
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let data = try require(bitmap.representation(using: .png, properties: [:]), "PNG data")
        try data.write(to: destination)
        print("SCREENSHOT \(destination.lastPathComponent): content=\(Int(view.bounds.width))×\(Int(view.bounds.height)), pixels=\(bitmap.pixelsWide)×\(bitmap.pixelsHigh)")
    }

    private static func views(_ view: NSView?) -> [NSView] { guard let view else { return [] }; return [view] + view.subviews.flatMap { views($0) } }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure("missing " + message) }; return value }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ShortJSONVisualRepro", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() {
            guard Date() < deadline else { throw failure("timed out: " + description) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func pump(_ seconds: TimeInterval) { RunLoop.current.run(until: Date(timeIntervalSinceNow: seconds)) }
}
