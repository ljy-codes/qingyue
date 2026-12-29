import AppKit

/// The same isolated defaults domain as the document/session owns these rules.
enum ReaderFormattingSettings {
    static let key = "formattingOptions"
    static func load(from defaults: UserDefaults) -> TextFormatting.Options {
        let values = defaults.dictionary(forKey: key) ?? [:]
        var options = TextFormatting.Options()
        options.outline = values["outline"] as? Bool ?? true
        options.outlineWidth = 2
        options.headingGap = values["headingGap"] as? Bool ?? true
        options.renumber = values["renumber"] as? Bool ?? false
        options.continueNumbers = values["continueNumbers"] as? Bool ?? true
        options.outlineWritingMode = values["outlineWritingMode"] as? Bool ?? false
        options.trimTrailingWhitespace = values["trimTrailingWhitespace"] as? Bool ?? true
        options.collapseBlankLines = values["collapseBlankLines"] as? Bool ?? true
        options.expandLeadingTabs = values["expandLeadingTabs"] as? Bool ?? true
        options.indentParagraphs = values["indentParagraphs"] as? Bool ?? false
        options.joinWrappedLines = values["joinWrappedLines"] as? Bool ?? false
        options.indentWidth = (values["indentWidth"] as? Int) == 4 ? 4 : 2
        options.compactArrays = values["compactArrays"] as? Bool ?? false
        options.appendFinalNewline = values["appendFinalNewline"] as? Bool ?? false
        return options
    }
    static func save(_ options: TextFormatting.Options, to defaults: UserDefaults) {
        let values: [String: Any] = ["trimTrailingWhitespace": options.trimTrailingWhitespace,
                      "outline": options.outline, "outlineWidth": 2,
                      "headingGap": options.headingGap,
                      "renumber": options.renumber, "continueNumbers": options.continueNumbers,
                      "outlineWritingMode": options.outlineWritingMode,
                      "collapseBlankLines": options.collapseBlankLines,
                      "expandLeadingTabs": options.expandLeadingTabs,
                      "indentParagraphs": options.indentParagraphs,
                      "joinWrappedLines": options.joinWrappedLines,
                      "indentWidth": options.indentWidth,
                      "compactArrays": options.compactArrays,
                      "appendFinalNewline": options.appendFinalNewline]
        defaults.set(values, forKey: key)
    }
}

final class FormattingCancellation {
    private let lock = NSLock()
    private var value = false
    func cancel() { lock.lock(); value = true; lock.unlock() }
    var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return value }
}

