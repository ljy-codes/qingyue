import AppKit

/// Native page contracts. Every URL, reading record and preference belongs to
/// this test; no installed application or user library is opened.
@main
struct PageLayoutWorkflowTests {
    private static var checks = 0
    private static let sizes = [NSSize(width: 1180, height: 760), NSSize(width: 860, height: 620), NSSize(width: 860, height: 520)]
    private static let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/ui-refactor/screenshots")

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-page-layout-" + UUID().uuidString)
        let workspace = root.appendingPathComponent("Workspace")
        let suite = "qingyue-page-layout-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        var items: [ReadingListItem] = []
        var originalBytes: [URL: Data] = [:]
        for index in 0..<27 {
            let ext = ["md", "json", "txt"][index % 3]
            let url = workspace.appendingPathComponent(String(format: "文档-%02d.%@", index, ext))
            let data = Data("页面测试正文 \(index) 😀\n\n  保留空格\t与制表符。\n".utf8)
            try data.write(to: url); originalBytes[url] = data
            var item = ReadingListItem(id: UUID(), path: url.path, pinned: index % 4 == 0, completed: false, progress: Double(index) / 30, sourceAnchor: index, updatedAt: Date(timeIntervalSince1970: Double(index)))
            item.lastOpenedAt = Date(timeIntervalSince1970: Double(index)); item.lastLine = index + 1
            items.append(item)
        }
        var snapshot = ReadingHomeSnapshot(items: items, currentTitle: "文档-26.txt")
        let home = ReadingHomeWindow(supportDirectory: root.appendingPathComponent("HomeSupport"), defaults: defaults, snapshotProvider: { snapshot })
        let library = ReadingLibraryWindow()
        try checkInitialWindow(home.window, name: "home")
        try checkInitialWindow(library.window, name: "files")
        library.apply(snapshot: snapshot)
        home.showWindow(nil); library.showWindow(nil)
        try checkHome(home, snapshot: snapshot)
        try checkLibrary(library, items: items, workspace: workspace)
        try checkNavigation()
        try checkReader(root: root, defaults: defaults, url: workspace.appendingPathComponent("文档-00.md"))
        let preferences = PreferencesWindowController(state: ReaderPreferencesState.defaults(dark: false))
        preferences.present(relativeTo: nil)
        try checkPage(home.window, name: "home", selected: "home")
        try checkPage(library.window, name: "files", selected: "files")
        try checkPreferences(preferences)

