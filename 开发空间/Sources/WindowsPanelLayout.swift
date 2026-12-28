import AppKit

/// Mirrors the Windows WrapPanel: context actions wrap at narrow window widths.
final class WindowsFlowToolbar: NSView {
    private(set) var arrangedSubviews: [NSView] = []
    func addArrangedSubview(_ view: NSView) {
        view.translatesAutoresizingMaskIntoConstraints = true
        addSubview(view); arrangedSubviews.append(view)
    }
    @discardableResult func arrange(width: CGFloat) -> CGFloat {
        let minimumHeight: CGFloat = 26, gap: CGFloat = 8
        var rows: [[(NSView, CGFloat)]] = [[]]
        var used: CGFloat = 0
        let hints = arrangedSubviews.filter { $0 is NSTextField && !$0.isHidden }
        for view in arrangedSubviews where !view.isHidden && !(view is NSTextField) {
            let intrinsic = view.intrinsicContentSize.width
            let desired = min(max(48, intrinsic > 0 ? intrinsic : view.fittingSize.width), max(48, width))
            if used > 0 && used + gap + desired > width { rows.append([]); used = 0 }
            rows[rows.count - 1].append((view, desired)); used += (used > 0 ? gap : 0) + desired
        }
        var y: CGFloat = 0
        for row in rows {
            let height = row.map { entry -> CGFloat in
                let intrinsic = entry.0.intrinsicContentSize.height
                return max(minimumHeight, intrinsic > 0 ? intrinsic : entry.0.fittingSize.height)
            }.max() ?? minimumHeight
            let total = row.reduce(CGFloat(0)) { $0 + $1.1 } + CGFloat(max(0, row.count - 1)) * gap
            // Structured/plain documents have no presentation hint; keep their
            // actions at the leading edge instead of leaving a large empty
            // blue toolbar region on every launch. Markdown keeps the hint on
            // the leading side and actions on the trailing side.
            var x = hints.isEmpty ? 0 : max(0, width - total)
            for (view, desired) in row {
                let intrinsic = view.intrinsicContentSize.height
                let controlHeight = max(minimumHeight, intrinsic > 0 ? intrinsic : view.fittingSize.height)
                view.frame = NSRect(x: x, y: y + (height - controlHeight) / 2, width: desired, height: controlHeight)
                x += desired + gap
            }
            y += height + gap
        }
        if let first = hints.first {
            let row = rows.first ?? []
            let total = row.reduce(CGFloat(0)) { $0 + $1.1 } + CGFloat(max(0, row.count - 1)) * gap
            let available = width - total - 12
            if hints.count == 1 && available >= 100 {
                let rowHeight = row.map { max(minimumHeight, $0.0.frame.height) }.max() ?? minimumHeight
                first.frame = NSRect(x: 0, y: (rowHeight - 18) / 2, width: available, height: 18)
            } else {
                for hint in hints {
                    hint.frame = NSRect(x: 0, y: y, width: width, height: 18); y += 22
                }
            }
        }
        return max(minimumHeight, y - gap)
    }
    override var isFlipped: Bool { true }
    override func layout() { super.layout(); arrange(width: bounds.width) }
}

/// Windows recent-file rows show a filename and its folder on separate lines.
final class RecentFileRow: NSControl {
    let nameLabel = NSTextField(labelWithString: "")
    let folderLabel = NSTextField(labelWithString: "")
    var activate: (() -> Void)?
    var rowColor = NSColor.clear
    init(url: URL, foreground: NSColor, muted: NSColor, activate: @escaping () -> Void) {
        super.init(frame: .zero)
        self.activate = activate
        nameLabel.stringValue = url.lastPathComponent; folderLabel.stringValue = url.deletingLastPathComponent().lastPathComponent
        nameLabel.font = .systemFont(ofSize: 13); folderLabel.font = .systemFont(ofSize: 10)
        nameLabel.textColor = foreground; folderLabel.textColor = muted
        for field in [nameLabel, folderLabel] { field.lineBreakMode = .byTruncatingMiddle; field.translatesAutoresizingMaskIntoConstraints = false; addSubview(field) }
        translatesAutoresizingMaskIntoConstraints = false; heightAnchor.constraint(equalToConstant: 52).isActive = true
        NSLayoutConstraint.activate([
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10), nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10), nameLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            folderLabel.leadingAnchor.constraint(equalTo: nameLabel.leadingAnchor), folderLabel.trailingAnchor.constraint(equalTo: nameLabel.trailingAnchor), folderLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor, constant: 4)
        ])
        toolTip = url.path; setAccessibilityElement(true); setAccessibilityRole(.button); setAccessibilityLabel(url.lastPathComponent + "，" + url.deletingLastPathComponent().path)
    }
    required init?(coder: NSCoder) { fatalError() }
    override var acceptsFirstResponder: Bool { true }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { activate?() }
        else { window?.makeFirstResponder(self); needsDisplay = true }
    }
    override func keyDown(with event: NSEvent) { if event.keyCode == 36 { activate?() } else { super.keyDown(with: event) } }
    override func accessibilityPerformPress() -> Bool { activate?(); return true }
    override func draw(_ dirtyRect: NSRect) {
        if window?.firstResponder === self { rowColor.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 5, yRadius: 5).fill() }
    }
}

final class WindowsPopupButton: NSPopUpButton {
    private var themeBackground = NSColor.controlBackgroundColor
    private var themeHover = NSColor.selectedControlColor
    private var themeForeground = NSColor.labelColor
    private var themeBorder = NSColor.separatorColor
    private var tracking: NSTrackingArea?
    private var hovered = false

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if pullsDown {
            let label = title.isEmpty ? (itemTitles.first ?? "") : title
            let measured = (label as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 12)])
            size.width = max(size.width, ceil(measured.width) + 28)
            size.height = max(26, size.height)
        }
        return size
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }

    func applyTheme(_ theme: ReaderTheme) {
        themeBackground = pullsDown ? theme.button : theme.editor
        themeHover = theme.hover
        themeForeground = theme.text
        themeBorder = theme.border
        contentTintColor = themeForeground
        font = .systemFont(ofSize: 12)
        if pullsDown {
            isBordered = false
        } else {
            bezelStyle = .rounded
            isBordered = true
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if pullsDown {
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            if !isEnabled { NSGraphicsContext.current?.cgContext.setAlpha(0.42) }
            let fill = isEnabled && hovered ? themeHover : themeBackground
            fill.setFill()
            let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 6, yRadius: 6)
            frame.fill()
            themeBorder.setStroke(); frame.lineWidth = 1; frame.stroke()
            let label = title.isEmpty ? (itemTitles.first ?? "") : title
            let style = NSMutableParagraphStyle()
            style.alignment = .center
            style.lineBreakMode = .byTruncatingTail
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font ?? NSFont.systemFont(ofSize: 12),
                .foregroundColor: themeForeground,
                .paragraphStyle: style
            ]
            let measured = (label as NSString).size(withAttributes: attrs)
            let textRect = NSRect(x: 6, y: (bounds.height - measured.height) / 2,
                                  width: max(0, bounds.width - 12), height: measured.height)
            (label as NSString).draw(in: textRect, withAttributes: attrs)
            return
        }
        themeBackground.setFill(); dirtyRect.fill()
        themeBorder.setStroke(); NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 4, yRadius: 4).stroke()
        super.draw(dirtyRect)
    }
}
