import AppKit

/// Exercises real windows and scoped preferences; never opens user documents.
@main
struct SidebarNavigationWorkflowTests {
    private static var checks = 0
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-sidebar-" + UUID().uuidString)
        let first = temporary.appendingPathComponent("first"), second = temporary.appendingPathComponent("second")
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            ReaderDefaults.removeIsolatedDomain(for: first); ReaderDefaults.removeIsolatedDomain(for: second)
            try? FileManager.default.removeItem(at: temporary)
        }
        let defaults = ReaderDefaults.make(supportDirectory: first)
        defaults.set(false, forKey: "restoreSession"); defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(284.0, forKey: "documentSidebarWidth")
        let coordinator = ReadingHomeCoordinator(supportDirectory: first, defaults: defaults)
        let reader = coordinator.reader
        let source = temporary.appendingPathComponent("sidebar.md")
        let original = Data(("# 章节\n\n" + Array(repeating: "正文与位置 😀\n", count: 120).joined()).utf8)
        try original.write(to: source)
        reader.openURLs([source])
        try wait { reader.window?.representedURL == source }
        let readerWindow = try require(reader.window, "reader window exists")
        let readerRoot = try require(readerWindow.contentView, "reader has content")
        let homeRoot = try require(coordinator.home.window?.contentView, "home has content")
        let libraryRoot = try require(coordinator.library.window?.contentView, "library has content")
        let sidebar = try view("QingyueSidebar", readerRoot)
        let selector = try require(views(readerRoot).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityIdentifier() == "ReaderSidebarSelector" }, "sidebar selector exists")
        selector.selectItem(at: 0)
        if let action = selector.action { _ = NSApp.sendAction(action, to: selector.target, from: selector) }
        readerWindow.setContentSize(NSSize(width: 1180, height: 760)); readerRoot.layoutSubtreeIfNeeded()
        let oldWidth = sidebar.bounds.width
        let close = try button("ReaderSidebarClose", readerRoot)
        try expect(close.bounds.width >= 28 && close.bounds.height >= 28, "document sidebar close has a usable hit target")
        close.performClick(nil); readerRoot.layoutSubtreeIfNeeded()
        try expect(sidebar.isHidden, "internal close hides the document sidebar")
        try expect(defaults.object(forKey: "documentSidebarVisible") as? Bool == false, "document sidebar visibility persists")
        try expect(!reader.sidebarToggleForTests.isHiddenOrHasHiddenAncestor, "external document sidebar restore remains available")
        reader.sidebarToggleForTests.performClick(nil); readerRoot.layoutSubtreeIfNeeded()
        try expect(!sidebar.isHidden && abs(sidebar.bounds.width - oldWidth) < 1, "restore preserves document sidebar width")
        try expect(selector.indexOfSelectedItem == 0, "restore preserves the selected outline page")
        readerWindow.setContentSize(NSSize(width: 860, height: 520)); readerRoot.layoutSubtreeIfNeeded()
        readerWindow.setContentSize(NSSize(width: 1180, height: 760)); readerRoot.layoutSubtreeIfNeeded()
        try expect(abs(sidebar.bounds.width - 284) < 1 && defaults.double(forKey: "documentSidebarWidth") == 284, "temporary narrow layout preserves the preferred sidebar width")

        let roots = [homeRoot, libraryRoot, readerRoot]
        for root in roots { try expect(!(try rail(root)).isHidden, "all pages initially show navigation") }
        coordinator.home.window?.makeFirstResponder(try button("Navigation-files", homeRoot))
        try button("Navigation-close", homeRoot).performClick(nil)
        for root in roots { root.layoutSubtreeIfNeeded(); try expect((try rail(root)).isHidden, "closing navigation synchronizes all pages") }
        try expect((coordinator.home.window?.firstResponder as? NSView)?.isDescendant(of: try rail(homeRoot)) != true, "closing a focused home rail moves keyboard focus outside the hidden region")
        try expect(!ReaderDefaults.navigationVisible(in: defaults), "page navigation visibility persists in the shared scope")
        try button("LibraryNavigationToggle", libraryRoot).performClick(nil)
        for root in roots { root.layoutSubtreeIfNeeded(); try expect(!(try rail(root)).isHidden, "an external restore synchronizes all pages") }

        for size in [NSSize(width: 860, height: 520), NSSize(width: 1180, height: 760)] {
            for window in [coordinator.home.window!, coordinator.library.window!, readerWindow] {
                window.setContentSize(size); window.contentView?.layoutSubtreeIfNeeded()
                let root = window.contentView!
                let navigation = try rail(root), close = try button("Navigation-close", root)
                let expectedWidth: CGFloat = (window === readerWindow || size.width < 1100) ? 60 : 148
                try expect(abs(navigation.bounds.width - expectedWidth) < 1, "each page uses the correct compact or wide navigation width")
                let rect = navigation.convert(close.bounds, from: close)
                try expect(rect.minX >= 0 && rect.maxX <= navigation.bounds.maxX + 1 && rect.height >= 28, "navigation close fits wide and compact rails")
            }
        }
        let navToggle = try button("ReaderNavigationToggle", readerRoot)
        reader.toggleFocus(nil); readerRoot.layoutSubtreeIfNeeded()
        try expect((try rail(readerRoot)).isHidden && !navToggle.isEnabled, "focus temporarily hides navigation and disables its toggle")
        try expect(ReaderDefaults.navigationVisible(in: defaults), "focus does not change the saved navigation preference")
        let sidebarBeforeFocusToggle = defaults.bool(forKey: "documentSidebarVisible")
        reader.toggleSidebar(nil)
        try expect(defaults.bool(forKey: "documentSidebarVisible") != sidebarBeforeFocusToggle && sidebar.isHidden, "document sidebar shortcut retains its focus-mode preference contract")
        reader.toggleSidebar(nil); reader.toggleFocus(nil); readerRoot.layoutSubtreeIfNeeded()
        try expect(!(try rail(readerRoot)).isHidden && !sidebar.isHidden, "leaving focus restores both prior visible preferences")

        let isolated = ReadingHomeCoordinator(supportDirectory: second)
        try button("Navigation-close", readerRoot).performClick(nil)
        try expect((try rail(homeRoot)).isHidden, "reader close also hides the shared home navigation")
        try expect(!(try rail(isolated.home.window!.contentView!)).isHidden, "another support scope does not inherit navigation changes")
        let reopened = ReadingHomeCoordinator(supportDirectory: first)
        for root in [reopened.home.window!.contentView!, reopened.library.window!.contentView!, reopened.reader.window!.contentView!] {
            root.layoutSubtreeIfNeeded(); try expect((try rail(root)).isHidden, "recreated windows restore the collapsed navigation preference")
        }
        reader.sidebarToggleForTests.performClick(nil)
        try expect(defaults.object(forKey: "documentSidebarVisible") as? Bool == false, "the document sidebar close preference is saved before recreating its window")
        let reopenedReader = ReaderWindow(supportDirectory: first, createsInitialDocument: false)
        try expect((try view("QingyueSidebar", reopenedReader.window!.contentView!)).isHidden, "recreated reader restores its collapsed document sidebar")
        try expect(try Data(contentsOf: source) == original, "navigation and focus never modify the source file")
        print("SidebarNavigationWorkflowTests: \(checks) checks passed")
    }
    private static func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    private static func view(_ id: String, _ root: NSView) throws -> NSView { try require(views(root).first { $0.identifier?.rawValue == id || $0.accessibilityIdentifier() == id }, "view \(id) exists") }
    private static func button(_ id: String, _ root: NSView) throws -> NSButton { try require(try view(id, root) as? NSButton, "button \(id) exists") }
    private static func rail(_ root: NSView) throws -> ReaderNavigationRail { try require(views(root).compactMap { $0 as? ReaderNavigationRail }.first, "navigation exists") }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws { guard try value() else { throw failure(message) }; checks += 1 }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func wait(_ predicate: () -> Bool) throws { let limit = Date(timeIntervalSinceNow: 12); while !predicate() { guard Date() < limit else { throw failure("Timed out opening fixture") }; _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02)) } }
    private static func failure(_ message: String) -> NSError { NSError(domain: "SidebarNavigationWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
