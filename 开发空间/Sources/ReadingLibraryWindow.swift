import AppKit

/// A persistent metadata browser. Merely selecting, filtering, or pinning rows
/// never activates a document or changes the last-reading selection.
final class ReadingLibraryWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate, NSWindowDelegate {
    var onOpenItem: ((ReadingListItem) -> Void)?
    var onOpenPath: ((String) -> Void)?
    var onOpenFile: (() -> Void)?
    var onChooseWorkspace: (() -> Void)?
    var onTogglePin: ((ReadingListItem) -> Void)?
    var onRelocateItem: ((ReadingListItem) -> Void)?
    var onRemoveItem: ((ReadingListItem) -> Void)?
    var onNavigate: ((String) -> Void)?
    var onRetrySave: (() -> Void)?
    private let root = ColorView()
    private let rail = ReaderNavigationRail()
    private let defaults: UserDefaults
    private var railWidth: NSLayoutConstraint!
    private var navigationToggle: ActionButton!
    private let search = NSSearchField()
    private let scopeControl = NSSegmentedControl(labels: ["最近阅读", "已固定", "工作区"], trackingMode: .selectOne, target: nil, action: nil)
    private let typeControl = NSPopUpButton()
    private let table = LibraryTableView()
    private let scroll = NSScrollView()
    private let status = NSTextField(wrappingLabelWithString: "")
    private let workspaceLabel = NSTextField(labelWithString: "未选择工作区")
    private let heading = NSTextField(labelWithString: "文件")
    private var openButton: ActionButton!
    private var pinButton: ActionButton!
    private var relocateButton: ActionButton!
    private var removeButton: ActionButton!
    private var retryButton: ActionButton!
    private var buttons: [ActionButton] = []
    private var snapshot = ReadingHomeSnapshot()
    private var workspaceRoot: URL?
    private var workspaceFiles: [LocalWorkspaceFile] = []
    private var workspaceLoading = false
    private var workspaceError: String?
    private var scanGeneration = 0
    private let scanQueue = DispatchQueue(label: "qingyue.library.scan", qos: .userInitiated)
    private var rows: [LibraryRow] = []
    private var savedSelection: [String: String] = [:]
    private var savedScroll: [String: NSPoint] = [:]
    private var renderedStateKey = "recent|all|"
    private(set) var scope = "recent"
    var visiblePaths: [String] { rows.map(\.path) }
    var query: String { search.stringValue }
    var selectedPath: String? { rows.indices.contains(table.selectedRow) ? rows[table.selectedRow].path : nil }
    var selectedType: String { typeControl.selectedItem?.representedObject as? String ?? "all" }
    private var stateKey: String { scope + "|" + selectedType + "|" + query }