/// A single toolbar item keeps the command, discoverable key, and menu together.
final class FormattingToolbarGroup: NSView {
    let command: ActionButton
    let optionsButton: WindowsPopupButton
    private let shortcut = NSTextField(labelWithString: "⌘⌥F")
    var compact = false { didSet { shortcut.isHidden = compact; invalidateIntrinsicContentSize(); needsLayout = true } }
    init(command: ActionButton, menu: WindowsPopupButton) {
        self.command = command; self.optionsButton = menu
        super.init(frame: .zero)
        identifier = NSUserInterfaceItemIdentifier("ReaderFormatGroup")
        command.controlHeight = 32
        shortcut.font = .monospacedSystemFont(ofSize: 11, weight: .medium)
        shortcut.setAccessibilityLabel("快捷键 Command Option F")
        for view in [command, shortcut, optionsButton] { view.translatesAutoresizingMaskIntoConstraints = true; addSubview(view) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    func apply(theme: ReaderTheme) {
        command.fill = theme.selection
        command.ink = theme.accentText.readerEnsureContrast(against: theme.selection, target: 4.5)
        command.hoverFill = theme.hover
        // One foreground must remain legible on both button states.
        command.ink = command.ink.readerEnsureContrast(against: theme.hover, target: 4.5)
        command.borderColor = theme.accent.readerEnsureContrast(against: theme.selection, target: 3)
        shortcut.textColor = theme.muted.readerEnsureContrast(against: theme.panel, target: 4.5)
        optionsButton.applyTheme(theme)
    }
    override var intrinsicContentSize: NSSize {
        NSSize(width: command.intrinsicContentSize.width + 34 + (compact ? 0 : shortcut.intrinsicContentSize.width + 8), height: 32)
    }
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let keyWidth = compact ? 0 : shortcut.intrinsicContentSize.width + 8
        let menuWidth: CGFloat = 30
        let commandWidth = max(50, bounds.width - keyWidth - menuWidth - 4)
        command.frame = NSRect(x: 0, y: 0, width: commandWidth, height: 32)
        shortcut.frame = NSRect(x: commandWidth + 6, y: 8, width: max(0, keyWidth - 8), height: 18)
        optionsButton.frame = NSRect(x: bounds.width - menuWidth, y: 0, width: menuWidth, height: 32)
    }
}

private final class FormattingPanel: NSPanel {
    var cancelAction: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { cancelAction?() }
}

class FormattingPanelController: NSWindowController, NSWindowDelegate {
    let content = ColorView()
    let column = NSStackView()
    let theme: ReaderTheme
    private var accepted = false
    init(title: String, size: NSSize, theme: ReaderTheme) {
        self.theme = theme
        let panel = FormattingPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = title; panel.isReleasedWhenClosed = false
        super.init(window: panel)
        panel.delegate = self; panel.contentView = content
        panel.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        panel.cancelAction = { [weak self] in self?.finish(false) }
        content.color = theme.panel
        column.orientation = .vertical; column.alignment = .leading; column.spacing = 12
        column.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 18),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    func label(_ value: String, size: CGFloat = 12, muted: Bool = false) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: value)
        label.font = .systemFont(ofSize: size); label.textColor = muted ? theme.muted : theme.text
        label.setContentCompressionResistancePriority(.required, for: .vertical)
        return label
    }
    func add(_ view: NSView, fullWidth: Bool = true) {
        view.translatesAutoresizingMaskIntoConstraints = false
        column.addArrangedSubview(view)
        if fullWidth { view.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true }
    }
    func footer(acceptTitle: String) {
        let row = NSStackView(); row.orientation = .horizontal; row.spacing = 10; row.alignment = .centerY
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let cancel = ActionButton("取消") { [weak self] in self?.finish(false) }
        cancel.identifier = NSUserInterfaceItemIdentifier("FormattingCancel"); cancel.setAccessibilityIdentifier("FormattingCancel")
        let accept = ActionButton(acceptTitle) { [weak self] in self?.finish(true) }
        accept.identifier = NSUserInterfaceItemIdentifier("FormattingApply"); accept.setAccessibilityIdentifier("FormattingApply")
        for button in [cancel, accept] {
            button.fill = button === accept ? theme.accent : theme.button
            button.ink = button === accept ? theme.accentForeground : theme.text
            button.hoverFill = button.fill; button.borderColor = theme.border
        }
        [spacer, cancel, accept].forEach { row.addArrangedSubview($0) }
        add(row)
    }
    func run(relativeTo parent: NSWindow?) -> Bool {
        guard let panel = window else { return false }
        accepted = false
        if let parent {
            panel.setFrameOrigin(NSPoint(x: parent.frame.midX - panel.frame.width / 2, y: parent.frame.midY - panel.frame.height / 2))
            if let screen = parent.screen {
                var frame = panel.frame; let usable = screen.visibleFrame
                frame.origin.x = min(max(frame.minX, usable.minX), max(usable.minX, usable.maxX - frame.width))
                frame.origin.y = min(max(frame.minY, usable.minY), max(usable.minY, usable.maxY - frame.height))
                panel.setFrame(frame, display: false)
            }
            parent.addChildWindow(panel, ordered: .above)
        } else { panel.center() }
        panel.makeKeyAndOrderFront(nil)
        NSApp.runModal(for: panel)
        parent?.removeChildWindow(panel); panel.orderOut(nil)
        return accepted
    }
    private func finish(_ apply: Bool) { accepted = apply; NSApp.stopModal() }
    func windowShouldClose(_ sender: NSWindow) -> Bool { finish(false); return false }
}

