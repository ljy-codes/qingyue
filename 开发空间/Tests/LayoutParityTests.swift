import AppKit
import Foundation

/// Geometry and state checks for the Windows-derived application layout. All
/// document and recovery I/O stays under an isolated temporary directory.
@main
struct LayoutParityTests {
    private static var checks = 0
    static func main() {
        do { try run() }
        catch {
            FileHandle.standardError.write(Data(("LayoutParityTests failed: " + error.localizedDescription + "\n").utf8))
            exit(1)
        }
    }
    static func run() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let domain = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
        UserDefaults.standard.setVolatileDomain([
            "recent": [String](), "positions": [String: [Double]](), "fontSize": 14.0,
            "dark": true, "followSystemAppearance": false, "readingWidth": 720.0,
            "wrapping": true, "lineNumbers": true, "restoreSession": true,
            "recoveryEnabled": true, "excludedDraftPaths": [String]()
        ], forName: UserDefaults.argumentDomain)
        let rootDirectory = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-layout-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
        defer {
            UserDefaults.standard.removePersistentDomain(forName: domain)
            UserDefaults.standard.removeVolatileDomain(forName: UserDefaults.argumentDomain)
            try? FileManager.default.removeItem(at: rootDirectory)
        }
        let markdownURL = rootDirectory.appendingPathComponent("布局.md")
        let markdown = "# 布局标题\n\n正文 needle。\n\n## 第二节\n\n| 文件 | 内容 |\n| --- | --- |\n| TXT | 阅读 |\n"
        let jsonURL = rootDirectory.appendingPathComponent("布局.json")
        let json = "{\"name\":\"布局 😀\",\"port\":8080}\n"
        let plainURL = rootDirectory.appendingPathComponent("布局.txt")
        try Data(markdown.utf8).write(to: markdownURL)
        try Data(json.utf8).write(to: jsonURL)
        try Data("普通正文\n".utf8).write(to: plainURL)
        defer { ReaderDefaults.removeIsolatedDomain(for: rootDirectory.appendingPathComponent("Support")) }
        let reader = ReaderWindow(supportDirectory: rootDirectory.appendingPathComponent("Support"))
        let window = try required(reader.window, "reader window exists")
        reader.showWindow(nil)
        defer { window.orderOut(nil) }
        try wait("initial recovery") { sourceView(window)?.isEditable == true }
        window.setContentSize(NSSize(width: 1120, height: 760))
        let root = try required(window.contentView, "root content exists")
        root.layoutSubtreeIfNeeded()
        let menu = try region("QingyueMenuRow", root)
        let header = try region("QingyueHeader", root)
        let tabs = try region("QingyueTabRow", root)
        let find = try region("QingyueSearchPanel", root)
        let body = try region("QingyueBody", root)
        let sidebar = try region("QingyueSidebar", root)
        let tools = try region("QingyueContextToolbar", root)
        let footer = try region("QingyueFooter", root)
        let rail = try required(descendants(root).first { $0 is ReaderNavigationRail }, "reader shares the native page navigation")
        try expect(header.superview === menu && abs(frame(menu, root).midY - frame(header, root).midY) < 1, "document title and primary actions share the compact header")
        try expect(frame(menu, root).height + frame(tabs, root).height + frame(tools, root).height <= 140, "document chrome leaves continuous vertical reading space")
        for pair in [(menu, tabs), (tabs, body)] { try expect(frame(pair.0, root).minY >= frame(pair.1, root).maxY - 1, "document rows preserve top-to-bottom order") }
        try expect(frame(body, root).minY >= frame(footer, root).maxY - 1, "footer sits below the document workspace")
        for row in [menu, tabs, body, footer] { try expect(abs(frame(row, root).minX - frame(rail, root).maxX) <= 1 && abs(frame(row, root).maxX - root.bounds.width) <= 1, "document rows align beside persistent navigation") }
        try expect(abs(sidebar.frame.width - 196) <= 1, "single-context sidebar has a compact reserved width")
        try expect(frame(tools, root).minX >= frame(sidebar, root).maxX - 1, "toolbar belongs to the document area")
        let headerButtons = visibleButtons(header)
        try expect(headerButtons.map(\.title).filter { !$0.isEmpty } == ["打开", "保存", "返回预览"], "editing header exposes the file and save actions")
        let save = try required(headerButtons.first { $0.accessibilityIdentifier() == "ReaderSave" } as? ActionButton, "editing exposes a native save action")
        let readingAction = try required(headerButtons.first { $0.title == "返回预览" } as? ActionButton, "editing can return to reading")
        try expect(save.isEmphasized && !readingAction.isEmphasized, "Save is the primary action while editing")
        let primaryActions = (descendants(header) + descendants(tools)).compactMap { $0 as? ActionButton }.filter { $0.isEmphasized && !$0.isHiddenOrHasHiddenAncestor }
        try expect(primaryActions.count == 1 && primaryActions.first === save, "editing presents Save as its single primary action")
        var returnedHome = false; reader.onReturnHome = { returnedHome = true }
        try required(descendants(rail).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "Navigation-home" }, "shared rail returns home").performClick(nil)
        try expect(returnedHome, "home navigation delegates without closing the active document")
        let sidebarToggle = reader.sidebarToggleForTests
        try expect(abs(sidebarToggle.frame.width - 30) <= 1, "sidebar switch stays compact and available outside the sidebar")
        let plus = try required(visibleButtons(tabs).first { $0.title == "+" }, "new document remains directly clickable")
        try expect(frame(plus, root).maxX >= root.bounds.width - 20, "new-document action remains at the right of the tab row")
        let selector = try required(descendants(sidebar).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityIdentifier() == "ReaderSidebarSelector" }, "sidebar has one real context selector")
        try expect(selector.itemTitles == ["文档目录", "最近打开"] && selector.indexOfSelectedItem == 1, "context selector describes the currently visible recent page")
        let sideScroll = try region("ReaderSidebarScroll", sidebar)
        try expect(sidebar as? ColorView != nil && (sidebar as! ColorView).radius == 0, "sidebar uses the shared panel surface")
        try checkFooter(footer, root: root, editing: true)

        reader.openURLs([markdownURL])
        try wait("open Markdown") { window.representedURL?.lastPathComponent == markdownURL.lastPathComponent && readingView(window)?.isHiddenOrHasHiddenAncestor == false }
        root.layoutSubtreeIfNeeded()
        let more = try required(descendants(tools).compactMap { $0 as? NSPopUpButton }.first { $0.accessibilityIdentifier() == "ReaderMore" }, "reading has an actual More menu")
        let moreMenu = try required(more.menu, "More holds native menu commands")
        for action in [#selector(ReaderWindow.toggleFocus(_:)), #selector(ReaderWindow.toggleBookmark(_:)), #selector(ReaderWindow.copyReadingFull(_:)), #selector(ReaderWindow.exportReadingHTML(_:))] {
            try expect(moreMenu.items.contains { $0.action == action && $0.target === reader }, "secondary reading actions remain reachable through the native More menu")
        }
        let readingLabels = visibleButtons(tools).filter { !($0 is NSPopUpButton) }.map(\.title)
        try expect(readingLabels == ["查找", "Aa"], "reading toolbar exposes only its compact actions beside More")
        try checkFooter(footer, root: root, editing: false)
        if sidebar.isHidden { reader.sidebarToggleForTests.performClick(nil) }
        selector.selectItem(at: 0)
        if let action = selector.action { _ = NSApp.sendAction(action, to: selector.target, from: selector) }
        root.layoutSubtreeIfNeeded()
        try expect(selector.indexOfSelectedItem == 0 && visibleButtons(sideScroll).map(\.title) == ["布局标题", "第二节"], "directory selection renders actual active-document headings")
        selector.selectItem(at: 1)
        if let action = selector.action { _ = NSApp.sendAction(action, to: selector.target, from: selector) }
        root.layoutSubtreeIfNeeded()
        let recentRow = try required(descendants(sideScroll).compactMap { $0 as? RecentFileRow }.first { $0.toolTip == markdownURL.path }, "recent context exposes the actual Markdown path")
        try expect(selector.indexOfSelectedItem == 1 && recentRow.nameLabel.stringValue == markdownURL.lastPathComponent && !visibleButtons(sideScroll).contains { $0.title == "第二节" }, "recent selection replaces heading contents with the actual recent files")
        try expect(recentRow.accessibilityPerformPress() && window.representedURL?.standardizedFileURL == markdownURL.standardizedFileURL, "actual recent row opens its own source through native accessibility")
        let divider = try required(descendants(sidebar).compactMap { $0 as? ReaderSidebarDivider }.first, "context sidebar exposes a native resize divider")
        let anchorBeforeResize = reader.sourceAnchorForTests
        let countBeforeResize = reader.documentCountForTests
        let latestBeforeResize = reader.homeReadings.max { ($0.lastOpenedAt ?? $0.updatedAt) < ($1.lastOpenedAt ?? $1.updatedAt) }?.id
        let resizes: [(CGFloat, CGFloat)] = [(60, 256), (1000, 340), (-1000, 180), (16, 196)]
        for (delta, expected) in resizes {
            try drag(divider, delta: delta, window: window)
            root.layoutSubtreeIfNeeded()
            try expect(abs(sidebar.bounds.width - expected) < 1, "native sidebar drag changes geometry and clamps at its intended limits")
            try expect(abs(reader.preferenceDefaults.double(forKey: "documentSidebarWidth") - expected) < 1, "sidebar drag persists only the isolated layout preference")
            try expect(reader.sourceAnchorForTests == anchorBeforeResize && window.representedURL?.standardizedFileURL == markdownURL.standardizedFileURL && reader.documentCountForTests == countBeforeResize, "sidebar resizing preserves the active source, reading anchor and tabs")
            try expect(reader.homeReadings.max { ($0.lastOpenedAt ?? $0.updatedAt) < ($1.lastOpenedAt ?? $1.updatedAt) }?.id == latestBeforeResize, "sidebar resizing never changes the last-reading selection")
        }
        window.setContentSize(NSSize(width: 860, height: 620)); root.layoutSubtreeIfNeeded()
        try drag(divider, delta: 1000, window: window); root.layoutSubtreeIfNeeded()
        try expect(sidebar.bounds.width <= 340 && root.bounds.width - frame(rail, root).width - sidebar.bounds.width >= 420, "narrow-window resizing reserves at least 420 points for the document")
        try drag(divider, delta: 196 - sidebar.bounds.width, window: window)
        window.setContentSize(NSSize(width: 1120, height: 760)); root.layoutSubtreeIfNeeded()
        reader.toggleSplitPreview(nil); root.layoutSubtreeIfNeeded()
        try expect(visibleButtons(tools).contains { $0.title == "关闭分屏" }, "split editing exposes its contextual exit")
        try expect(sourceView(window)?.isHiddenOrHasHiddenAncestor == false && readingView(window)?.isHiddenOrHasHiddenAncestor == false, "source and preview remain accessible in native split editing")
        try checkFooter(footer, root: root, editing: true)
        reader.toggleSplitPreview(nil); root.layoutSubtreeIfNeeded()
        try expect(visibleButtons(tools).contains { $0.title == "分屏编辑" }, "source view retains an explicit split command")
        reader.toggleReading(nil); root.layoutSubtreeIfNeeded()
        try checkFooter(footer, root: root, editing: false)

        reader.showFind(nil); root.layoutSubtreeIfNeeded()
        let search = try required(descendants(find).compactMap { $0 as? NSSearchField }.first, "search has a native input")
        let replacement = try required(descendants(find).compactMap { $0 as? NSTextField }.first { $0.accessibilityLabel() == "替换为" }, "replace has its own input")
        try expect(!find.isHiddenOrHasHiddenAncestor && replacement.isHiddenOrHasHiddenAncestor, "plain Find keeps replacement controls hidden")
        try expect(abs(frame(find, root).minX - frame(rail, root).maxX) <= 1 && abs(frame(find, root).maxX - root.bounds.maxX) <= 1, "find occupies the document area beside navigation")
        try expect(abs(frame(tabs, root).minY - frame(find, root).maxY) <= 1 && abs(frame(body, root).maxY - frame(find, root).minY) <= 1, "find sits between tabs and document workspace")
        try expect(app.sendAction(NSSelectorFromString("showReplace:"), to: reader, from: nil), "native Replace action dispatches")
        root.layoutSubtreeIfNeeded()
        try expect(!replacement.isHiddenOrHasHiddenAncestor && frame(replacement, root).maxY < frame(search, root).minY, "Replace reveals a distinct input row")
        let fieldEditor = try required(window.fieldEditor(true, for: search) as? NSTextView, "find uses the native field editor")
        _ = reader.control(search, textView: fieldEditor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
        root.layoutSubtreeIfNeeded()
        try expect(find.isHiddenOrHasHiddenAncestor || find.frame.height < 1, "Esc collapses the whole search panel")

        sidebarToggle.performClick(nil); root.layoutSubtreeIfNeeded()
        try expect(sidebar.isHiddenOrHasHiddenAncestor && !sidebarToggle.isHiddenOrHasHiddenAncestor, "collapsed sidebar retains its reopening control")
        sidebarToggle.performClick(nil); root.layoutSubtreeIfNeeded()
        try expect(!sidebar.isHiddenOrHasHiddenAncestor && abs(sidebar.frame.width - 196) < 1, "sidebar reopening restores its reserved width")
        let focus = try required(moreMenu.items.first { $0.action == #selector(ReaderWindow.toggleFocus(_:)) }, "More contains the actual focus command")
        try expect(app.sendAction(focus.action!, to: focus.target, from: focus), "focus dispatches through its native menu item")
        root.layoutSubtreeIfNeeded()
        try expect(rail.isHiddenOrHasHiddenAncestor && tabs.isHiddenOrHasHiddenAncestor && sidebar.isHiddenOrHasHiddenAncestor, "focus frees document space by hiding navigation, tabs and sidebar")
        try expect(!header.isHiddenOrHasHiddenAncestor && !tools.isHiddenOrHasHiddenAncestor, "focus keeps the document title and essential actions")
        let exitFocus = try required(visibleButtons(header).first { $0.title == "退出专注" }, "focus keeps a directly visible exit")
        exitFocus.performClick(nil); root.layoutSubtreeIfNeeded()
        try expect(!rail.isHiddenOrHasHiddenAncestor && !tabs.isHiddenOrHasHiddenAncestor && !sidebar.isHiddenOrHasHiddenAncestor, "focus exit restores all navigation")

        reader.openURLs([jsonURL])
        try wait("open JSON") { window.representedURL?.lastPathComponent == jsonURL.lastPathComponent }
        root.layoutSubtreeIfNeeded()
        try expect(visibleButtons(tools).contains { $0.title == "JSON 结构" } && !visibleButtons(tools).contains { $0.title == "分屏编辑" }, "JSON editing receives its actual structure controls")
        try expect(rgb((tools as! ColorView).color) == rgb(ReaderTheme(dark: true).editor), "structured toolbar uses the current editor surface")
        for size in [NSSize(width: 860, height: 520), NSSize(width: 860, height: 620), NSSize(width: 1180, height: 760)] {
            window.setContentSize(size); root.layoutSubtreeIfNeeded()
            try checkFooter(footer, root: root, editing: true)
            for button in visibleButtons(header) + visibleButtons(tools) {
                let rect = frame(button, root)
                try expect(rect.minX >= -1 && rect.maxX <= root.bounds.maxX + 1, "visible action fits the \(Int(size.width))-point viewport")
            }
            try expect(abs(frame(rail, root).width - 60) < 1, "document window keeps the shared navigation rail compact")
            try expect(abs(frame(tabs, root).minX - frame(rail, root).maxX) < 1 && abs(frame(tabs, root).maxX - root.bounds.maxX) < 1, "tab row follows the available document width")
        }
        try expect(rgb((sidebar as! ColorView).color) == "34363B", "classic dark sidebar keeps the shared graphite panel")
        reader.toggleTheme(nil); root.layoutSubtreeIfNeeded()
        try expect(rgb((sidebar as! ColorView).color) == "EFEAE2", "light sidebar keeps the shared light panel")

        try expect(try Data(contentsOf: markdownURL) == Data(markdown.utf8), "layout and navigation never rewrite Markdown")
        try expect(try Data(contentsOf: jsonURL) == Data(json.utf8), "layout and mode changes never rewrite JSON")
        try expect(reader.confirmQuit(), "clean isolated documents can persist without modal prompts")
        print("LayoutParityTests: \(checks) checks passed")
    }
    private static func drag(_ divider: ReaderSidebarDivider, delta: CGFloat, window: NSWindow) throws {
        let start = divider.convert(NSPoint(x: divider.bounds.midX, y: divider.bounds.midY), to: nil)
        func event(_ type: NSEvent.EventType, _ x: CGFloat) throws -> NSEvent {
            try required(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: start.y), modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1), "native sidebar pointer event exists")
        }
        divider.mouseDown(with: try event(.leftMouseDown, start.x))
        divider.mouseDragged(with: try event(.leftMouseDragged, start.x + delta))
        divider.mouseUp(with: try event(.leftMouseUp, start.x + delta))
    }

    private static func checkFooter(_ footer: NSView, root: NSView, editing: Bool) throws {
        let popups = descendants(footer).compactMap { $0 as? NSPopUpButton }.filter { !$0.isHiddenOrHasHiddenAncestor }.sorted { frame($0, root).minX < frame($1, root).minX }
        try expect(popups.count == (editing ? 3 : 0), "editing exposes format options while reading keeps a compact status footer")
        guard editing && popups.count == 3 else { return }
        try expect(popups.map { $0.accessibilityLabel() ?? "" } == ["文档语言", "保存编码", "文件换行方式"], "editing preserves language, codec and line-ending order")
        for (popup, width) in zip(popups, [108.0, 104.0, 142.0]) {
            let alignment = popup.alignmentRect(forFrame: popup.frame)
            try expect(abs(Double(alignment.width) - width) <= 1, "footer format option keeps its compact alignment width; frame=\(popup.frame), alignment=\(alignment)")
            let titleWidth = (popup.title as NSString).size(withAttributes: [.font: popup.font ?? NSFont.systemFont(ofSize: 11)]).width
            try expect((popup.cell?.titleRect(forBounds: popup.bounds).width ?? 0) >= ceil(titleWidth) - 1, "native footer title remains fully visible inside its bezel")
            let rect = frame(popup, root)
            try expect(rect.minX >= 0 && rect.maxX <= root.bounds.maxX + 1 && rect.minY >= -1 && rect.maxY <= root.bounds.maxY + 1, "footer format option remains inside the viewport")
        }
        try expect(frame(popups[0], root).maxX + 1 <= frame(popups[1], root).minX && frame(popups[1], root).maxX + 1 <= frame(popups[2], root).minX, "native footer bezels remain physically distinct")
        let aligned = popups.map { $0.alignmentRect(forFrame: $0.frame) }
        try expect(aligned[0].maxX + 11 <= aligned[1].minX && aligned[1].maxX + 11 <= aligned[2].minX, "footer preserves twelve-point spacing between alignment rectangles")
    }
    private static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    private static func visibleButtons(_ root: NSView) -> [NSButton] { descendants(root).compactMap { $0 as? NSButton }.filter { !($0 is NSPopUpButton) && !$0.isHiddenOrHasHiddenAncestor } }
    private static func frame(_ view: NSView, _ root: NSView) -> NSRect { view.convert(view.bounds, to: root) }
    private static func region(_ id: String, _ root: NSView) throws -> NSView { try required(descendants(root).first { $0.identifier?.rawValue == id }, "layout region \(id) exists") }
    private static func sourceView(_ window: NSWindow) -> NSTextView? { window.contentView.flatMap { descendants($0).compactMap { $0 as? NSTextView }.first { $0.accessibilityLabel() == "文本编辑区" } } }
    private static func readingView(_ window: NSWindow) -> NSTextView? { window.contentView.flatMap { descendants($0).compactMap { $0 as? NSTextView }.first { $0.accessibilityLabel() == "阅读区" } } }
    private static func rgb(_ value: NSColor) -> String {
        guard let c = value.usingColorSpace(.sRGB) else { return "invalid" }
        return String(format: "%02X%02X%02X", Int((c.redComponent * 255).rounded()), Int((c.greenComponent * 255).rounded()), Int((c.blueComponent * 255).rounded()))
    }
    private static func required<T>(_ value: T?, _ message: String) throws -> T { guard let value = value else { throw error(message) }; return value }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws { guard try value() else { throw error(message) }; checks += 1 }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 10)
        while !predicate() { guard Date() < deadline else { throw error("Timed out: " + description) }; _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02)) }
    }
    private static func error(_ message: String) -> NSError { NSError(domain: "LayoutParityTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