    init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? ReaderDefaults.make()
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let visibleFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let available = NSWindow.contentRect(forFrameRect: visibleFrame, styleMask: style).size
        let window = LibraryApplicationWindow(contentRect: NSRect(x: 0, y: 0, width: min(1120, available.width), height: min(760, available.height)), styleMask: style, backing: .buffered, defer: false)
        window.title = "轻阅 · 文件"
        window.contentMinSize = NSSize(width: min(860, available.width), height: min(520, available.height))
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.commandAction = { [weak self] in self?.onNavigate?("quick") }
        buildInterface(); window.center()
        var frame = window.frame
        frame.size.width = min(frame.width, visibleFrame.width); frame.size.height = min(frame.height, visibleFrame.height)
        frame.origin.x = min(max(frame.origin.x, visibleFrame.minX), visibleFrame.maxX - frame.width)
        frame.origin.y = min(max(frame.origin.y, visibleFrame.minY), visibleFrame.maxY - frame.height)
        window.setFrame(frame, display: false)
        NotificationCenter.default.addObserver(self, selector: #selector(navigationVisibilityChanged), name: ReaderDefaults.navigationVisibilityDidChange, object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit { NotificationCenter.default.removeObserver(self) }

    func apply(snapshot: ReadingHomeSnapshot) {
        rememberPosition(); self.snapshot = snapshot
        reloadRows(); applyTheme()
    }
    override func showWindow(_ sender: Any?) { updateNavigationLayout(); super.showWindow(sender); window?.makeKeyAndOrderFront(nil) }
    @objc private func navigationVisibilityChanged() { updateNavigationLayout() }
    func windowDidResize(_ notification: Notification) { updateNavigationLayout() }
    private func setNavigationVisible(_ visible: Bool) { ReaderDefaults.setNavigationVisible(visible, in: defaults) }
    private func updateNavigationLayout() {
        guard railWidth != nil else { return }
        let visible = ReaderDefaults.navigationVisible(in: defaults)
        if !visible, let responder = window?.firstResponder as? NSView, responder.isDescendant(of: rail) {
            window?.makeFirstResponder(search)
        }
        let compact = root.bounds.width < 1100
        rail.isHidden = !visible; railWidth.constant = visible ? (compact ? 60 : 148) : 0
        rail.update(currentTitle: snapshot.currentTitle, selected: "files", compact: compact)
        navigationToggle.setAccessibilityLabel(visible ? "收起页面导航" : "显示页面导航")
        navigationToggle.toolTip = visible ? "收起页面导航" : "显示页面导航"
    }
    func setQuery(_ value: String) { rememberPosition(); search.stringValue = value; reloadRows() }
    func selectScope(_ value: String) {
        guard let index = ["recent", "pinned", "workspace"].firstIndex(of: value) else { return }
        rememberPosition(); scope = value; scopeControl.selectedSegment = index; reloadRows()
    }
    func selectType(_ value: String) {
        guard let item = typeControl.itemArray.first(where: { $0.representedObject as? String == value }) else { return }
        rememberPosition(); typeControl.select(item); reloadRows()
    }
    func selectPath(_ path: String) {
        guard let index = rows.firstIndex(where: { $0.path == path }) else { return }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false); table.scrollRowToVisible(index)
    }
    func setWorkspaceRoot(_ url: URL?) {
        let canonical = url?.standardizedFileURL
        guard canonical != workspaceRoot else { return }
        workspaceRoot = canonical; workspaceFiles = []; workspaceError = nil
        workspaceLabel.stringValue = canonical?.path ?? "选择工作区后可浏览本机文件夹中的文档"
        workspaceLabel.toolTip = canonical?.path
        refreshWorkspace()
    }
    func refreshWorkspace() {
        scanGeneration += 1
        let generation = scanGeneration
        guard let workspaceRoot else { workspaceLoading = false; reloadRows(); return }
        workspaceLoading = true; workspaceError = nil; reloadRows()
        scanQueue.async { [weak self] in
            let result = Result { try WorkspaceScanner.scan(root: workspaceRoot) }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.scanGeneration == generation else { return }
                self.rememberPosition(); self.workspaceLoading = false
                switch result { case .success(let files): self.workspaceFiles = files; self.workspaceError = nil
                case .failure(let error): self.workspaceFiles = []; self.workspaceError = error.localizedDescription }
                self.reloadRows()
            }
        }
    }
    func reportStatus(_ message: String) { status.stringValue = message; retryButton.isHidden = !message.contains("保存失败") && !message.contains("尚未写入") }

    private func buildInterface() {
        window?.contentView = root
        add(rail, to: root); rail.onAction = { [weak self] in self?.onNavigate?($0) }
        rail.onClose = { [weak self] in self?.setNavigationVisible(false) }
        let header = NSStackView(); header.orientation = .horizontal; header.alignment = .centerY; header.spacing = 12; add(header, to: root)
        navigationToggle = action("", symbol: "sidebar.leading", id: "LibraryNavigationToggle") { [weak self] in
            guard let self else { return }; self.setNavigationVisible(!ReaderDefaults.navigationVisible(in: self.defaults))
        }
        navigationToggle.widthAnchor.constraint(equalToConstant: 32).isActive = true
        header.addArrangedSubview(navigationToggle)
        heading.font = .systemFont(ofSize: 23, weight: .semibold); header.addArrangedSubview(heading)
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal); header.addArrangedSubview(gap)
        header.addArrangedSubview(action("选择工作区", symbol: "folder.badge.plus", id: "LibraryChooseWorkspace") { [weak self] in self?.onChooseWorkspace?() })
        header.addArrangedSubview(action("打开文件", symbol: "plus", id: "LibraryOpenFile") { [weak self] in self?.onOpenFile?() })
        let filters = NSStackView(); filters.orientation = .horizontal; filters.alignment = .centerY; filters.spacing = 12; add(filters, to: root)
        scopeControl.selectedSegment = 0; scopeControl.target = self; scopeControl.action = #selector(scopeChanged)
        identify(scopeControl, "LibraryScope"); filters.addArrangedSubview(scopeControl)
        search.placeholderString = "搜索书名、文件名或路径"; search.delegate = self; search.sendsSearchStringImmediately = true
        identify(search, "LibrarySearch"); search.setContentHuggingPriority(.defaultLow, for: .horizontal); search.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        search.widthAnchor.constraint(greaterThanOrEqualToConstant: 180).isActive = true; filters.addArrangedSubview(search)
        for (title, value) in [("所有类型", "all"), ("EPUB 电子书", "epub"), ("Markdown", "markdown"), ("JSON / YAML", "data"), ("纯文本", "text"), ("代码 / 配置", "code")] { typeControl.addItem(withTitle: title); typeControl.lastItem?.representedObject = value }
        typeControl.target = self; typeControl.action = #selector(typeChanged); identify(typeControl, "LibraryType"); filters.addArrangedSubview(typeControl)
        workspaceLabel.font = .systemFont(ofSize: 11); workspaceLabel.lineBreakMode = .byTruncatingMiddle
        workspaceLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        workspaceLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        add(workspaceLabel, to: root)
        table.delegate = self; table.dataSource = self; table.rowHeight = 60; table.intercellSpacing = NSSize(width: 12, height: 0)
        table.headerView = NSTableHeaderView(); table.usesAlternatingRowBackgroundColors = false; table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.allowsMultipleSelection = false; table.target = self; table.doubleAction = #selector(openSelected)
        table.onReturn = { [weak self] in self?.openSelected() }; identify(table, "LibraryTable")
        let name = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name")); name.title = "文档 / 路径"; name.width = 400; name.minWidth = 210; name.resizingMask = .autoresizingMask; table.addTableColumn(name)
        let type = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("type")); type.title = "类型"; type.width = 95; type.minWidth = 75; table.addTableColumn(type)
        let progress = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("progress")); progress.title = "阅读进度"; progress.width = 110; progress.minWidth = 90; table.addTableColumn(progress)
        scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.documentView = table; scroll.drawsBackground = false; add(scroll, to: root)
        let actions = NSStackView(); actions.orientation = .horizontal; actions.alignment = .centerY; actions.spacing = 8; add(actions, to: root)
        openButton = action("打开选中文档", symbol: "arrow.up.right", id: "LibraryOpenSelected") { [weak self] in self?.openSelected() }
        pinButton = action("固定", symbol: "pin", id: "LibraryPin") { [weak self] in guard let self, let item = self.selectedItem else { return }; self.onTogglePin?(item) }
        relocateButton = action("重新定位", id: "LibraryRelocate") { [weak self] in guard let self, let item = self.selectedItem else { return }; self.onRelocateItem?(item) }
        removeButton = action("移除记录", id: "LibraryRemove") { [weak self] in guard let self, let item = self.selectedItem else { return }; self.onRemoveItem?(item) }
        for button in [openButton!, pinButton!, relocateButton!, removeButton!] { actions.addArrangedSubview(button) }
        retryButton = action("重试保存", id: "LibraryRetry") { [weak self] in self?.onRetrySave?() }; retryButton.isHidden = true; actions.addArrangedSubview(retryButton)
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal); actions.addArrangedSubview(spacer)
        actions.addArrangedSubview(action("刷新", symbol: "arrow.clockwise", id: "LibraryRefresh") { [weak self] in self?.refreshWorkspace() })
        status.font = .systemFont(ofSize: 11); status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); status.maximumNumberOfLines = 2; status.lineBreakMode = .byTruncatingTail; identify(status, "LibraryStatus"); add(status, to: root)
        railWidth = rail.widthAnchor.constraint(equalToConstant: 148)
        NSLayoutConstraint.activate([
            rail.leadingAnchor.constraint(equalTo: root.leadingAnchor), rail.topAnchor.constraint(equalTo: root.topAnchor), rail.bottomAnchor.constraint(equalTo: root.bottomAnchor), railWidth,
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 22), header.leadingAnchor.constraint(equalTo: rail.trailingAnchor, constant: 28), header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -28), header.heightAnchor.constraint(equalToConstant: 40),
            filters.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 22), filters.leadingAnchor.constraint(equalTo: header.leadingAnchor), filters.trailingAnchor.constraint(equalTo: header.trailingAnchor), filters.heightAnchor.constraint(equalToConstant: 30),
            workspaceLabel.topAnchor.constraint(equalTo: filters.bottomAnchor, constant: 12), workspaceLabel.leadingAnchor.constraint(equalTo: filters.leadingAnchor), workspaceLabel.trailingAnchor.constraint(equalTo: filters.trailingAnchor), workspaceLabel.heightAnchor.constraint(equalToConstant: 18),
            scroll.topAnchor.constraint(equalTo: workspaceLabel.bottomAnchor, constant: 12), scroll.leadingAnchor.constraint(equalTo: header.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: header.trailingAnchor), scroll.bottomAnchor.constraint(equalTo: actions.topAnchor, constant: -14),
            actions.leadingAnchor.constraint(equalTo: header.leadingAnchor), actions.trailingAnchor.constraint(equalTo: header.trailingAnchor), actions.bottomAnchor.constraint(equalTo: status.topAnchor, constant: -10),
            status.leadingAnchor.constraint(equalTo: header.leadingAnchor), status.trailingAnchor.constraint(equalTo: header.trailingAnchor), status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20), status.heightAnchor.constraint(greaterThanOrEqualToConstant: 16)
        ])
        reloadRows(); applyTheme()
    }
    private var selectedItem: ReadingListItem? { guard let path = selectedPath else { return nil }; return snapshot.items.first { $0.path == path } }
    private func rememberPosition() { if let selectedPath { savedSelection[renderedStateKey] = selectedPath }; savedScroll[renderedStateKey] = scroll.contentView.bounds.origin }
    private func reloadRows() {
        rememberPosition()
        renderedStateKey = stateKey
        let readings = snapshot.items.sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
        let byPath = Dictionary(readings.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        if scope == "workspace" { rows = workspaceFiles.map { LibraryRow(path: $0.path, item: byPath[$0.path]) } }
        else { rows = readings.filter { scope != "pinned" || $0.pinned }.map { LibraryRow(path: $0.path, item: $0) } }
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        rows = rows.filter { row in
            if !term.isEmpty && (row.path + " " + (snapshot.documents[row.path]?.title ?? "")).range(of: term, options: [.caseInsensitive, .diacriticInsensitive]) == nil { return false }
            let ext = URL(fileURLWithPath: row.path).pathExtension.lowercased()
            switch selectedType {
            case "epub": return ext == "epub"
            case "markdown": return ["md", "markdown"].contains(ext)
            case "data": return ["json", "jsonc", "yaml", "yml"].contains(ext)
            case "text": return ["txt", "log", "csv"].contains(ext)
            case "code": return !["epub", "md", "markdown", "json", "jsonc", "yaml", "yml", "txt", "log", "csv"].contains(ext)
            default: return true
            }
        }
        table.reloadData()
        if let path = savedSelection[stateKey], let index = rows.firstIndex(where: { $0.path == path }) { table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false) }
        else { table.deselectAll(nil) }
        scroll.contentView.scroll(to: savedScroll[stateKey] ?? .zero); scroll.reflectScrolledClipView(scroll.contentView)
        workspaceLabel.isHidden = scope != "workspace"
        status.stringValue = snapshot.warnings.first ?? (scope == "workspace" && workspaceLoading ? "正在扫描工作区…" : workspaceError ?? (rows.isEmpty ? (scope == "workspace" && workspaceRoot == nil ? "选择一个工作区，浏览其中的 EPUB、文本、Markdown 与配置文件。" : "没有匹配的文档。") : "\(rows.count) 份文档 · 选择后按回车或双击打开"))
        retryButton?.isHidden = !snapshot.warnings.contains { $0.contains("保存失败") || $0.contains("尚未写入") }
        updateActions()
    }
    private func updateActions() {
        let path = selectedPath, item = selectedItem
        let missing = path.map { !isReadable($0) } ?? false
        openButton?.isEnabled = path != nil && !missing
        pinButton?.isEnabled = item != nil; pinButton?.title = item?.pinned == true ? "取消固定" : "固定"
        relocateButton?.isHidden = item == nil || !missing; removeButton?.isHidden = item == nil
    }
    private func isReadable(_ path: String) -> Bool { guard !snapshot.unavailablePaths.contains(path) else { return false }; var directory: ObjCBool = false; return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue && FileManager.default.isReadableFile(atPath: path) }
    @objc private func openSelected() {
        guard let path = selectedPath else { return }
        guard isReadable(path) else { status.stringValue = "文件不存在或无法读取。请重新定位文件，或仅移除阅读记录。"; return }
        if let item = selectedItem { onOpenItem?(item) } else { onOpenPath?(path) }
    }
    @objc private func scopeChanged() { selectScope(["recent", "pinned", "workspace"][max(0, scopeControl.selectedSegment)]) }
    @objc private func typeChanged() { reloadRows() }
    func controlTextDidChange(_ obj: Notification) { reloadRows() }
    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }
    func tableViewSelectionDidChange(_ notification: Notification) { if let selectedPath { savedSelection[stateKey] = selectedPath }; updateActions() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard rows.indices.contains(row), let key = tableColumn?.identifier.rawValue else { return nil }
        let value = rows[row], theme = snapshot.theme
        if key == "name" {
            let cell = NSTableCellView(); let title = NSTextField(labelWithString: snapshot.documents[value.path]?.title ?? URL(fileURLWithPath: value.path).lastPathComponent)
            title.font = .systemFont(ofSize: 12, weight: .medium); title.textColor = theme.text; title.lineBreakMode = .byTruncatingMiddle; title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let path = NSTextField(labelWithString: value.path); path.font = .systemFont(ofSize: 10); path.textColor = theme.muted.readerEnsureContrast(against: theme.editor, target: 4.5); path.lineBreakMode = .byTruncatingMiddle; path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            let symbol = value.item?.pinned == true ? "pin.fill" : "doc.text"
            let icon = NSImageView(image: NSImage(systemSymbolName: symbol, accessibilityDescription: value.item?.pinned == true ? "已固定" : "文档")!)
            icon.contentTintColor = theme.muted.readerEnsureContrast(against: theme.editor, target: 4.5)
            add(icon, to: cell); add(title, to: cell); add(path, to: cell)
            NSLayoutConstraint.activate([icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 6), icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor), icon.widthAnchor.constraint(equalToConstant: 14), icon.heightAnchor.constraint(equalToConstant: 16), title.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8), title.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -6), title.topAnchor.constraint(equalTo: cell.topAnchor, constant: 10), path.leadingAnchor.constraint(equalTo: title.leadingAnchor), path.trailingAnchor.constraint(equalTo: title.trailingAnchor), path.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 5)])
            cell.textField = title; cell.toolTip = value.path; cell.setAccessibilityLabel(title.stringValue + ", " + value.path); return cell
        }
        let text = NSTextField(labelWithString: key == "type" ? URL(fileURLWithPath: value.path).pathExtension.uppercased() : (value.item.map { "\(Int(($0.progress * 100).rounded()))%" } ?? "未阅读"))
        text.font = .systemFont(ofSize: 11); text.textColor = theme.muted.readerEnsureContrast(against: theme.editor, target: 4.5)
        return text
    }
    private func applyTheme() {
        let theme = snapshot.theme; window?.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua); root.color = theme.window
        heading.textColor = theme.text; workspaceLabel.textColor = theme.muted; status.textColor = theme.muted
        table.backgroundColor = theme.editor; table.gridColor = theme.border
        for button in buttons { button.fill = theme.panel; button.ink = theme.text; button.hoverFill = theme.hover; button.borderColor = theme.border; button.cornerRadius = 7 }
        openButton?.fill = theme.accent; openButton?.ink = theme.accentForeground
        rail.apply(theme: theme); updateNavigationLayout()
    }
    private func action(_ title: String, symbol: String? = nil, id: String, _ handler: @escaping () -> Void) -> ActionButton { let button = ActionButton(title, symbol: symbol, action: handler); button.font = .systemFont(ofSize: 12); identify(button, id); buttons.append(button); return button }
    private func add(_ view: NSView, to parent: NSView) { view.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(view) }
    private func identify(_ view: NSView, _ id: String) { view.identifier = NSUserInterfaceItemIdentifier(id); view.setAccessibilityIdentifier(id) }
}
private struct LibraryRow { let path: String; let item: ReadingListItem? }
private final class LibraryTableView: NSTableView {
    var onReturn: (() -> Void)?
    override func keyDown(with event: NSEvent) { if event.keyCode == 36 || event.keyCode == 76 { onReturn?() } else { super.keyDown(with: event) } }
}
private final class LibraryApplicationWindow: NSWindow {
    var commandAction: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool { if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command), event.charactersIgnoringModifiers?.lowercased() == "k" { commandAction?(); return true }; return super.performKeyEquivalent(with: event) }
}