final class TableSizePanel: FormattingPanelController {
    private let rows = NSPopUpButton(), columns = NSPopUpButton()
    private var cells: [NSButton] = []
    init(theme: ReaderTheme) {
        super.init(title: "插入表格", size: NSSize(width: 320, height: 304), theme: theme)
        content.setAccessibilityIdentifier("TableSizePicker")
        let controls = NSStackView()
        for (name, popup) in [("列", columns), ("行（含表头）", rows)] {
            popup.addItems(withTitles: (1...32).map(String.init)); popup.selectItem(at: 2)
            popup.target = self; popup.action = #selector(refreshGrid)
            popup.setAccessibilityLabel(name)
            controls.addArrangedSubview(popup); controls.addArrangedSubview(label(name))
        }
        add(controls)
        column.spacing = 5
        for r in 0..<6 {
            let line = NSStackView(); line.spacing = 4; line.distribution = .fillEqually
            for c in 0..<8 {
                let cell = NSButton(title: "", target: self, action: #selector(pick(_:)))
                cell.isBordered = false; cell.wantsLayer = true; cell.layer?.cornerRadius = 3
                cell.heightAnchor.constraint(equalToConstant: 23).isActive = true
                cell.setAccessibilityLabel("\(c + 1) 列，\(r + 1) 行"); cell.tag = cells.count
                cells.append(cell); line.addArrangedSubview(cell)
            }
            add(line)
        }
        add(NSView()); footer(acceptTitle: "插入"); refreshGrid()
        window?.contentMinSize = NSSize(width: 320, height: 290)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func pick(_ cell: NSButton) {
        rows.selectItem(at: cell.tag / 8); columns.selectItem(at: cell.tag % 8); refreshGrid()
    }
    @objc private func refreshGrid() {
        for cell in cells {
            let selected = cell.tag / 8 <= rows.indexOfSelectedItem && cell.tag % 8 <= columns.indexOfSelectedItem
            cell.layer?.backgroundColor = (selected ? theme.accent : theme.border).cgColor
        }
    }
    var template: String {
        let count = columns.indexOfSelectedItem + 1
        func row(_ cells: [String]) -> String { "| " + cells.joined(separator: " | ") + " |" }
        return MarkdownTableEditing.alignedTableText(rows: [
            (1...count).map { "表头\($0)" }
        ] + Array(repeating: Array(repeating: "", count: count), count: rows.indexOfSelectedItem))
    }
}

final class GridTableEditorController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate, NSTextFieldDelegate {
    private let tableView = NSTableView()
    private let scroll = NSScrollView()
    private var values: [[String]]
    private let theme: ReaderTheme
    private let onApply: ([[String]]) -> Void

    init(rows: [[String]], theme: ReaderTheme, onApply: @escaping ([[String]]) -> Void) {
        let width = max(1, rows.map(\.count).max() ?? 1)
        let normalized = rows.isEmpty ? [Array(repeating: "", count: width)] : rows.map { row in
            row.count >= width ? Array(row.prefix(width)) : row + Array(repeating: "", count: width - row.count)
        }
        self.values = normalized; self.theme = theme; self.onApply = onApply
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 420), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        window.title = "网格编辑表格"; window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        window.minSize = NSSize(width: 480, height: 280)
        super.init(window: window)
        build()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func build() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true; content.layer?.backgroundColor = theme.window.cgColor
        let hint = NSTextField(labelWithString: "第 1 行为表头；第二行 --- 是 Markdown 必需的分隔行，预览中不显示。回车插入新行，Shift+Enter 在单元格内换行；点击“应用表格”写回源码（⌘Z 可撤销）。")
        hint.font = .systemFont(ofSize: 12); hint.textColor = theme.muted; hint.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(hint)
        tableView.dataSource = self; tableView.delegate = self; tableView.usesAlternatingRowBackgroundColors = true
        tableView.gridStyleMask = [.solidHorizontalGridLineMask, .solidVerticalGridLineMask]
        tableView.gridColor = theme.border; tableView.rowHeight = 30; tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.backgroundColor = theme.editor
        tableView.setAccessibilityIdentifier("GridTableEditor")
        scroll.documentView = tableView; scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.borderType = .bezelBorder
        scroll.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(scroll)
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelEdit)); cancel.bezelStyle = .rounded; cancel.keyEquivalent = "\u{1b}"
        let apply = NSButton(title: "应用表格", target: self, action: #selector(applyEdit)); apply.bezelStyle = .rounded; apply.keyEquivalent = "\r"
        let addRow = NSButton(title: "＋ 行", target: self, action: #selector(addRow)); addRow.bezelStyle = .rounded
        let addColumn = NSButton(title: "＋ 列", target: self, action: #selector(addColumn)); addColumn.bezelStyle = .rounded
        let removeRow = NSButton(title: "− 行", target: self, action: #selector(removeRow)); removeRow.bezelStyle = .rounded
        let removeColumn = NSButton(title: "− 列", target: self, action: #selector(removeColumn)); removeColumn.bezelStyle = .rounded
        let bar = NSStackView(views: [addRow, addColumn, removeRow, removeColumn, NSView(), cancel, apply]); bar.orientation = .horizontal; bar.spacing = 8; bar.translatesAutoresizingMaskIntoConstraints = false; content.addSubview(bar)
        NSLayoutConstraint.activate([
            hint.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            hint.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            hint.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            scroll.topAnchor.constraint(equalTo: hint.bottomAnchor, constant: 8),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -12),
            bar.leadingAnchor.constraint(equalTo: scroll.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: scroll.trailingAnchor),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            bar.heightAnchor.constraint(equalToConstant: 32)
        ])
        reloadColumns(); window?.center()
    }
    private func commitActiveEditor() {
        if let field = window?.firstResponder as? NSTextView, let delegateField = field.delegate as? NSTextField {
            let point = delegateField.convert(NSPoint(x: 4, y: 4), to: tableView)
            let row = tableView.row(at: point), column = tableView.column(at: point)
            if row >= 0, row < values.count, column >= 0 {
                while values[row].count <= column { values[row].append("") }
                values[row][column] = field.string
            }
        }
        window?.makeFirstResponder(tableView)
    }
    private func reloadColumns() {
        tableView.tableColumns.forEach { tableView.removeTableColumn($0) }
        let count = max(1, values.map(\.count).max() ?? 1)
        for column in 0..<count {
            let c = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("grid-column-\(column)"))
            c.title = "列 \(column + 1)"; c.width = 160; c.minWidth = 80; tableView.addTableColumn(c)
        }
        tableView.reloadData()
    }
    func numberOfRows(in tableView: NSTableView) -> Int { values.count }
    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        guard let id = tableColumn?.identifier.rawValue.split(separator: "-").last, let column = Int(id), values.indices.contains(row) else { return "" }
        return values[row].indices.contains(column) ? values[row][column] : ""
    }
    func tableView(_ tableView: NSTableView, setObjectValue object: Any?, for tableColumn: NSTableColumn?, row: Int) {
        guard let id = tableColumn?.identifier.rawValue.split(separator: "-").last, let column = Int(id), values.indices.contains(row) else { return }
        while values[row].count <= column { values[row].append("") }
        values[row][column] = object as? String ?? ""
    }
    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = NSTextField()
        cell.isBordered = false; cell.drawsBackground = row == 0
        cell.backgroundColor = row == 0 ? theme.accent.withAlphaComponent(0.14) : .clear
        cell.isEditable = true; cell.isSelectable = true
        cell.font = .systemFont(ofSize: 13.5, weight: row == 0 ? .semibold : .regular)
        cell.textColor = theme.text; cell.lineBreakMode = .byTruncatingTail
        cell.delegate = self
        cell.stringValue = self.tableView(tableView, objectValueFor: tableColumn, row: row) as? String ?? ""
        return cell
    }
    func controlTextDidEndEditing(_ notification: Notification) {
        guard let field = notification.object as? NSTextField else { return }
        let point = field.convert(NSPoint(x: 4, y: 4), to: tableView)
        let row = tableView.row(at: point), column = tableView.column(at: point)
        guard row >= 0, row < values.count, column >= 0 else { return }
        while values[row].count <= column { values[row].append("") }
        values[row][column] = field.stringValue
    }
    @objc private func addRow() {
        commitActiveEditor()
        let count = max(1, values.map(\.count).max() ?? 1)
        let insertAt = tableView.selectedRow >= 0 ? min(values.count, tableView.selectedRow + 1) : values.count
        values.insert(Array(repeating: "", count: count), at: insertAt)
        tableView.reloadData()
    }
    @objc private func addColumn() {
        commitActiveEditor()
        guard (values.map(\.count).max() ?? 0) < 32 else { return }
        for index in values.indices { values[index].append("") }
        reloadColumns()
    }
    @objc private func removeRow() {
        commitActiveEditor()
        guard values.count > 2 else { return }
        let target = tableView.selectedRow > 0 && tableView.selectedRow < values.count ? tableView.selectedRow : values.count - 1
        values.remove(at: target)
        tableView.reloadData()
    }
    @objc private func removeColumn() {
        commitActiveEditor()
        guard (values.map(\.count).max() ?? 0) > 1 else { return }
        for index in values.indices where !values[index].isEmpty { values[index].removeLast() }
        reloadColumns()
    }
    @objc private func cancelEdit() { window?.close() }
    @objc private func applyEdit() { commitActiveEditor(); onApply(values); window?.close() }
}

