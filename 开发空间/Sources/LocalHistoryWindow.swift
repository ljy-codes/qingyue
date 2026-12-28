import AppKit
import Foundation

final class LocalHistoryWindowController: NSWindowController {
    var onRestore: ((String, Date) -> Void)?
    var onSaveCopy: ((String, Date) -> Void)?

    private let store: LocalHistoryStore
    private let filePath: String
    private let currentText: String
    private let theme: ReaderTheme
    private var snapshots: [LocalHistorySnapshotMeta] = []
    private var selectedID: UUID?

    private let root = ColorView()
    private let headerLabel = NSTextField(labelWithString: "")
    private let modeControl = NSSegmentedControl(labels: ["与当前内容对比", "快照全文"], trackingMode: .selectOne, target: nil, action: nil)
    private let listScroll = NSScrollView()
    private let listStack = FlippedStackView()
    private let diffScroll = NSScrollView()
    private let diffView = NSTextView()
    private let statusLabel = NSTextField(labelWithString: "")
    private var restoreButton: ActionButton!
    private var saveCopyButton: ActionButton!
    private var deleteButton: ActionButton!
    private var rowButtons: [UUID: ActionButton] = [:]

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm:ss"
        return f
    }()

    init(store: LocalHistoryStore, filePath: String, fileTitle: String, currentText: String, theme: ReaderTheme) {
        self.store = store
        self.filePath = filePath
        self.currentText = currentText
        self.theme = theme
        let win = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 860, height: 560),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = "本地历史版本 · \(fileTitle)"
        win.minSize = NSSize(width: 680, height: 420)
        win.isReleasedWhenClosed = false
        super.init(window: win)
        buildUI()
        reloadSnapshots()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func buildUI() {
        guard let window else { return }
        window.contentView = root
        window.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        root.color = theme.window

        headerLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        headerLabel.textColor = theme.text
        headerLabel.stringValue = URL(fileURLWithPath: filePath).lastPathComponent
        headerLabel.toolTip = filePath

        modeControl.selectedSegment = 0
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.setAccessibilityIdentifier("LocalHistoryModeControl")

        listScroll.contentView = FlippedClipView()
        listScroll.drawsBackground = true
        listScroll.backgroundColor = theme.panel
        listScroll.hasVerticalScroller = true
        listScroll.autohidesScrollers = true
        listScroll.borderType = .bezelBorder
        listStack.orientation = .vertical
        listStack.alignment = .leading
        listStack.spacing = 4
        listStack.translatesAutoresizingMaskIntoConstraints = false
        listScroll.documentView = listStack

        diffView.isEditable = false
        diffView.isSelectable = true
        diffView.backgroundColor = theme.editor
        diffView.textColor = theme.text
        diffView.textContainerInset = NSSize(width: 14, height: 14)
        diffView.isVerticallyResizable = true
        diffView.isHorizontallyResizable = false
        diffView.autoresizingMask = [.width]
        diffView.textContainer?.widthTracksTextView = true
        diffScroll.hasVerticalScroller = true
        diffScroll.autohidesScrollers = true
        diffScroll.borderType = .bezelBorder
        diffScroll.backgroundColor = theme.editor
        diffScroll.documentView = diffView

        statusLabel.font = .systemFont(ofSize: 11.5)
        statusLabel.textColor = theme.muted

        restoreButton = ActionButton("恢复此版本") { [weak self] in self?.performRestore() }
        restoreButton.isEmphasized = true
        restoreButton.fill = theme.accent; restoreButton.hoverFill = theme.accent; restoreButton.ink = theme.accentForeground; restoreButton.borderColor = .clear
        restoreButton.controlHeight = 28; restoreButton.horizontalPadding = 14
        restoreButton.setAccessibilityIdentifier("LocalHistoryRestoreButton")

        saveCopyButton = ActionButton("另存为副本…") { [weak self] in self?.performSaveCopy() }
        saveCopyButton.fill = theme.panel; saveCopyButton.hoverFill = theme.hover; saveCopyButton.ink = theme.text; saveCopyButton.borderColor = theme.border
        saveCopyButton.controlHeight = 28; saveCopyButton.horizontalPadding = 12

        deleteButton = ActionButton("删除此快照") { [weak self] in self?.performDelete() }
        deleteButton.fill = theme.panel; deleteButton.hoverFill = theme.hover; deleteButton.ink = theme.muted; deleteButton.borderColor = theme.border
        deleteButton.controlHeight = 28; deleteButton.horizontalPadding = 12

        let topBar = NSStackView(views: [headerLabel, NSView(), modeControl])
        topBar.orientation = .horizontal; topBar.alignment = .centerY; topBar.spacing = 10
        let bottomBar = NSStackView(views: [statusLabel, NSView(), deleteButton, saveCopyButton, restoreButton])
        bottomBar.orientation = .horizontal; bottomBar.alignment = .centerY; bottomBar.spacing = 8

        for v in [topBar, listScroll, diffScroll, bottomBar] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            topBar.topAnchor.constraint(equalTo: root.topAnchor, constant: 14),
            topBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            topBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            listScroll.topAnchor.constraint(equalTo: topBar.bottomAnchor, constant: 12),
            listScroll.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            listScroll.bottomAnchor.constraint(equalTo: bottomBar.topAnchor, constant: -12),
            listScroll.widthAnchor.constraint(equalToConstant: 240),
            listStack.leadingAnchor.constraint(equalTo: listScroll.contentView.leadingAnchor, constant: 6),
            listStack.trailingAnchor.constraint(equalTo: listScroll.contentView.trailingAnchor, constant: -6),
            listStack.topAnchor.constraint(equalTo: listScroll.contentView.topAnchor, constant: 6),
            diffScroll.topAnchor.constraint(equalTo: listScroll.topAnchor),
            diffScroll.leadingAnchor.constraint(equalTo: listScroll.trailingAnchor, constant: 12),
            diffScroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            diffScroll.bottomAnchor.constraint(equalTo: listScroll.bottomAnchor),
            bottomBar.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 16),
            bottomBar.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -16),
            bottomBar.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -14)
        ])
    }

    func reloadSnapshots() {
        snapshots = store.listSnapshots(forPath: filePath)
        for sub in listStack.arrangedSubviews { listStack.removeArrangedSubview(sub); sub.removeFromSuperview() }
        rowButtons.removeAll()
        if snapshots.isEmpty {
            let empty = NSTextField(wrappingLabelWithString: "暂无本地历史版本。\n手动保存或定时自动快照后，历史记录会显示在这里。")
            empty.font = .systemFont(ofSize: 12); empty.textColor = theme.muted
            listStack.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
            selectedID = nil
            renderSelected()
            return
        }
        if selectedID == nil || !snapshots.contains(where: { $0.id == selectedID }) {
            selectedID = snapshots.first?.id
        }
        for snap in snapshots {
            let delta = snap.deltaLines == 0 ? "±0行" : (snap.deltaLines > 0 ? "+\(snap.deltaLines)行" : "\(snap.deltaLines)行")
            let label = "\(Self.timeFormatter.string(from: snap.createdAt)) · \(snap.triggerLabel)\n\(snap.wordCount) 字 · \(delta)"
            let btn = ActionButton(label) { [weak self] in
                self?.selectedID = snap.id
                self?.updateRowStyles()
                self?.renderSelected()
            }
            btn.contentAlignment = .left
            btn.font = .monospacedDigitSystemFont(ofSize: 11.5, weight: .regular)
            btn.controlHeight = 42
            btn.horizontalPadding = 8
            btn.cornerRadius = 6
            rowButtons[snap.id] = btn
            listStack.addArrangedSubview(btn)
            btn.widthAnchor.constraint(equalTo: listStack.widthAnchor).isActive = true
        }
        updateRowStyles()
        renderSelected()
    }

    private func updateRowStyles() {
        for (id, btn) in rowButtons {
            let active = id == selectedID
            btn.fill = active ? theme.selection : .clear
            btn.hoverFill = active ? theme.selection : theme.hover
            btn.ink = active ? theme.text : theme.muted
            btn.borderColor = active ? theme.accent.withAlphaComponent(0.55) : .clear
        }
    }

    @objc private func modeChanged() { renderSelected() }

    private func renderSelected() {
        guard let id = selectedID,
              let meta = snapshots.first(where: { $0.id == id }),
              let snapshotText = store.loadSnapshotText(forPath: filePath, id: id) else {
            diffView.textStorage?.setAttributedString(NSAttributedString(string: "选择一个历史版本以查看内容对比。", attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: theme.muted]))
            restoreButton.isEnabled = false; saveCopyButton.isEnabled = false; deleteButton.isEnabled = false
            statusLabel.stringValue = "共 \(snapshots.count) 份本地快照"
            return
        }
        restoreButton.isEnabled = true; saveCopyButton.isEnabled = true; deleteButton.isEnabled = true
        let mono = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
        let style = NSMutableParagraphStyle(); style.lineSpacing = 3
        if modeControl.selectedSegment == 1 {
            let attr = NSAttributedString(string: snapshotText, attributes: [.font: mono, .foregroundColor: theme.text, .paragraphStyle: style])
            diffView.textStorage?.setAttributedString(attr)
            statusLabel.stringValue = "\(meta.triggerLabel) · \(Self.timeFormatter.string(from: meta.createdAt)) · \(meta.wordCount) 字"
        } else {
            let diffs = LocalHistoryStore.lineDiff(old: snapshotText, new: currentText)
            let out = NSMutableAttributedString()
            let addedBg = NSColor.systemGreen.withAlphaComponent(theme.dark ? 0.22 : 0.14)
            let removedBg = NSColor.systemRed.withAlphaComponent(theme.dark ? 0.22 : 0.14)
            var addedCount = 0, removedCount = 0
            for line in diffs {
                var attrs: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: theme.text, .paragraphStyle: style]
                let prefix: String
                switch line.kind {
                case .equal:
                    prefix = "  "
                    attrs[.foregroundColor] = theme.muted
                case .added:
                    prefix = "+ "
                    attrs[.backgroundColor] = addedBg
                    addedCount += 1
                case .removed:
                    prefix = "- "
                    attrs[.backgroundColor] = removedBg
                    removedCount += 1
                }
                out.append(NSAttributedString(string: prefix + line.text + "\n", attributes: attrs))
            }
            diffView.textStorage?.setAttributedString(out)
            statusLabel.stringValue = "与当前编辑对比（- 为快照旧行，+ 为当前新增）：-\(removedCount) 行 / +\(addedCount) 行"
        }
    }

    private func performRestore() {
        guard let id = selectedID,
              let meta = snapshots.first(where: { $0.id == id }),
              let text = store.loadSnapshotText(forPath: filePath, id: id) else { return }
        onRestore?(text, meta.createdAt)
        close()
    }

    private func performSaveCopy() {
        guard let id = selectedID,
              let meta = snapshots.first(where: { $0.id == id }),
              let text = store.loadSnapshotText(forPath: filePath, id: id) else { return }
        onSaveCopy?(text, meta.createdAt)
    }

    private func performDelete() {
        guard let id = selectedID else { return }
        store.deleteSnapshot(forPath: filePath, id: id)
        reloadSnapshots()
    }
}
