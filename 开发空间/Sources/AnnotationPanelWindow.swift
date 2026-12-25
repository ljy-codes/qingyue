import AppKit

/// Native annotation browser and editor with keyword/tag/color filtering and
/// full ReaderTheme adaptation. Every mutation uses the existing local store;
/// changing a selection, filtering or closing the panel never writes source.
final class AnnotationPanelWindow: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    var jump: ((DocumentAnnotation) -> Void)?
    var onChange: (() -> Void)?

    private let store: AnnotationStore
    private let documentID: UUID?
    private let path: String?
    private var allItems: [DocumentAnnotation] = []
    private var items: [DocumentAnnotation] = []
    private var currentTheme: ReaderTheme?
    private let searchField = NSSearchField()
    private let colorFilter = NSPopUpButton()
    private let table = NSTableView()
    private let listScroll = NSScrollView()
    private let quote = NSTextView()
    private let note = NSTextView()
    private var quoteScroll: NSScrollView!
    private var noteScroll: NSScrollView!
    private let tags = NSTextField()
    private let color = NSPopUpButton()
    private let status = NSTextField(wrappingLabelWithString: "")
    private var labels: [NSTextField] = []
    private var saveButton: NSButton!
    private var deleteButton: NSButton!
    private var jumpButton: NSButton!

    init(store: AnnotationStore, documentID: UUID?, path: String?, theme: ReaderTheme? = nil) {
        self.store = store; self.documentID = documentID; self.path = path; self.currentTheme = theme
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 780, height: 706), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = (documentID == nil ? "全部摘录与批注" : "文档批注") + (path.map { " · " + URL(fileURLWithPath: $0).lastPathComponent } ?? "")
        panel.minSize = NSSize(width: 560, height: 670); panel.isReleasedWhenClosed = false
        super.init(window: panel)
        buildInterface()
        if let theme { applyTheme(theme) }
        reload()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func applyTheme(_ theme: ReaderTheme) {
        currentTheme = theme
        window?.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        window?.contentView?.wantsLayer = true
        window?.contentView?.layer?.backgroundColor = theme.window.cgColor
        table.backgroundColor = theme.editor
        listScroll.backgroundColor = theme.editor
        quote.backgroundColor = theme.editor; quote.textColor = theme.text
        note.backgroundColor = theme.editor; note.textColor = theme.text; note.insertionPointColor = theme.accent
        tags.backgroundColor = theme.editor; tags.textColor = theme.text
        searchField.backgroundColor = theme.editor; searchField.textColor = theme.text
        for label in labels { label.textColor = theme.muted }
        status.textColor = theme.muted
        table.reloadData()
    }

    func present(relativeTo parent: NSWindow?) {
        if let theme = currentTheme {
            window?.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        } else if let parent {
            window?.appearance = parent.appearance
        }
        if let parent {
            window?.setFrameOrigin(NSPoint(x: parent.frame.midX - 390, y: max(40, parent.frame.midY - 353)))
        } else { window?.center() }
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
    }

    /// Refresh after source-anchor repairs or another annotation editor changes.
    func reload() {
        allItems = documentID.map { store.forDocument(documentID: $0, path: path) }
            ?? store.items.sorted { $0.updatedAt > $1.updatedAt }
        applyFilters()
    }

    private func applyFilters() {
        let selected = selectedItem?.id
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let colorChoice = colorFilter.indexOfSelectedItem
        let targetColor: AnnotationColor? = (colorChoice > 0 && colorChoice - 1 < AnnotationColor.allCases.count)
            ? AnnotationColor.allCases[colorChoice - 1]
            : nil
        items = allItems.filter { item in
            if let targetColor, item.color != targetColor { return false }
            if !query.isEmpty {
                let haystack = [item.quote, item.note ?? "", item.tags.joined(separator: " "), item.path ?? ""].joined(separator: "\n")
                if !haystack.localizedCaseInsensitiveContains(query) { return false }
            }
            return true
        }
        table.reloadData()
        if let selected, let index = items.firstIndex(where: { $0.id == selected }) {
            table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        } else if !items.isEmpty {
            table.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        } else {
            table.deselectAll(nil)
        }
        updateSelection()
        if allItems.isEmpty {
            status.stringValue = "还没有批注。阅读时选择文字即可添加摘录。"
        } else if items.isEmpty {
            status.stringValue = "没有匹配的批注（共 \(allItems.count) 条） · 清空筛选可查看全部。"
        } else if items.count < allItems.count {
            status.stringValue = "筛选出 \(items.count) / \(allItems.count) 条批注 · 双击列表回到原文；修改后点击保存。"
        } else {
            status.stringValue = "共 \(items.count) 条批注 · 双击列表回到原文；修改后点击保存。"
        }
        status.textColor = currentTheme?.muted ?? .secondaryLabelColor
    }

    private func buildInterface() {
        guard let root = window?.contentView else { return }
        searchField.placeholderString = "搜索摘录、备注、标签或文件名"
        searchField.font = .systemFont(ofSize: 12)
        searchField.delegate = self
        searchField.setAccessibilityLabel("搜索批注")
        searchField.setAccessibilityIdentifier("AnnotationSearch")
        colorFilter.addItems(withTitles: ["全部颜色", "琥珀", "蓝色", "绿色", "玫瑰", "紫色"])
        colorFilter.target = self
        colorFilter.action = #selector(filterChanged(_:))
        colorFilter.setAccessibilityLabel("筛选批注颜色")
        colorFilter.setAccessibilityIdentifier("AnnotationColorFilter")
        let filterBar = NSStackView(views: [searchField, colorFilter])
        filterBar.orientation = .horizontal
        filterBar.spacing = 10
        colorFilter.widthAnchor.constraint(equalToConstant: 115).isActive = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("quote")); column.title = "摘录"; column.width = 500; column.minWidth = 250
        let anchor = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("anchor")); anchor.title = "位置状态"; anchor.width = 180; anchor.minWidth = 130
        table.addTableColumn(column); table.addTableColumn(anchor)
        table.dataSource = self; table.delegate = self; table.rowHeight = 44; table.allowsEmptySelection = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        table.target = self; table.doubleAction = #selector(doubleClickAnnotation(_:))
        table.setAccessibilityLabel("当前文档批注列表")
        listScroll.documentView = table; listScroll.hasVerticalScroller = true; listScroll.autohidesScrollers = true; listScroll.borderType = .bezelBorder
        quote.isEditable = false; quote.isSelectable = true; quote.isRichText = false; quote.font = .systemFont(ofSize: 13); quote.textContainerInset = NSSize(width: 8, height: 8); quote.setAccessibilityLabel("批注摘录原文")
        note.isEditable = true; note.isRichText = false; note.allowsUndo = true; note.font = .systemFont(ofSize: 13); note.textContainerInset = NSSize(width: 8, height: 8); note.setAccessibilityLabel("批注备注")
        note.isAutomaticQuoteSubstitutionEnabled = false; note.isAutomaticDashSubstitutionEnabled = false
        quoteScroll = textScroll(quote); noteScroll = textScroll(note)
        tags.placeholderString = "逗号分隔，最多 10 个标签"; tags.setAccessibilityLabel("批注标签")
        color.addItems(withTitles: ["琥珀", "蓝色", "绿色", "玫瑰", "紫色"]); color.setAccessibilityLabel("批注颜色")
        let quoteLabel = NSTextField(labelWithString: "摘录（只读）")
        let noteLabel = NSTextField(labelWithString: "备注")
        let tagsLabel = NSTextField(labelWithString: "标签")
        let colorLabel = NSTextField(labelWithString: "颜色")
        labels = [quoteLabel, noteLabel, tagsLabel, colorLabel]
        saveButton = NSButton(title: "保存批注", target: self, action: #selector(saveAnnotation(_:))); saveButton.keyEquivalent = "s"; saveButton.keyEquivalentModifierMask = .command
        deleteButton = NSButton(title: "删除批注", target: self, action: #selector(deleteAnnotation(_:)))
        jumpButton = NSButton(title: "回到原文", target: self, action: #selector(jumpToAnnotation(_:)))
        let actions = NSStackView(views: [jumpButton!, deleteButton!, saveButton!]); actions.orientation = .horizontal; actions.spacing = 8
        status.font = .systemFont(ofSize: 11); status.setAccessibilityLabel("批注操作状态")
        for view in [filterBar, listScroll, quoteLabel, quoteScroll!, noteLabel, noteScroll!, tagsLabel, tags, colorLabel, color, actions, status] {
            view.translatesAutoresizingMaskIntoConstraints = false; root.addSubview(view)
        }
        NSLayoutConstraint.activate([
            filterBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            filterBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            filterBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            filterBar.heightAnchor.constraint(equalToConstant: 28),
            listScroll.topAnchor.constraint(equalTo: filterBar.bottomAnchor, constant: 10), listScroll.leadingAnchor.constraint(equalTo: filterBar.leadingAnchor), listScroll.trailingAnchor.constraint(equalTo: filterBar.trailingAnchor), listScroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 150),
            quoteLabel.topAnchor.constraint(equalTo: listScroll.bottomAnchor, constant: 12), quoteLabel.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor),
            quoteScroll.topAnchor.constraint(equalTo: quoteLabel.bottomAnchor, constant: 5), quoteScroll.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor), quoteScroll.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor), quoteScroll.heightAnchor.constraint(equalToConstant: 84),
            noteLabel.topAnchor.constraint(equalTo: quoteScroll.bottomAnchor, constant: 10), noteLabel.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor),
            noteScroll.topAnchor.constraint(equalTo: noteLabel.bottomAnchor, constant: 5), noteScroll.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor), noteScroll.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor), noteScroll.heightAnchor.constraint(equalToConstant: 100),
            tagsLabel.topAnchor.constraint(equalTo: noteScroll.bottomAnchor, constant: 12), tagsLabel.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor),
            tags.leadingAnchor.constraint(equalTo: tagsLabel.trailingAnchor, constant: 8), tags.centerYAnchor.constraint(equalTo: tagsLabel.centerYAnchor), tags.trailingAnchor.constraint(equalTo: colorLabel.leadingAnchor, constant: -16),
            colorLabel.centerYAnchor.constraint(equalTo: tags.centerYAnchor), colorLabel.trailingAnchor.constraint(equalTo: color.leadingAnchor, constant: -8),
            color.centerYAnchor.constraint(equalTo: tags.centerYAnchor), color.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor), color.widthAnchor.constraint(equalToConstant: 115),
            actions.topAnchor.constraint(equalTo: tags.bottomAnchor, constant: 14), actions.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor), actions.heightAnchor.constraint(equalToConstant: 32),
            status.topAnchor.constraint(equalTo: actions.bottomAnchor, constant: 8), status.leadingAnchor.constraint(equalTo: listScroll.leadingAnchor), status.trailingAnchor.constraint(equalTo: listScroll.trailingAnchor), status.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -16), status.heightAnchor.constraint(greaterThanOrEqualToConstant: 30)
        ])
    }
    private func textScroll(_ view: NSTextView) -> NSScrollView {
        view.isVerticallyResizable = true; view.isHorizontallyResizable = false; view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView(); scroll.documentView = view; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.borderType = .bezelBorder
        return scroll
    }
    @objc private func filterChanged(_ sender: Any?) { applyFilters() }
    func controlTextDidChange(_ obj: Notification) {
        if obj.object as? NSSearchField === searchField { applyFilters() }
    }
    private var selectedItem: DocumentAnnotation? { items.indices.contains(table.selectedRow) ? items[table.selectedRow] : nil }
    private func updateSelection() {
        let selected = selectedItem
        quote.string = selected?.quote ?? ""; note.string = selected?.note ?? ""; tags.stringValue = selected?.tags.joined(separator: ", ") ?? ""
        note.undoManager?.removeAllActions()
        color.selectItem(at: AnnotationColor.allCases.firstIndex(of: selected?.color ?? .amber) ?? 0)
        note.isEditable = selected != nil; tags.isEnabled = selected != nil; color.isEnabled = selected != nil
        saveButton.isEnabled = selected != nil; deleteButton.isEnabled = selected != nil; jumpButton.isEnabled = selected != nil
    }
    func numberOfRows(in tableView: NSTableView) -> Int { items.count }
    func tableViewSelectionDidChange(_ notification: Notification) { updateSelection() }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard items.indices.contains(row) else { return nil }
        let item = items[row], anchor = tableColumn?.identifier.rawValue == "anchor"
        let dot: String
        switch item.color {
        case .amber: dot = "🟠 "
        case .blue: dot = "🔵 "
        case .green: dot = "🟢 "
        case .rose: dot = "🔴 "
        case .violet: dot = "🟣 "
        }
        let textValue: String
        if anchor {
            let tagText = item.tags.isEmpty ? "" : " · #" + item.tags.prefix(2).joined(separator: " #")
            textValue = item.anchorState.label + tagText
        } else {
            let baseQuote = item.quote.replacingOccurrences(of: "\n", with: " ")
            let rawNote = item.note ?? ""
            let notePreview = rawNote.isEmpty ? "" : " — " + rawNote.replacingOccurrences(of: "\n", with: " ")
            textValue = dot + baseQuote + notePreview
        }
        let field = NSTextField(labelWithString: textValue)
        field.lineBreakMode = .byTruncatingTail; field.font = .systemFont(ofSize: anchor ? 11 : 13)
        if let theme = currentTheme {
            field.textColor = anchor ? theme.muted : theme.text
        } else {
            field.textColor = anchor ? .secondaryLabelColor : .labelColor
        }
        field.toolTip = anchor ? "源位置 \(item.sourceStart)–\(item.sourceEnd)" : item.quote
        field.setAccessibilityLabel(field.stringValue)
        return field
    }
    @objc private func saveAnnotation(_ sender: Any?) {
        guard let item = selectedItem else { return }
        let labels = tags.stringValue.split(whereSeparator: { $0 == "," || $0 == "，" }).map(String.init)
        do {
            guard try store.update(id: item.id, note: note.string, tags: labels, color: AnnotationColor.allCases[color.indexOfSelectedItem]) else {
                reload(); showError("这条批注已被删除，请重新选择。"); return
            }
            let result = store.save()
            guard result.errors.isEmpty else { showError("批注尚未写入磁盘：" + result.errors.joined(separator: "；")); return }
            reload(); status.stringValue = "批注已保存到本机。"; onChange?()
        } catch { showError(error.localizedDescription) }
    }
    @objc private func deleteAnnotation(_ sender: Any?) {
        guard let item = selectedItem else { return }
        let confirm = NSAlert(); confirm.messageText = "删除这条批注？"; confirm.informativeText = "只删除本机批注，原文保持不变。"; confirm.addButton(withTitle: "删除"); confirm.addButton(withTitle: "取消")
        guard confirm.runModal() == .alertFirstButtonReturn else { return }
        _ = store.remove(id: item.id)
        let result = store.save()
        guard result.errors.isEmpty else { showError("批注删除尚未写入磁盘：" + result.errors.joined(separator: "；")); return }
        reload(); status.stringValue = "批注已删除，原文未改变。"; onChange?()
    }
    @objc private func jumpToAnnotation(_ sender: Any?) { if let selected = selectedItem { jump?(selected) } }
    @objc private func doubleClickAnnotation(_ sender: Any?) {
        guard table.clickedRow >= 0, items.indices.contains(table.clickedRow) else { return }
        table.selectRowIndexes(IndexSet(integer: table.clickedRow), byExtendingSelection: false)
        jump?(items[table.clickedRow])
    }
    private func showError(_ message: String) { status.stringValue = message; status.textColor = .systemRed }
}