final class FormattingOptionsController: FormattingPanelController {
    private var checks: [String: NSButton] = [:]
    private let indent = NSPopUpButton()
    private let initial: TextFormatting.Options
    init(kind: String, options: TextFormatting.Options, theme: ReaderTheme) {
        initial = options
        let plain = ["plain", "txt"].contains(kind), json = ["json", "jsonc"].contains(kind)
        super.init(title: "格式化选项", size: NSSize(width: 570, height: plain ? 400 : 310), theme: theme)
        content.setAccessibilityIdentifier("FormattingOptions")
        add(label("格式化选项", size: 18))
        add(label("选项在下次点击格式化时使用；不会自动改动或保存文档。", muted: true))
        if plain {
            column.spacing = 6
            check("outline", "整理多级数字标题", options.outline)
            check("headingGap", "一级标题前留空行", options.headingGap)
            check("renumber", "整理标题时重新编号（先预览）", options.renumber)
            check("continueNumbers", "回车续号，Tab 调整标题层级（按上下文自动判断）", options.continueNumbers)
            check("outlineWritingMode", "大纲写作模式（单行一级标题直接回车续号）", options.outlineWritingMode)
            check("trimTrailingWhitespace", "清理行尾空格与 Tab", options.trimTrailingWhitespace)
            check("collapseBlankLines", "连续空行合并为一行", options.collapseBlankLines)
            check("expandLeadingTabs", "行首 Tab 按两列制表位转为空格", options.expandLeadingTabs)
            check("indentParagraphs", "文章段首缩进两个全角空格（先预览）", options.indentParagraphs)
            check("joinWrappedLines", "合并复制产生的断行（先预览）", options.joinWrappedLines)
            add(label("断行合并保留连字符；空行、章节、列表、缩进或列对齐内容作为边界。诗歌和日志建议关闭。", muted: true))
        } else if json {
            let row = NSStackView(); row.orientation = .horizontal; row.spacing = 12
            row.addArrangedSubview(label("缩进"))
            indent.addItems(withTitles: ["2 个空格", "4 个空格"]); indent.selectItem(at: options.indentWidth == 4 ? 1 : 0)
            indent.setAccessibilityIdentifier("FormattingIndentWidth"); row.addArrangedSubview(indent); add(row)
            check("compactArrays", "紧凑排列短数组", options.compactArrays)
        } else {
            add(label(kind == "markdown" ? "按 Markdown 区块整理；代码、硬换行和复杂扩展语法保留。" : "保留当前类型的安全整理规则。", muted: true))
        }
        check("appendFinalNewline", "补齐末尾换行（关闭时保留原状态）", options.appendFinalNewline)
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .vertical); add(spacer)
        footer(acceptTitle: "保存选项")
        window?.contentMinSize = NSSize(width: 510, height: plain ? 400 : 310)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    private func check(_ key: String, _ title: String, _ selected: Bool) {
        let button = NSButton(checkboxWithTitle: title, target: nil, action: nil)
        button.state = selected ? .on : .off; button.contentTintColor = theme.accent
        button.attributedTitle = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: 13),
            .foregroundColor: theme.text
        ])
        button.setAccessibilityIdentifier("FormattingOption-" + key); checks[key] = button; add(button)
    }
    var options: TextFormatting.Options {
        var value = initial
        if let control = checks["outline"] {
            value.outline = control.state == .on
            value.outlineWidth = 2
            value.headingGap = checks["headingGap"]?.state == .on
            value.renumber = checks["renumber"]?.state == .on
            value.continueNumbers = checks["continueNumbers"]?.state == .on
            value.outlineWritingMode = checks["outlineWritingMode"]?.state == .on
        }
        if let control = checks["trimTrailingWhitespace"] { value.trimTrailingWhitespace = control.state == .on }
        if let control = checks["collapseBlankLines"] { value.collapseBlankLines = control.state == .on }
        if let control = checks["expandLeadingTabs"] { value.expandLeadingTabs = control.state == .on }
        if let control = checks["indentParagraphs"] { value.indentParagraphs = control.state == .on }
        if let control = checks["joinWrappedLines"] { value.joinWrappedLines = control.state == .on }
        if let control = checks["compactArrays"] { value.compactArrays = control.state == .on; value.indentWidth = indent.indexOfSelectedItem == 1 ? 4 : 2 }
        if let control = checks["appendFinalNewline"] { value.appendFinalNewline = control.state == .on }
        return value
    }
}