        for themeID in ReaderThemeID.allCases {
            for dark in [true, false] {
                snapshot.theme = ReaderTheme(id: themeID, dark: dark)
                library.apply(snapshot: snapshot)
                let content = try require(library.window?.contentView, "library has native content")
                content.layoutSubtreeIfNeeded()
                let table = try require(region("LibraryTable", content) as? NSTableView, "library uses a real native table")
                try expect(sameColor(table.backgroundColor, snapshot.theme.editor), "file table applies \(themeID.rawValue) \(dark) reading surface")
                try checkRail(content, selected: "files")
            }
        }
        for (url, bytes) in originalBytes { try expect(try Data(contentsOf: url) == bytes, "page navigation, filtering and preview preserve generated source bytes") }
        print("PageLayoutWorkflowTests: \(checks) checks passed; screenshots: \(output.path)")
    }

    private static func checkInitialWindow(_ window: NSWindow?, name: String) throws {
        let window = try require(window, name + " has an initial native window")
        let screen = try require(window.screen ?? NSScreen.main, name + " has an available screen")
        let visible = screen.visibleFrame
        let availableContent = NSWindow.contentRect(forFrameRect: visible, styleMask: window.styleMask).size
        let expectedMin = NSSize(width: min(860, availableContent.width), height: min(520, availableContent.height))
        try expect(abs(window.contentMinSize.width - expectedMin.width) <= 1 && abs(window.contentMinSize.height - expectedMin.height) <= 1, name + " allows native user resizing to the supported short content viewport")
        let frame = window.frame
        try expect(frame.minX >= visible.minX - 1 && frame.maxX <= visible.maxX + 1 && frame.minY >= visible.minY - 1 && frame.maxY <= visible.maxY + 1, name + " initial title bar and frame fit the screen's usable area")
        let content = try require(window.contentView, name + " has initial content")
        try expect(content.bounds.width <= availableContent.width + 1 && content.bounds.height <= availableContent.height + 1, name + " initial content honors the available screen height")
    }

    private static func checkHome(_ home: ReadingHomeWindow, snapshot: ReadingHomeSnapshot) throws {
        let content = try require(home.window?.contentView, "home has native content")
        content.layoutSubtreeIfNeeded()
        let recent = views(content).compactMap { $0 as? NSButton }.filter { $0.identifier?.rawValue.hasPrefix("HomeRecent-") == true }
        let expected = snapshot.items.sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }.prefix(5)
        try expect(recent.map { $0.identifier!.rawValue } == expected.map { "HomeRecent-" + $0.id.uuidString }, "compact home shows the five actual latest reading selections")
        let progress = try require(region("HomeProgress", content), "home has linear progress")
        try expect(progress.bounds.height <= 8 && progress.bounds.width > 100, "home progress uses a thin horizontal bar")
        try expect(!views(content).contains { ["HomeRhythm", "HomeQuotes", "HomeChapters"].contains($0.identifier?.rawValue ?? "") }, "home avoids auxiliary reading dashboards")
    }

    private static func checkLibrary(_ library: ReadingLibraryWindow, items: [ReadingListItem], workspace: URL) throws {
        let content = try require(library.window?.contentView, "file library has native content")
        content.layoutSubtreeIfNeeded()
        let table = try require(region("LibraryTable", content) as? NSTableView, "file library has native rows")
        var opened: [ReadingListItem] = [], paths: [String] = [], pinned: [UUID] = []
        library.onOpenItem = { opened.append($0) }; library.onOpenPath = { paths.append($0) }; library.onTogglePin = { pinned.append($0.id) }
        try expect(library.visiblePaths.count == items.count, "recent library includes every stored record")
        library.selectType("markdown")
        try expect(library.visiblePaths.count == 9 && library.visiblePaths.allSatisfy { $0.hasSuffix(".md") }, "type selection filters actual Markdown paths")
        library.setQuery("文档-12")
        try expect(library.query == "文档-12" && library.visiblePaths == [items[12].path], "search combines with the chosen file type")
        library.selectPath(items[12].path)
        try button("LibraryPin", content).performClick(nil)
        try expect(pinned == [items[12].id] && opened.isEmpty && paths.isEmpty, "pin action retains record identity without activating a document")
        try button("LibraryOpenSelected", content).performClick(nil)
        try expect(opened.last?.id == items[12].id && opened.last?.sourceAnchor == items[12].sourceAnchor, "native open preserves the selected reading anchor")
        library.apply(snapshot: ReadingHomeSnapshot(items: items, currentTitle: "文档-26.txt"))
        try expect(library.query == "文档-12" && library.selectedType == "markdown" && library.selectedPath == items[12].path, "metadata refresh preserves the active search, type and selection")
        let enter = try require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: library.window?.windowNumber ?? 0, context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36), "native Return event can be created")
        table.keyDown(with: enter)
        try expect(opened.count == 2 && opened.last?.id == items[12].id, "Return opens the selected native table row once")
        library.setQuery(""); library.selectType("all")
        library.selectPath(items[0].path)
        content.layoutSubtreeIfNeeded()
        let clip = try require(table.enclosingScrollView?.contentView, "native library table has a scrolling viewport")
        let before = clip.bounds.origin
        library.setQuery("文档-12"); library.setQuery("")
        try expect(library.selectedPath == items[0].path, "returning to a search restores its previous selection")
        try expect(abs(clip.bounds.origin.y - before.y) < 1, "returning to a search restores its previous scroll position")
        library.selectScope("pinned")
        try expect(Set(library.visiblePaths) == Set(items.filter(\.pinned).map(\.path)), "pinned scope shows actual stored pin state")
        library.selectScope("recent")
        try expect(library.selectedPath == items[0].path, "switching scope restores the previous recent selection")
        library.setWorkspaceRoot(workspace); library.selectScope("workspace")
        try wait("workspace metadata scan") { library.visiblePaths.count == items.count }
        try expect(Set(library.visiblePaths) == Set(items.map(\.path)), "workspace uses scanner results rather than the recent subset")
        try expect(opened.count == 2 && paths.isEmpty, "metadata browsing and scanning do not open documents")
        library.setQuery("无匹配")
        try expect(library.visiblePaths.isEmpty && !(try button("LibraryOpenSelected", content)).isEnabled, "empty filtered state has no phantom open target")
        library.setQuery(""); library.selectScope("recent")
    }

    private static func checkNavigation() throws {
        let rail = ReaderNavigationRail(frame: NSRect(x: 0, y: 0, width: 148, height: 520))
        rail.update(currentTitle: nil, selected: "home", compact: false)
        try expect(!(try button("Navigation-document", rail)).isEnabled, "current-document action is disabled when there is no active document")
        var events: [String] = []
        rail.onAction = { events.append($0) }
        for compact in [false, true] {
            rail.update(currentTitle: "当前文档.md", selected: "document", compact: compact)
            for key in ["home", "files", "annotations", "document", "settings", "quick"] {
                try button("Navigation-" + key, rail).performClick(nil)
            }
            try checkRail(rail, selected: "document")
        }
        try expect(events == Array(repeating: ["home", "files", "annotations", "document", "settings", "quick"], count: 2).flatMap { $0 }, "wide and compact navigation invoke each action exactly once")
        try expect((try button("Navigation-quick", rail)).toolTip?.contains("⌘K") == true, "quick-open hint matches the actual Mac command shortcut")
    }

    private static func checkReader(root: URL, defaults: UserDefaults, url: URL) throws {
        defaults.set(false, forKey: "restoreSession"); defaults.set(false, forKey: "followSystemAppearance")
        let reader = ReaderWindow(supportDirectory: root.appendingPathComponent("ReaderSupport"), defaults: defaults, createsInitialDocument: false)
        try wait("isolated reader startup") { !reader.isRestoringForTests }
        reader.openURLs([url])
        try wait("open own Markdown fixture") { reader.window?.representedURL?.standardizedFileURL == url.standardizedFileURL }
        let window = try require(reader.window, "reader window exists")
        let content = try require(window.contentView, "reader content exists")
        window.setContentSize(NSSize(width: 1180, height: 760)); content.layoutSubtreeIfNeeded()
        let preview = try require(views(content).compactMap { $0 as? ReadingTextView }.first, "reader has a real rendered document")
        for id in ReaderThemeID.allCases {
            for dark in [true, false] {
                let before = reader.homeTheme
                reader.showPreferences(nil)
                let settings = try require(NSApp.windows.first { $0.isVisible && $0.contentView?.accessibilityIdentifier() == "preferences-content" }, "reader opens actual settings")
                let settingsContent = try require(settings.contentView, "reader settings has native controls")
                try button("preferences-section-theme", settingsContent).performClick(nil)
                let popup = try require(views(settingsContent).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityLabel() == "外观主题" }, "reader settings exposes theme choices")
                popup.selectItem(at: ReaderThemeID.allCases.firstIndex(of: id)!)
                if let action = popup.action { _ = NSApp.sendAction(action, to: popup.target, from: popup) }
                let darkControl = try button("preferences-dark", settingsContent)
                if (darkControl.state == .on) != dark { darkControl.performClick(nil) }
                try expect(reader.homeTheme.id == before.id && reader.homeTheme.dark == before.dark, "editing the settings draft leaves the actual reader appearance unchanged")
                try button("preferences-apply", settingsContent).performClick(nil)
                try wait("apply actual reader theme") { reader.homeTheme.id == id && reader.homeTheme.dark == dark }
                content.layoutSubtreeIfNeeded()
                let theme = ReaderTheme(id: id, dark: dark)
                try expect(sameColor(preview.backgroundColor, theme.editor), "actual reader preview applies \(id.rawValue) \(dark) surface")
                for action in views(content).compactMap({ $0 as? ActionButton }).filter({ $0.isEmphasized && $0.isEnabled && !$0.isHiddenOrHasHiddenAncestor }) {
                    let hover = try require(action.hoverFill, "primary reader action has a hover surface")
                    try expect(action.ink.readerContrastRatio(with: action.fill) >= 4.5 && action.ink.readerContrastRatio(with: hover) >= 4.5, "actual reader primary action remains readable at rest and on hover in \(id.rawValue) \(dark)")
                }
                try expect(!preview.isEditable && reader.homeOpenDocumentText[url.path] == String(data: try Data(contentsOf: url), encoding: .utf8), "appearance changes preserve rendered read-only mode and original source")
                try checkRail(content, selected: "document")
                try capture(content, name: "reader-\(id.rawValue)-\(dark ? "dark" : "light")")
            }
        }
        try checkPage(window, name: "reader", selected: "document")
        try expect(reader.confirmQuit(), "reader page matrix persists only its isolated clean session")
        window.orderOut(nil)
    }

    private static func checkPage(_ window: NSWindow?, name: String, selected: String) throws {
        let window = try require(window, name + " has a native window")
        let content = try require(window.contentView, name + " has native content")
        for size in sizes {
            window.setContentSize(size); content.layoutSubtreeIfNeeded()
            try expect(abs(content.bounds.width - size.width) <= 1 && abs(content.bounds.height - size.height) <= 1, name + " honors \(Int(size.width))×\(Int(size.height)); actual \(content.bounds)")
            try checkControls(content, context: name)
            try checkRail(content, selected: selected)
            if name == "reader" { try checkReaderChrome(content) }
            try capture(content, name: "\(name)-\(Int(size.width))x\(Int(size.height))")
        }
    }

    private static func checkReaderChrome(_ root: NSView) throws {
        let footer = try require(region("QingyueFooter", root), "reader has a native status footer")
        let position = try require(views(footer).compactMap { $0 as? NSTextField }.first { $0.stringValue.hasPrefix("阅读 ·") || $0.stringValue.hasPrefix("行 ") }, "footer exposes the real progress or source line")
        let positionWidth = (position.stringValue as NSString).size(withAttributes: [.font: position.font ?? NSFont.systemFont(ofSize: 10)]).width
        try expect(!position.isHiddenOrHasHiddenAncestor && position.bounds.width >= ceil(positionWidth) - 1 && position.bounds.height > 0, "position/progress text retains enough width to display its complete value")
        let more = try require(region("ReaderMore", root) as? NSPopUpButton, "reader More is a native popup")
        let titleWidth = (more.title as NSString).size(withAttributes: [.font: more.font ?? NSFont.systemFont(ofSize: 12)]).width
        try expect(!more.isHiddenOrHasHiddenAncestor && more.bounds.width >= titleWidth + 28 && (more.cell?.titleRect(forBounds: more.bounds).width ?? 0) >= ceil(titleWidth) - 1, "More reserves space for its complete title and native popup indicator")
        let tabs = try require(region("QingyueTabRow", root), "reader has native tabs")
        let rowRect = tabs.convert(tabs.bounds, to: root)
        for tab in views(tabs).compactMap({ $0 as? DraggableTabButton }).filter({ !$0.isHiddenOrHasHiddenAncestor }) {
            let rect = tab.convert(tab.bounds, to: root)
            try expect(rect.height >= 28 && rect.minY >= rowRect.minY - 1 && rect.maxY <= rowRect.maxY + 1, "native tab label fits inside its compact row without vertical overflow")
        }
    }

    private static func checkPreferences(_ controller: PreferencesWindowController) throws {
        let window = try require(controller.window, "settings has a native window")
        let content = try require(window.contentView, "settings has native content")
        let pane = try require(views(content).compactMap { $0 as? NSSegmentedControl }.first { $0.accessibilityIdentifier() == "preferences-pane-mode" }, "settings has a native parameter/preview selector")
        let resizePath = [NSSize(width: 960, height: 660), NSSize(width: 860, height: 620), NSSize(width: 860, height: 520), NSSize(width: 1180, height: 760)]
        var initialParameterOffset: CGFloat?
        for size in resizePath {
            window.setContentSize(size)
            pane.selectedSegment = 0
            if let action = pane.action { _ = NSApp.sendAction(action, to: pane.target, from: pane) }
            content.layoutSubtreeIfNeeded()
            try expect(abs(content.bounds.width - size.width) <= 1 && abs(content.bounds.height - size.height) <= 1, "settings honors requested content viewport")
            try checkControls(content, context: "settings")
            let offset = try checkParameterAlignment(content, size: size)
            if let initialParameterOffset {
                try expect(abs(offset - initialParameterOffset) <= 1, "parameter left edge remains stable after resizing: initial=\(initialParameterOffset), actual=\(offset), viewport=\(content.bounds)")
            } else { initialParameterOffset = offset }
            try capture(content, name: "settings-\(Int(size.width))x\(Int(size.height))-parameters")
            let apply = try button("preferences-apply", content), cancel = try button("preferences-cancel", content)
            let applyFrame = apply.convert(apply.bounds, to: content), cancelFrame = cancel.convert(cancel.bounds, to: content)
            try expect(!apply.isHiddenOrHasHiddenAncestor && !cancel.isHiddenOrHasHiddenAncestor && !applyFrame.intersects(cancelFrame), "Apply and Cancel remain visible as separate footer actions")
            if !pane.isHiddenOrHasHiddenAncestor {
                pane.selectedSegment = 1
                if let action = pane.action { _ = NSApp.sendAction(action, to: pane.target, from: pane) }
                content.layoutSubtreeIfNeeded()
            }
            let preview = try require(views(content).compactMap { $0 as? ThemePreviewPanel }.first, "settings uses one actual preview")
            try expect(!preview.isHiddenOrHasHiddenAncestor && preview.frame.width > 200 && preview.frame.height > 100, "settings preview has a readable viewport")
            try capture(content, name: "settings-\(Int(size.width))x\(Int(size.height))")
        }
    }

    private static func checkParameterAlignment(_ root: NSView, size: NSSize) throws -> CGFloat {
        let scroll = try require(region("preferences-parameters-scroll", root) as? NSScrollView, "settings parameters use a native scroll viewport")
        let document = try require(scroll.documentView, "settings parameters have native content")
        let scrollRect = scroll.convert(scroll.bounds, to: root)
        let clip = scroll.contentView.bounds
        let titles = ["阅读节奏", "阅读字体", "字号", "行距", "段间距", "阅读版心"]
        let labels = try titles.map { title in
            try require(views(document).compactMap { $0 as? NSTextField }.first { $0.stringValue == title && !$0.isHiddenOrHasHiddenAncestor }, "reading parameter label exists: " + title)
        }
        let labelRects = labels.map { field -> NSRect in
            // NSTextField's frame extends two points beyond its logical text
            // anchor. Check native alignment rectangles in the shared root.
            field.superview!.convert(field.alignmentRect(forFrame: field.frame), to: root)
        }
        let rowRects = labels.map { field -> NSRect in
            let row = field.superview!
            return row.convert(row.bounds, to: root)
        }
        let physical = labels[0].convert(labels[0].bounds, to: root)
        let detail = "viewport=\(Int(size.width))×\(Int(size.height)), scroll=\(scrollRect), clip=\(clip), document=\(document.frame), label=\(physical), aligned=\(labelRects[0]), rows=\(rowRects)"
        try expect(!scroll.isHiddenOrHasHiddenAncestor && abs(clip.minX) <= 1, "parameter viewport has no unintended horizontal scroll: " + detail)
        try expect(labelRects[0].minX >= scrollRect.minX - 1 && labelRects[0].minX <= scrollRect.minX + 40, "reading rhythm stays near the parameter viewport's left edge: " + detail)
        for (labelRect, rowRect) in zip(labelRects, rowRects) {
            try expect(abs(rowRect.minX - rowRects[0].minX) <= 1 && abs(labelRect.minX - labelRects[0].minX) <= 1, "reading parameter rows share a stable left edge: " + detail)
        }
        print("SETTINGS parameter alignment: " + detail)
        return labelRects[0].minX - scrollRect.minX
    }

    private static func checkControls(_ root: NSView, context: String) throws {
        for view in views(root) where view is NSButton || view is NSSegmentedControl || view is NSSearchField {
            guard !view.isHiddenOrHasHiddenAncestor, view.enclosingScrollView == nil else { continue }
            let rect = view.convert(view.bounds, to: root)
            try expect(rect.width > 0 && rect.height > 0 && rect.minX >= -1 && rect.maxX <= root.bounds.maxX + 1 && rect.minY >= -1 && rect.maxY <= root.bounds.maxY + 1, context + " visible control \(view.accessibilityIdentifier()) stays inside the viewport")
        }
    }
    private static func checkRail(_ root: NSView, selected: String) throws {
        let keys = ["home", "files", "annotations", "document", "settings", "quick"]
        for key in keys {
            let control = try button("Navigation-" + key, root)
            try expect(control.accessibilityValue() as? String == (key == selected ? "已选中" : "未选中"), "navigation selection matches the visible page")
            try expect(!(control.accessibilityLabel() ?? "").isEmpty, "navigation has a readable accessible name")
        }
    }
    private static func capture(_ view: NSView, name: String) throws {
        let bitmap = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds), "native page can render")
        view.cacheDisplay(in: view.bounds, to: bitmap)
        try require(bitmap.representation(using: .png, properties: [:]), "native page has PNG bytes").write(to: output.appendingPathComponent(name + ".png"))
    }
    private static func views(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(views) }
    private static func region(_ id: String, _ root: NSView) -> NSView? { views(root).first { $0.identifier?.rawValue == id || $0.accessibilityIdentifier() == id } }
    private static func button(_ id: String, _ root: NSView) throws -> NSButton { try require(region(id, root) as? NSButton, "native action " + id + " exists") }
    private static func sameColor(_ a: NSColor, _ b: NSColor) -> Bool {
        guard let a = a.usingColorSpace(.sRGB), let b = b.usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent - b.redComponent) < 0.001 && abs(a.greenComponent - b.greenComponent) < 0.001 && abs(a.blueComponent - b.blueComponent) < 0.001
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() { guard Date() < deadline else { throw failure("Timed out: " + description) }; _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02)) }
    }
    private static func failure(_ message: String) -> NSError { NSError(domain: "PageLayoutWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
