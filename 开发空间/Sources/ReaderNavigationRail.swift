import AppKit

/// Stable native navigation shared by the library, home, and document window.
final class ReaderNavigationRail: NSView {
    var onAction: ((String) -> Void)?
    private let stack = NSStackView()
    private let brand = NSTextField(labelWithString: "轻阅")
    private let documentLabel = NSTextField(wrappingLabelWithString: "尚未打开文档")
    private var buttons: [String: ActionButton] = [:]
    private var theme = ReaderTheme(dark: true)
    private var selected = "home"
    private var compact = false
    private let entries: [(String, String, String)] = [
        ("home", "书房", "house"), ("files", "文件", "folder"),
        ("annotations", "摘录与批注", "quote.bubble"), ("document", "当前文档", "doc.text"),
        ("settings", "设置", "gearshape"), ("quick", "快速打开", "magnifyingglass")
    ]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = NSUserInterfaceItemIdentifier("ReaderNavigationRail")
        setAccessibilityIdentifier("ReaderNavigationRail")
        stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false; addSubview(stack)
        brand.font = .systemFont(ofSize: 19, weight: .semibold)
        brand.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(brand)
        stack.setCustomSpacing(24, after: brand)
        for (key, title, symbol) in entries {
            let button = ActionButton(title, symbol: symbol) { [weak self] in self?.onAction?(key) }
            button.font = .systemFont(ofSize: 12, weight: .medium)
            button.controlHeight = 38; button.horizontalPadding = 10; button.cornerRadius = 7
            button.identifier = NSUserInterfaceItemIdentifier("Navigation-" + key)
            button.setAccessibilityIdentifier("Navigation-" + key)
            button.setAccessibilityLabel(title)
            button.toolTip = key == "quick" ? "快速打开 · ⌘K" : title
            if key == "settings" { stack.setCustomSpacing(24, after: buttons["document"]!) }
            stack.addArrangedSubview(button); buttons[key] = button
            button.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        stack.setCustomSpacing(18, after: buttons["quick"]!)
        documentLabel.font = .systemFont(ofSize: 10)
        documentLabel.maximumNumberOfLines = 3
        documentLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        stack.addArrangedSubview(documentLabel)
        documentLabel.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 22),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor, constant: -18)
        ])
        apply(theme: theme)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func update(currentTitle: String?, selected: String, compact: Bool) {
        self.selected = selected; self.compact = compact
        brand.stringValue = compact ? "阅" : "轻阅"
        documentLabel.stringValue = currentTitle ?? "尚未打开文档"
        documentLabel.toolTip = currentTitle
        documentLabel.isHidden = compact
        for (key, title, _) in entries {
            guard let button = buttons[key] else { continue }
            button.title = compact ? "" : title
            button.setAccessibilityLabel(title)
            button.isEnabled = key != "document" || currentTitle != nil
            button.setAccessibilityValue(key == selected ? "已选中" : "未选中")
        }
        apply(theme: theme)
    }

    func apply(theme: ReaderTheme) {
        self.theme = theme; wantsLayer = true
        layer?.backgroundColor = theme.panel.cgColor
        brand.textColor = theme.text
        documentLabel.textColor = theme.muted.readerEnsureContrast(against: theme.panel, target: 4.5)
        for (key, button) in buttons {
            button.fill = key == selected ? theme.selection : .clear
            button.ink = key == selected ? theme.accentText.readerEnsureContrast(against: theme.selection, target: 4.5) : theme.muted.readerEnsureContrast(against: theme.panel, target: 4.5)
            button.hoverFill = theme.hover; button.borderColor = .clear
        }
    }
}