/// Explicit pages bound layout work while retaining every character of a result.
struct FormattingPreviewPager {
    let text: NSString
    let ranges: [NSRange]
    init(_ value: String, pageLength: Int = 24_000) {
        text = value as NSString
        var pages: [NSRange] = [], offset = 0
        while offset < text.length {
            let range = text.rangeOfComposedCharacterSequences(for: NSRange(location: offset, length: min(pageLength, text.length - offset)))
            pages.append(range); offset = NSMaxRange(range)
        }
        ranges = pages.isEmpty ? [NSRange(location: 0, length: 0)] : pages
    }
    func page(_ index: Int) -> String { text.substring(with: ranges[min(max(0, index), ranges.count - 1)]) }
}

final class FormattingPreviewController: FormattingPanelController {
    private let mode = NSSegmentedControl(labels: ["更改", "原文", "结果"], trackingMode: .selectOne, target: nil, action: nil)
    private let textView = NSTextView()
    private let pageLabel = NSTextField(labelWithString: "")
    private var previous: ActionButton!
    private var next: ActionButton!
    private let pagers: [FormattingPreviewPager]
    private var pageIndex = 0
    init(source: String, result: TextFormatting.Analysis, theme: ReaderTheme, startingLine: Int = 1, scopeTitle: String? = nil) {
        var diff = ""
        let original = source as NSString
        var cursor = 0, line = max(1, startingLine)
        for (index, edit) in result.edits.enumerated() {
            line += original.substring(with: NSRange(location: cursor, length: edit.range.location - cursor)).filter { $0 == "\n" }.count
            cursor = edit.range.location
            let baseContext = original.lineRange(for: edit.range)
            var contextStart = baseContext.location
            var contextEnd = NSMaxRange(baseContext)
            let removedText = original.substring(with: edit.range)
            if removedText.contains("\n") && contextEnd < original.length {
                let nextLine = original.lineRange(for: NSRange(location: contextEnd, length: 0))
                contextEnd = NSMaxRange(nextLine)
            }
            if edit.replacement.contains("\n") && contextStart > 0 {
                let prevLine = original.lineRange(for: NSRange(location: contextStart - 1, length: 0))
                contextStart = prevLine.location
            }
            let context = NSRange(location: contextStart, length: contextEnd - contextStart)
            let before = original.substring(with: context)
            let local = NSRange(location: edit.range.location - context.location, length: edit.range.length)
            let after = (before as NSString).replacingCharacters(in: local, with: edit.replacement)
            diff += "—— 修改 \(index + 1) · 原文第 \(line) 行 ——\n整理前：\n" + before + "\n整理后：\n" + after + "\n\n"
        }
        if diff.isEmpty { diff = "当前内容无需更改。\n" }
        if !result.skipped.isEmpty {
            diff += "—— 保留的区块 ——\n"
            for skip in result.skipped { diff += skip.reason + "\n" }
        }
        pagers = [FormattingPreviewPager(diff), FormattingPreviewPager(source), FormattingPreviewPager(result.text)]
        let screen = NSScreen.main?.visibleFrame.size ?? NSSize(width: 1200, height: 800)
        let headingTitle = scopeTitle.map { "格式化预览（\($0)）" } ?? "格式化预览"
        super.init(title: headingTitle, size: NSSize(width: min(980, screen.width - 80), height: min(660, screen.height - 100)), theme: theme)
        content.setAccessibilityIdentifier("FormattingPreview")
        add(label("\(headingTitle) · \(result.changedCount) 处更改", size: 18))
        add(label("\(result.skipped.isEmpty ? "" : "保留 \(result.skipped.count) 处复杂区块。")核对后应用完整结果；可一次撤销，保存时才写入文件。", muted: true))
        mode.selectedSegment = 0; mode.target = self; mode.action = #selector(changePreviewMode(_:))
        mode.setAccessibilityIdentifier("FormattingPreviewMode"); add(mode, fullWidth: false)
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.hasHorizontalScroller = true; scroll.borderType = .bezelBorder
        textView.frame = NSRect(x: 0, y: 0, width: 900, height: 360)
        textView.isEditable = false; textView.isSelectable = true; textView.isRichText = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.backgroundColor = theme.editor; textView.textColor = theme.text
        textView.textContainerInset = NSSize(width: 12, height: 12)
        textView.isVerticallyResizable = true; textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]; textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 900, height: CGFloat.greatestFiniteMagnitude)
        textView.setAccessibilityIdentifier("FormattingPreviewText")
        scroll.documentView = textView; add(scroll)
        scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 130).isActive = true
        let row = NSStackView(); row.orientation = .horizontal; row.spacing = 10
        previous = ActionButton("上一页") { [weak self] in self?.movePage(-1) }
        next = ActionButton("下一页") { [weak self] in self?.movePage(1) }
        previous.setAccessibilityIdentifier("FormattingPreviousPage"); next.setAccessibilityIdentifier("FormattingNextPage")
        pageLabel.font = .systemFont(ofSize: 11); pageLabel.textColor = theme.muted
        for button in [previous!, next!] { button.fill = theme.button; button.ink = theme.text; button.hoverFill = theme.hover; button.borderColor = theme.border }
        [previous!, pageLabel, next!].forEach { row.addArrangedSubview($0) }; add(row)
        footer(acceptTitle: "应用全部更改")
        window?.contentMinSize = NSSize(width: min(640, screen.width - 80), height: min(450, screen.height - 100))
        updatePage()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func changePreviewMode(_ sender: Any?) { pageIndex = 0; updatePage() }
    private func movePage(_ delta: Int) { pageIndex += delta; updatePage() }
    private func updatePage() {
        let pager = pagers[max(0, mode.selectedSegment)]
        pageIndex = min(max(0, pageIndex), pager.ranges.count - 1)
        textView.string = pager.page(pageIndex)
        textView.setSelectedRange(NSRange(location: 0, length: 0)); textView.scrollToBeginningOfDocument(nil)
        pageLabel.stringValue = "第 \(pageIndex + 1) / \(pager.ranges.count) 页 · 分页展示，应用完整结果"
        previous.isEnabled = pageIndex > 0; next.isEnabled = pageIndex + 1 < pager.ranges.count
    }
}

