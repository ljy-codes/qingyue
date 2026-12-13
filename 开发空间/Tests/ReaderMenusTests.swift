import AppKit
import Foundation

@main
struct ReaderMenusTests {
    private static var checks = 0

    private final class ApplicationActions: NSObject {
        @objc func about(_ sender: Any?) {}
    }

    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let temporary = fm.temporaryDirectory.appendingPathComponent("qingyue-menu-workflows-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: temporary, withIntermediateDirectories: true)
        let defaultsDomain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        UserDefaults.standard.removePersistentDomain(forName: defaultsDomain)
        UserDefaults.standard.setVolatileDomain([
            "positions": [String: [Double]](),
            "restoreSession": true, "recoveryEnabled": true, "excludedDraftPaths": [String](),
            "fontSize": 14.0, "followSystemAppearance": false, "dark": true,
            "readingWidth": 680.0, "wrapping": true, "lineNumbers": true
        ], forName: UserDefaults.argumentDomain)
        defer {
            UserDefaults.standard.removePersistentDomain(forName: defaultsDomain)
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            try? fm.removeItem(at: temporary)
        }

        defer { ReaderDefaults.removeIsolatedDomain(for: temporary.appendingPathComponent("support")) }
        let reader = ReaderWindow(supportDirectory: temporary.appendingPathComponent("support"))
        let window = try require(reader.window, "reader window exists")
        reader.showWindow(nil)
        defer { window.orderOut(nil) }
        try wait("initial restore") { editableText(in: window) != nil }
        let appTarget = ApplicationActions()
        let menus = ReaderMenus(reader: reader, applicationTarget: appTarget, aboutAction: #selector(ApplicationActions.about(_:)))
        app.mainMenu = menus.mainMenu
        reader.configureWindowMenus(menus.windowGroups)
        window.contentView?.layoutSubtreeIfNeeded()
        let bar = try require(allViews(in: window).compactMap { $0 as? WindowMenuBar }.first, "window menu row is attached")
        let expected = ["文件", "编辑", "搜索", "视图", "标签", "帮助"]
        try expect(menus.windowGroups.map { $0.title } == expected, "six window menu groups are ordered")
        try expect(menus.mainMenu.items.map { $0.title } == ["轻阅"] + expected, "native menu contains the same command groups plus the app menu")
        let titleButtons = descendants(bar).compactMap { $0 as? NSButton }
        try expect(titleButtons.map { $0.title } == expected, "all six headings are directly clickable in the window")
        try expect(titleButtons.allSatisfy { $0.isHiddenOrHasHiddenAncestor }, "content uses compact actions while commands remain in the native global menu")
        for group in menus.windowGroups {
            try expect(menus.mainMenu.item(withTitle: group.title)?.submenu === group.menu, "\(group.title) shares its menu object with the native menu")
        }
        let allItems = recursiveItems(menus.mainMenu)
        var shortcuts: [String: NSMenuItem] = [:]
        for item in allItems where !item.keyEquivalent.isEmpty {
            let key = "\(item.keyEquivalentModifierMask.rawValue):\(item.keyEquivalent)"
            if let other = shortcuts[key] {
                try expect(item.action == #selector(ReaderWindow.showPreferences(_:)) && other.action == item.action, "only the same Settings command may repeat a shortcut")
            } else { shortcuts[key] = item }
        }
        let fileMenu = try require(menus.mainMenu.item(withTitle: "文件")?.submenu, "file menu exists")
        let searchMenu = try require(menus.mainMenu.item(withTitle: "搜索")?.submenu, "search menu exists")
        let viewMenu = try require(menus.mainMenu.item(withTitle: "视图")?.submenu, "view menu exists")
        let editMenu = try require(menus.mainMenu.item(withTitle: "编辑")?.submenu, "edit menu exists")
        let tabsMenu = try require(menus.mainMenu.item(withTitle: "标签")?.submenu, "tabs menu exists")
        let quick = try menuItem(fileMenu, action: #selector(ReaderWindow.quickOpen(_:)))
        try expect(quick.keyEquivalent == "p" && quick.keyEquivalentModifierMask == [.command, .shift], "quick open retains CmdShiftP")
        let saveAll = try menuItem(fileMenu, action: #selector(ReaderWindow.saveAllDocuments(_:)))
        try expect(saveAll.keyEquivalent == "s" && saveAll.keyEquivalentModifierMask == [.command, .option], "save all retains CmdOptionS")
        let find = try menuItem(searchMenu, action: #selector(ReaderWindow.showFind(_:)))
        try expect(find.target === reader && find.keyEquivalent == "f", "search heading targets the same reader action")
        try expect(try menuItem(fileMenu, action: #selector(ReaderWindow.renameCurrentDocument(_:))).keyEquivalent.isEmpty, "file rename does not claim an existing shortcut")
        try expect(try menuItem(tabsMenu, action: #selector(ReaderWindow.renameCurrentDocument(_:))).keyEquivalent.isEmpty, "tab rename uses the same action without a conflicting shortcut")

        // The top-level side-panel switch must remain outside the hidden sidebar.
        let topSidebar = reader.sidebarToggleForTests
        let root = try require(window.contentView, "window has root content")
        let initialEditorX = editableText(in: window)?.enclosingScrollView.map { root.convert($0.bounds, from: $0).minX } ?? -1
        topSidebar.performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expect(!topSidebar.isHiddenOrHasHiddenAncestor, "collapse leaves a visible expand button")
        let hiddenEditorX = editableText(in: window)?.enclosingScrollView.map { root.convert($0.bounds, from: $0).minX } ?? -1
        try expect(hiddenEditorX < initialEditorX, "collapsing sidebar expands the actual document area")
        let sidebarMenu = try menuItem(viewMenu, action: #selector(ReaderWindow.toggleSidebar(_:)))
        try expect(reader.validateMenuItem(sidebarMenu) && sidebarMenu.state == .off, "native view menu reflects a collapsed sidebar")
        topSidebar.performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expect(!topSidebar.isHiddenOrHasHiddenAncestor, "the visible switch reopens the sidebar")
        try expect(reader.validateMenuItem(sidebarMenu) && sidebarMenu.state == .on, "menu state reflects a reopened sidebar")
        for _ in 0..<6 { topSidebar.performClick(nil); topSidebar.performClick(nil) }
        try expect(topSidebar.window === window, "repeated hide/show never loses the toggle")

        // A narrow window preserves the native menu and visible sidebar switch.
        window.setContentSize(NSSize(width: 860, height: 600))
        root.layoutSubtreeIfNeeded()
        let switchFrame = root.convert(topSidebar.bounds, from: topSidebar)
        try expect(switchFrame.minX >= 0 && switchFrame.maxX <= root.bounds.maxX, "sidebar control stays inside the narrow window")
        try expect(menus.mainMenu.items.map { $0.title } == ["轻阅"] + expected, "all command groups remain available through the native menu at narrow widths")
        let more = try require(allViews(in: window).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityIdentifier() == "ReaderMore" }, "compact toolbar has a native More menu")
        let focusItem = try require(more.menu?.items.first { $0.action == #selector(ReaderWindow.toggleFocus(_:)) }, "More retains the real focus command")
        try expect(app.sendAction(focusItem.action!, to: focusItem.target, from: focusItem), "native More focus command dispatches")
        try expect(bar.isHiddenOrHasHiddenAncestor && !topSidebar.isHiddenOrHasHiddenAncestor, "focus keeps the sidebar switch and native global commands available")
        let exitFocus = try require(allViews(in: window).compactMap { $0 as? NSButton }.first { $0.title == "退出专注" }, "focus exit action stays available")
        try expect(!exitFocus.isHiddenOrHasHiddenAncestor, "focus mode has a visible exit")
        exitFocus.performClick(nil)
        try expect(bar.isHiddenOrHasHiddenAncestor && !topSidebar.isHiddenOrHasHiddenAncestor && !more.isHiddenOrHasHiddenAncestor, "focus exit restores compact document actions")

        let recentMenu = try require(fileMenu.item(withTitle: "最近文件")?.submenu, "recent submenu exists")
        let emptyRecent = recentMenu.items.filter { $0.representedObject is String }
        try expect(emptyRecent.isEmpty, "test starts with no user recent files")
        let jsonURL = temporary.appendingPathComponent("配置.json")
        try Data("{\"value\":1,\"标题\":\"原文 😀\"}\n".utf8).write(to: jsonURL)
        reader.openURLs([jsonURL])
        try wait("open JSON fixture") { window.representedURL == jsonURL }
        let sameRecent = try require(fileMenu.item(withTitle: "最近文件")?.submenu, "recent submenu survives refresh")
        try expect(sameRecent === recentMenu, "refresh reuses the shared recent submenu object")
        try expect(recentMenu.items.contains { ($0.representedObject as? String) == jsonURL.path }, "opening a file updates both menu entry points")
        bar.prepareMenu?(fileMenu)
        try expect(recentMenu.items.filter { ($0.representedObject as? String) == jsonURL.path }.count == 1, "preparing the window menu does not duplicate recent files")

        let editor = try require(editableText(in: window), "JSON source editor is attached")
        let undo = try menuItem(editMenu, action: #selector(ReaderWindow.undoEdit(_:)))
        let redo = try menuItem(editMenu, action: #selector(ReaderWindow.redoEdit(_:)))
        let format = try require(recursiveItems(editMenu).first { $0.action == #selector(ReaderWindow.formatJSON(_:)) }, "JSON formatting action exists")
        window.makeFirstResponder(editor)
        try expect(!reader.validateMenuItem(undo) && !reader.validateMenuItem(redo), "clean document has no undo or redo menu action")
        try expect(reader.validateMenuItem(format), "JSON formatting is available while editing JSON")
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        editor.insertText(" ", replacementRange: editor.selectedRange())
        editor.breakUndoCoalescing()
        try expect(reader.validateMenuItem(undo), "source edit enables undo")
        reader.toggleReading(nil)
        try expect(!reader.validateMenuItem(format), "JSON format command is disabled in reading mode")
        try expect(!reader.validateMenuItem(undo) && !reader.validateMenuItem(redo), "source undo and redo are disabled in reading mode")
        reader.toggleReading(nil)
        window.makeFirstResponder(editor)
        try expect(app.sendAction(undo.action!, to: undo.target, from: undo), "native menu action reaches reader undo")
        try expect(editor.string == "{\"value\":1,\"标题\":\"原文 😀\"}\n", "menu undo acts on the expected document")
        try expect(reader.validateMenuItem(redo), "undo enables matching redo action")
        reader.clearRecent(nil)
        try expect(recentMenu.items.filter { $0.representedObject is String }.isEmpty, "clearing history refreshes the same submenu")
        try expect(Data(contentsOf: jsonURL) == Data("{\"value\":1,\"标题\":\"原文 😀\"}\n".utf8), "menu and layout tests do not rewrite source files")
        try verifyPreviewReadOnlyMenus(reader, editMenu: editMenu, directory: temporary)

        // Flush only clean test state. No user support directory or preferences
        // domain is used by this executable.
        try expect(reader.confirmQuit(), "clean test documents can persist their isolated session")
        print("ReaderMenusTests: \(checks) checks passed")
    }

    private static func verifyPreviewReadOnlyMenus(_ reader: ReaderWindow, editMenu: NSMenu, directory: URL) throws {
        let markdownActions: Set<Selector> = [
            #selector(ReaderWindow.insertMarkdownTableRow(_:)), #selector(ReaderWindow.deleteMarkdownTableRow(_:)),
            #selector(ReaderWindow.insertMarkdownTableColumn(_:)), #selector(ReaderWindow.deleteMarkdownTableColumn(_:)),
            #selector(ReaderWindow.alignMarkdownTableLeft(_:)), #selector(ReaderWindow.alignMarkdownTableCenter(_:)),
            #selector(ReaderWindow.alignMarkdownTableRight(_:)), #selector(ReaderWindow.toggleMarkdownTask(_:)),
            #selector(ReaderWindow.pasteMarkdownTable(_:)), #selector(ReaderWindow.insertMarkdownImage(_:))
        ]
        let mutatingActions = markdownActions.union([#selector(ReaderWindow.formatDocument(_:)), #selector(ReaderWindow.formatJSON(_:))])
        let mutators = recursiveItems(editMenu).filter { $0.action.map(mutatingActions.contains) == true }
        try expect(mutators.count == 12, "the real edit menu exposes both formatting actions and all Markdown source mutators")
        let generic = try menuItem(editMenu, action: #selector(ReaderWindow.formatDocument(_:)))
        let fixtures = [
            ("自有只读菜单.txt", "alpha 中文 😀\n\tTabbed 行  \n    Spaced 行\n\n\n尾行  \n"),
            ("自有只读菜单.json", "{\"title\":\"中文 😀\",\"value\":1}\n"),
            ("自有只读菜单.md", "#   自有标题 😀\n\n- [ ] 未完成任务\n\n正文。\n")
        ]
        let window = try require(reader.window, "read-only menu checks have an actual window")
        for (name, source) in fixtures {
            let url = directory.appendingPathComponent(name)
            try Data(source.utf8).write(to: url)
            reader.openURLs([url])
            try wait("open " + name) { window.representedURL == url }
            let readingView = try require(allViews(in: window).compactMap { $0 as? ReadingTextView }.first, "reader has an actual preview view")
            if readingView.isHiddenOrHasHiddenAncestor { reader.toggleReading(nil) }
            try expect(!readingView.isHiddenOrHasHiddenAncestor && !readingView.isEditable, "preview remains read-only for " + name)
            reader.validateDocument(nil)
            editMenu.update()
            for item in mutators {
                item.menu?.update()
                try expect(!reader.validateMenuItem(item) && !item.isEnabled, "native edit menu disables \(item.title) in preview: " + name)
            }
            let before = readingView.string, anchor = reader.sourceAnchorForTests
            reader.formatDocument(nil); reader.formatJSON(nil)
            RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.15))
            try expect(!readingView.isHiddenOrHasHiddenAncestor && readingView.string == before, "direct format selectors cannot leave or mutate the preview: " + name)
            try expect(reader.homeOpenDocumentText[url.path] == source && reader.sourceAnchorForTests == anchor && !window.isDocumentEdited, "preview actions preserve source, anchor and clean state: " + name)
            try expect(try Data(contentsOf: url) == Data(source.utf8), "preview menu boundaries preserve original bytes: " + name)
            reader.toggleReading(nil)
            editMenu.update()
            try expect(reader.validateMenuItem(generic) && generic.isEnabled, "generic formatting becomes available again only after entering editing: " + name)
            if name.hasSuffix(".md") {
                for item in mutators where item.action.map(markdownActions.contains) == true {
                    item.menu?.update()
                    try expect(reader.validateMenuItem(item) && item.isEnabled, "Markdown editing restores its native source commands: " + item.title)
                }
            }
        }
    }

    private static func recursiveItems(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in [item] + (item.submenu.map(recursiveItems) ?? []) }
    }
    private static func descendants(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(descendants) }
    private static func allViews(in window: NSWindow) -> [NSView] { window.contentView.map(descendants) ?? [] }
    private static func editableText(in window: NSWindow) -> NSTextView? {
        allViews(in: window).compactMap { $0 as? NSTextView }.first { !$0.isFieldEditor && $0.isEditable && $0.accessibilityLabel() == "文本编辑区" }
    }
    private static func menuItem(_ menu: NSMenu, action: Selector) throws -> NSMenuItem {
        try require(menu.items.first { $0.action == action }, "menu contains \(action)")
    }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 6)
        while !predicate() {
            guard Date() < deadline else { throw failure("Timed out: " + description) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value = value else { throw failure(message) }
        return value
    }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try condition() else { throw failure(message) }
        checks += 1
    }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ReaderMenusTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