/// Formatting normally changes whitespace only. Map through the actual edits,
/// retaining the same non-whitespace UTF-16 position inside a rewritten block.
enum FormattingPositionMapper {
    static func map(_ offset: Int, source: String, result: TextFormatting.Analysis, upstream: Bool = false) -> Int {
        let original = source as NSString
        let anchor = min(max(0, offset), original.length)
        var delta = 0
        for edit in result.edits {
            if anchor < edit.range.location { break }
            if anchor > NSMaxRange(edit.range) || anchor == NSMaxRange(edit.range) && !upstream {
                delta += edit.replacement.utf16.count - edit.range.length
                continue
            }
            let old = original.substring(with: edit.range)
            let local = anchor - edit.range.location
            let before = Array(old.utf16), after = Array(edit.replacement.utf16)
            if upstream && anchor == NSMaxRange(edit.range) {
                let replacement = edit.replacement as NSString
                var cursor = replacement.length
                while cursor > 0 {
                    let sequence = replacement.rangeOfComposedCharacterSequence(at: cursor - 1)
                    let value = replacement.substring(with: sequence)
                    if !value.unicodeScalars.allSatisfy({ CharacterSet.whitespacesAndNewlines.contains($0) }) {
                        return edit.range.location + delta + NSMaxRange(sequence)
                    }
                    cursor = sequence.location
                }
            }
            func space(_ unit: UInt16) -> Bool {
                guard let scalar = UnicodeScalar(unit) else { return false }
                return CharacterSet.whitespacesAndNewlines.contains(scalar)
            }
            if before.filter({ !space($0) }) == after.filter({ !space($0) }) {
                let ordinal = before.prefix(local).filter { !space($0) }.count
                var count = 0, previousEnd = 0, nextStart = after.count
                for index in after.indices where !space(after[index]) {
                    if count == ordinal { nextStart = index; break }
                    previousEnd = index + 1; count += 1
                }
                var runStart = local, runEnd = local
                while runStart > 0 && space(before[runStart - 1]) { runStart -= 1 }
                while runEnd < before.count && space(before[runEnd]) { runEnd += 1 }
                if runEnd > runStart {
                    let newGap = max(0, nextStart - previousEnd)
                    let within = local == runEnd ? newGap : min(local - runStart, newGap)
                    return edit.range.location + delta + previousEnd + within
                }
                return edit.range.location + delta + nextStart
            }
            let replacement = edit.replacement as NSString
            // Keep a unique literal token (including an emoji) anchored when
            // table delimiters themselves gained non-whitespace characters.
            var tokenStart = local, tokenEnd = local
            while tokenStart > 0 && !space(before[tokenStart - 1]) { tokenStart -= 1 }
            while tokenEnd < before.count && !space(before[tokenEnd]) { tokenEnd += 1 }
            if tokenEnd > tokenStart {
                let token = (old as NSString).substring(with: NSRange(location: tokenStart, length: tokenEnd - tokenStart))
                let found = replacement.range(of: token, options: .literal)
                if found.location != NSNotFound {
                    let tail = NSRange(location: NSMaxRange(found), length: replacement.length - NSMaxRange(found))
                    if replacement.range(of: token, options: .literal, range: tail).location == NSNotFound {
                        return edit.range.location + delta + found.location + local - tokenStart
                    }
                }
            }
            let raw = TextAnchorMapper.map(oldText: old, newText: edit.replacement, oldAnchor: local)
            let mapped = raw < replacement.length ? replacement.rangeOfComposedCharacterSequence(at: raw).location : replacement.length
            return edit.range.location + delta + mapped
        }
        return min(max(0, anchor + delta), result.text.utf16.count)
    }
}

/// Compact curated-swatch text color picker (no system color wheel/spectrum).
final class MarkdownColorPickerPanel: FormattingPanelController {
    private(set) var selectedHex: String?
    private let previewLabel = NSTextField(labelWithString: "")
    private var swatchButtons: [(hex: String?, button: ActionButton)] = []

    init(sampleText: String, initialHex: String?, theme: ReaderTheme) {
        self.selectedHex = initialHex ?? MarkdownTextColorPreset.presets.first?.hex
        super.init(title: "修改字体颜色", size: NSSize(width: 420, height: 270), theme: theme)
        add(label("选择常用字体颜色，点击“确定”应用到当前选中的 Markdown 文本。", size: 12, muted: true))

        let previewCard = ColorView()
        previewCard.color = theme.editor
        previewCard.radius = 8
        previewCard.wantsLayer = true
        previewCard.layer?.borderWidth = 1
        previewCard.layer?.borderColor = theme.border.cgColor
        previewCard.translatesAutoresizingMaskIntoConstraints = false
        previewCard.heightAnchor.constraint(equalToConstant: 46).isActive = true

        let trimmedSample = sampleText
            .replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let displaySample = trimmedSample.isEmpty ? "选中文本预览效果" : String(trimmedSample.prefix(36))
        previewLabel.stringValue = displaySample
        previewLabel.font = .systemFont(ofSize: 15, weight: .medium)
        previewLabel.lineBreakMode = .byTruncatingTail
        previewLabel.translatesAutoresizingMaskIntoConstraints = false
        previewCard.addSubview(previewLabel)
        NSLayoutConstraint.activate([
            previewLabel.leadingAnchor.constraint(equalTo: previewCard.leadingAnchor, constant: 14),
            previewLabel.trailingAnchor.constraint(equalTo: previewCard.trailingAnchor, constant: -14),
            previewLabel.centerYAnchor.constraint(equalTo: previewCard.centerYAnchor)
        ])
        add(previewCard)

        // Two rows of curated presets + default reset (8 buttons total in 4x2 grid).
        let entries: [(label: String, hex: String?)] =
            MarkdownTextColorPreset.presets.map { ($0.label, $0.hex) } + [("恢复默认", nil)]
        for rowStart in stride(from: 0, to: entries.count, by: 4) {
            let row = NSStackView()
            row.orientation = .horizontal
            row.distribution = .fillEqually
            row.spacing = 8
            for entry in entries[rowStart..<min(rowStart + 4, entries.count)] {
                let swatchTitle = entry.hex == nil ? entry.label : "● " + entry.label
                let btn = ActionButton(swatchTitle) { [weak self] in
                    self?.selectColor(entry.hex)
                }
                btn.controlHeight = 32
                btn.horizontalPadding = 8
                btn.font = .systemFont(ofSize: 12, weight: .medium)
                btn.setAccessibilityIdentifier("MarkdownColorSwatch-" + (entry.hex ?? "default"))
                row.addArrangedSubview(btn)
                swatchButtons.append((entry.hex, btn))
            }
            add(row)
        }

        refreshSelection()
        footer(acceptTitle: "确定")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func selectColor(_ hex: String?) {
        selectedHex = hex
        refreshSelection()
    }

    private func refreshSelection() {
        if let hex = selectedHex, let parsed = TextFeatures.parseSafeInlineHexColor(hex) {
            previewLabel.textColor = parsed.color.readerEnsureContrast(against: theme.editor, target: 3.8)
        } else {
            previewLabel.textColor = theme.text
        }
        for (hex, button) in swatchButtons {
            let isSelected = hex == selectedHex
            button.fill = isSelected ? theme.selection : theme.button
            button.hoverFill = theme.hover
            button.borderColor = isSelected ? theme.accent : theme.border
            if let hex, let parsed = TextFeatures.parseSafeInlineHexColor(hex) {
                button.ink = parsed.color.readerEnsureContrast(against: button.fill, target: 3.5)
            } else {
                button.ink = theme.text
            }
        }
    }
}
