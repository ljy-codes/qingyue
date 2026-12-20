import AppKit

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat((hex >> 16) & 255) / 255,
                  green: CGFloat((hex >> 8) & 255) / 255,
                  blue: CGFloat(hex & 255) / 255, alpha: 1)
    }
}

extension NSColor {
    var readerRelativeLuminance: CGFloat {
        guard let color = usingColorSpace(.sRGB) else { return 0 }
        func channel(_ value: CGFloat) -> CGFloat {
            value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(color.redComponent)
            + 0.7152 * channel(color.greenComponent)
            + 0.0722 * channel(color.blueComponent)
    }

    func readerContrastRatio(with other: NSColor) -> CGFloat {
        let first = readerRelativeLuminance, second = other.readerRelativeLuminance
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    func readerMixed(with other: NSColor, fraction: CGFloat) -> NSColor {
        guard let a = usingColorSpace(.sRGB), let b = other.usingColorSpace(.sRGB) else { return self }
        let t = min(1, max(0, fraction))
        return NSColor(srgbRed: a.redComponent + (b.redComponent - a.redComponent) * t,
                       green: a.greenComponent + (b.greenComponent - a.greenComponent) * t,
                       blue: a.blueComponent + (b.blueComponent - a.blueComponent) * t,
                       alpha: 1)
    }

    func readerEnsureContrast(against background: NSColor, target: CGFloat) -> NSColor {
        var result = self
        let toward: NSColor = background.readerRelativeLuminance > 0.45 ? NSColor(hex: 0x11141A) : NSColor(hex: 0xFFFFFF)
        var guardCount = 0
        while result.readerContrastRatio(with: background) < target && guardCount < 28 {
            result = result.readerMixed(with: toward, fraction: 0.08)
            guardCount += 1
        }
        return result
    }
}

enum ReaderThemeID: String, CaseIterable, Codable {
    case classic, coffee, celadon, seaSalt, mistPurple, inkBlue, paper

    var label: String {
        switch self {
        case .classic: return "经典"
        case .coffee: return "燕麦暖纸"
        case .celadon: return "松烟青瓷"
        case .seaSalt: return "雾港海盐"
        case .mistPurple: return "暮藤烟紫"
        case .inkBlue: return "深海微光"
        case .paper: return "月白极简"
        }
    }

    var detail: String {
        switch self {
        case .classic: return "中性深灰"
        case .coffee: return "燕麦纸底 · 铜棕"
        case .celadon: return "灰玉纸面 · 松烟绿"
        case .seaSalt: return "冷雾灰蓝 · 钢蓝"
        case .mistPurple: return "灰紫纸面 · 藤紫"
        case .inkBlue: return "靛蓝墨色 · 冰蓝"
        case .paper: return "中性纸白 · 灰绿"
        }
    }

    // Keep the confirmed classic color strip; other swatches follow the catalog.
    var swatches: [UInt32] {
        if self == .classic { return [0x2B2D31, 0x34363B, 0x3C3C3C, 0x4F86F7, 0xE8E2D8] }
        return swatches(dark: false)
    }

    func swatches(dark: Bool) -> [UInt32] {
        let colors = ReaderThemeCatalog.definition(for: self, dark: dark)
        return [colors.window, colors.editor, colors.accent, colors.text, colors.string]
    }

    static func stored(_ raw: String?, legacy: String? = nil) -> ReaderThemeID {
        if let raw = raw, let value = ReaderThemeID(rawValue: raw) { return value }
        switch (legacy ?? "").lowercased() {
        case "warmpaper": return .coffee
        case "dark", "light": return .classic
        default: return .classic
        }
    }
}

struct ReaderThemeDefinition {
    let window: UInt32
    let panel: UInt32
    let editor: UInt32
    let text: UInt32
    let muted: UInt32
    let border: UInt32
    let accent: UInt32
    let selection: UInt32
    let string: UInt32
    let number: UInt32
    let key: UInt32
    let comment: UInt32
    var main: UInt32? = nil
    var hover: UInt32? = nil
    var accentText: UInt32? = nil
    var unsaved: UInt32? = nil
    var saved: UInt32? = nil
    var panel2: UInt32? = nil
    var accentForeground: UInt32? = nil
}

enum ReaderThemeCatalog {
    static func definition(for id: ReaderThemeID, dark: Bool) -> ReaderThemeDefinition {
        switch id {
        case .classic:
            return dark
                ? ReaderThemeDefinition(window: 0x2B2D31, panel: 0x34363B, editor: 0x3C3C3C,
                                        text: 0xE8E2D8, muted: 0xBEB8AE, border: 0x4B4D52,
                                        accent: 0x4F86F7, selection: 0x355A91,
                                        string: 0xFFD39A, number: 0x82DFC9, key: 0x8DC5FF, comment: 0xC3C9BF,
                                        main: 0x33353A, hover: 0x3F4146, accentText: 0x8DC5FF,
                                        unsaved: 0xFFC078, saved: 0x7BDEB3, panel2: 0x383B40)
                : ReaderThemeDefinition(window: 0xF6F4EF, panel: 0xEFEAE2, editor: 0xF8FAFC,
                                        text: 0x262A2F, muted: 0x6B6A66, border: 0xD8D1C5,
                                        accent: 0x2F6FDB, selection: 0xD7E5FA,
                                        string: 0xA64A0A, number: 0x087563, key: 0x175BB5, comment: 0x5C6D59,
                                        main: 0xE6F0FA, hover: 0xF3EDE4, accentText: 0x175BB5,
                                        unsaved: 0xA95A00, saved: 0x19764E)
        case .coffee:
            return dark
                ? ReaderThemeDefinition(window: 0x211D19, panel: 0x2B2520, editor: 0x29231E,
                                        text: 0xEEE3D6, muted: 0xBBAA98, border: 0x8D7967,
                                        accent: 0xD7A37C, selection: 0x554131,
                                        string: 0xB6C992, number: 0xE6B07A, key: 0xADC4DE, comment: 0xBBAA98,
                                        main: 0x342B23, hover: 0x44372B, accentText: 0xE1B28D,
                                        unsaved: 0xEDBD89, saved: 0xA8D1B2, panel2: 0x382E26,
                                        accentForeground: 0x211D19)
                : ReaderThemeDefinition(window: 0xF3EEE7, panel: 0xE9E1D6, editor: 0xFBF7F0,
                                        text: 0x37302A, muted: 0x695A4D, border: 0x8C7B69,
                                        accent: 0x955C36, selection: 0xE7D9C6,
                                        string: 0x756127, number: 0x8D4C20, key: 0x62518A, comment: 0x695A4D,
                                        main: 0xEDE6DB, hover: 0xE5DACE, accentText: 0x844F2C,
                                        unsaved: 0x8D4C20, saved: 0x2E6247, panel2: 0xF2EBE1,
                                        accentForeground: 0xFFFFFF)
        case .celadon:
            return dark
                ? ReaderThemeDefinition(window: 0x19211D, panel: 0x222D26, editor: 0x202922,
                                        text: 0xE1EADF, muted: 0xA6BAAA, border: 0x6F9279,
                                        accent: 0x94C3A0, selection: 0x354B3A,
                                        string: 0xA8CD95, number: 0xE2BA83, key: 0xA8C1E4, comment: 0xA6BAAA,
                                        main: 0x2C382F, hover: 0x344738, accentText: 0x94C3A0,
                                        unsaved: 0xE2BA83, saved: 0x94C3A0, panel2: 0x303D33,
                                        accentForeground: 0x19211D)
                : ReaderThemeDefinition(window: 0xF0F3EF, panel: 0xE4EBE2, editor: 0xFAFBF7,
                                        text: 0x29372F, muted: 0x54665A, border: 0x738673,
                                        accent: 0x35654B, selection: 0xD5E5D6,
                                        string: 0x3D6B43, number: 0x885A24, key: 0x425F87, comment: 0x54665A,
                                        main: 0xE9EFE6, hover: 0xDDE7DC, accentText: 0x35654B,
                                        unsaved: 0x885A24, saved: 0x35654B, panel2: 0xEFF3EA,
                                        accentForeground: 0xFFFFFF)
        case .seaSalt:
            return dark
                ? ReaderThemeDefinition(window: 0x19232C, panel: 0x22303B, editor: 0x202B35,
                                        text: 0xDFE9EF, muted: 0xA5B8C6, border: 0x7995A9,
                                        accent: 0x98C0DC, selection: 0x354D60,
                                        string: 0x9CCBB4, number: 0xE1B78C, key: 0xA9C8EC, comment: 0xA5B8C6,
                                        main: 0x2B3B47, hover: 0x304655, accentText: 0x98C0DC,
                                        unsaved: 0xE9BD8B, saved: 0xA7D5BC, panel2: 0x304250,
                                        accentForeground: 0x19232C)
                : ReaderThemeDefinition(window: 0xEDF2F5, panel: 0xE0E8EE, editor: 0xF8FBFC,
                                        text: 0x253540, muted: 0x526575, border: 0x738491,
                                        accent: 0x386783, selection: 0xD5E5EF,
                                        string: 0x346B56, number: 0x8C5928, key: 0x386783, comment: 0x526575,
                                        main: 0xE6EDF2, hover: 0xDBE5EC, accentText: 0x386783,
                                        unsaved: 0x8C5928, saved: 0x346B56, panel2: 0xEDF3F6,
                                        accentForeground: 0xFFFFFF)
        case .mistPurple:
            return dark
                ? ReaderThemeDefinition(window: 0x231F29, panel: 0x2D2736, editor: 0x2A2432,
                                        text: 0xEAE3F1, muted: 0xB9AAC8, border: 0x9C84B2,
                                        accent: 0xC5ACDF, selection: 0x4E3E60,
                                        string: 0xC0D2A3, number: 0xE6BA91, key: 0xD1B7EB, comment: 0xB9AAC8,
                                        main: 0x382E43, hover: 0x453552, accentText: 0xC5ACDF,
                                        unsaved: 0xE6BA91, saved: 0xAAD0B9, panel2: 0x3D3349,
                                        accentForeground: 0x231F29)
                : ReaderThemeDefinition(window: 0xF1EFF4, panel: 0xE6E0EC, editor: 0xFBF9FD,
                                        text: 0x352F40, muted: 0x685C75, border: 0x8B7999,
                                        accent: 0x72558D, selection: 0xE5DBEE,
                                        string: 0x416D59, number: 0x8D5729, key: 0x72558D, comment: 0x685C75,
                                        main: 0xEBE5F0, hover: 0xE3D9EB, accentText: 0x72558D,
                                        unsaved: 0x825023, saved: 0x36624E, panel2: 0xF1ECF5,
                                        accentForeground: 0xFFFFFF)
        case .inkBlue:
            return dark
                ? ReaderThemeDefinition(window: 0x141E30, panel: 0x1D2A41, editor: 0x1A263B,
                                        text: 0xE0E8F5, muted: 0xA6B6D0, border: 0x7892B5,
                                        accent: 0xA6C2F1, selection: 0x344D73,
                                        string: 0xA3CCB2, number: 0xE2BB87, key: 0xA6C2F1, comment: 0xA6B6D0,
                                        main: 0x263650, hover: 0x304563, accentText: 0xA6C2F1,
                                        unsaved: 0xE2BB87, saved: 0xA3CCB2, panel2: 0x2B3C58,
                                        accentForeground: 0x141E30)
                : ReaderThemeDefinition(window: 0xEEF2F7, panel: 0xE0E7F0, editor: 0xF8FAFE,
                                        text: 0x25334B, muted: 0x52627B, border: 0x74859E,
                                        accent: 0x375D9B, selection: 0xD9E4F5,
                                        string: 0x356B54, number: 0x875825, key: 0x375D9B, comment: 0x52627B,
                                        main: 0xE6ECF5, hover: 0xD4DFEE, accentText: 0x375D9B,
                                        unsaved: 0x875825, saved: 0x356B54, panel2: 0xEDF2FA,
                                        accentForeground: 0xFFFFFF)
        case .paper:
            return dark
                ? ReaderThemeDefinition(window: 0x202321, panel: 0x2B302D, editor: 0x272C29,
                                        text: 0xE7ECE8, muted: 0xB3BEB6, border: 0x899F91,
                                        accent: 0xAEC7B7, selection: 0x3E5045,
                                        string: 0xB3D3BF, number: 0xDDC198, key: 0xC6BDD9, comment: 0xB3BEB6,
                                        main: 0x343C37, hover: 0x3E4B42, accentText: 0xAEC7B7,
                                        unsaved: 0xDDC198, saved: 0xB3D3BF, panel2: 0x39433D,
                                        accentForeground: 0x202321)
                : ReaderThemeDefinition(window: 0xF2F3F2, panel: 0xE6E9E7, editor: 0xFCFDFC,
                                        text: 0x2E3532, muted: 0x59655F, border: 0x77877C,
                                        accent: 0x4D6659, selection: 0xDFE7E1,
                                        string: 0x3A6B57, number: 0x865B30, key: 0x635B86, comment: 0x59655F,
                                        main: 0xEBEFEC, hover: 0xDCE3DE, accentText: 0x4D6659,
                                        unsaved: 0x865B30, saved: 0x3A6B57, panel2: 0xF2F5F2,
                                        accentForeground: 0xFFFFFF)
        }
    }
}

struct ReaderTheme {
    let id: ReaderThemeID
    let dark: Bool

    init(dark: Bool) { self.init(id: .classic, dark: dark) }
    init(dark: Bool, warmPaper: Bool) { self.init(id: warmPaper ? .coffee : .classic, dark: warmPaper ? false : dark) }
    init(id: ReaderThemeID, dark: Bool) { self.id = id; self.dark = dark }

    var warmPaper: Bool { id == .coffee }

    private var definition: ReaderThemeDefinition { ReaderThemeCatalog.definition(for: id, dark: dark) }

    var window: NSColor { NSColor(hex: definition.window) }
    var panel: NSColor { NSColor(hex: definition.panel) }
    var panel2: NSColor { definition.panel2.map { NSColor(hex: $0) } ?? panel.readerMixed(with: editor, fraction: 0.5) }
    var editor: NSColor { NSColor(hex: definition.editor) }
    var text: NSColor { NSColor(hex: definition.text) }
    var muted: NSColor { NSColor(hex: definition.muted) }
    var border: NSColor { NSColor(hex: definition.border) }
    var accent: NSColor { NSColor(hex: definition.accent) }
    var selection: NSColor { NSColor(hex: definition.selection) }
    var main: NSColor { definition.main.map { NSColor(hex: $0) } ?? panel.readerMixed(with: editor, fraction: 0.35) }
    var hover: NSColor { definition.hover.map { NSColor(hex: $0) } ?? panel.readerMixed(with: text, fraction: 0.06) }
    var button: NSColor { panel }
    var tabSelected: NSColor { panel }
    var accentText: NSColor { definition.accentText.map { NSColor(hex: $0) } ?? accent.readerEnsureContrast(against: editor, target: 4.5) }
    var unsaved: NSColor { NSColor(hex: definition.unsaved ?? (dark ? 0xFFC078 : 0xA95A00)) }
    var saved: NSColor { NSColor(hex: definition.saved ?? (dark ? 0x7BDEB3 : 0x19764E)) }
    var accentForeground: NSColor {
        if let foreground = definition.accentForeground { return NSColor(hex: foreground) }
        let light = NSColor(hex: 0xFFFFFF), dark = NSColor(hex: 0x11141A)
        return light.readerContrastRatio(with: accent) >= dark.readerContrastRatio(with: accent) ? light : dark
    }
    var palette: EditorPalette {
        EditorPalette(background: editor, foreground: text, muted: muted, accent: accentText,
                      string: NSColor(hex: definition.string), number: NSColor(hex: definition.number),
                      comment: NSColor(hex: definition.comment), key: NSColor(hex: definition.key))
    }
}

final class ColorView: NSView {
    var color: NSColor = .clear { didSet { needsDisplay = true } }
    var radius: CGFloat = 0
    override func draw(_ dirtyRect: NSRect) {
        color.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

final class FlippedClipView: NSClipView {
    override var isFlipped: Bool { true }
}

final class FlippedStackView: NSStackView {
    override var isFlipped: Bool { true }
}

class ActionButton: NSButton {
    override var isEnabled: Bool { didSet { needsDisplay = true } }
    override var title: String { didSet { setAccessibilityLabel(title); invalidateIntrinsicContentSize(); needsDisplay = true } }
    var actionHandler: (() -> Void)?
    var fill: NSColor = .clear { didSet { needsDisplay = true } }
    var ink: NSColor = .labelColor { didSet { needsDisplay = true } }
    var hoverFill: NSColor? { didSet { needsDisplay = true } }
    var borderColor: NSColor = .clear { didSet { needsDisplay = true } }
    var bottomAccent: NSColor? { didSet { needsDisplay = true } }
    var cornerRadius: CGFloat = 6 { didSet { needsDisplay = true } }
    var horizontalPadding: CGFloat = 14 { didSet { invalidateIntrinsicContentSize(); needsDisplay = true } }
    var controlHeight: CGFloat = 32 {
        didSet { heightConstraint?.constant = controlHeight; invalidateIntrinsicContentSize(); needsDisplay = true }
    }
    private var heightConstraint: NSLayoutConstraint?
    private var tracking: NSTrackingArea?
    private var hovered = false
    var isEmphasized = false
    init(_ title: String, symbol: String? = nil, action: @escaping () -> Void) {
        super.init(frame: .zero)
        self.title = title
        self.actionHandler = action
        self.target = self
        self.action = #selector(performAction)
        isBordered = false
        font = .systemFont(ofSize: 13, weight: .regular)
        setAccessibilityLabel(title)
        toolTip = title
        if let symbol = symbol { image = NSImage(systemSymbolName: symbol, accessibilityDescription: title); imagePosition = .imageLeading }
        translatesAutoresizingMaskIntoConstraints = false
        heightConstraint = heightAnchor.constraint(equalToConstant: controlHeight)
        heightConstraint?.isActive = true
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override var intrinsicContentSize: NSSize {
        let measured = (title as NSString).size(withAttributes: [.font: font ?? NSFont.systemFont(ofSize: 13)])
        let imageWidth: CGFloat = image == nil ? 0 : (title.isEmpty ? 14 : 21)
        return NSSize(width: ceil(measured.width + horizontalPadding * 2 + imageWidth), height: controlHeight)
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let old = tracking { removeTrackingArea(old) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovered = false; needsDisplay = true }
    @objc private func performAction() { if isEnabled { actionHandler?() } }
    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        if !isEnabled { NSGraphicsContext.current?.cgContext.setAlpha(0.42) }
        else if isHighlighted { NSGraphicsContext.current?.cgContext.setAlpha(0.75) }
        let bg = isEnabled && hovered ? hoverFill ?? fill : fill
        bg.setFill()
        let frame = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: cornerRadius, yRadius: cornerRadius)
        frame.fill()
        borderColor.setStroke(); frame.lineWidth = 1; frame.stroke()
        if let accent = bottomAccent {
            accent.setFill(); NSRect(x: 0, y: 0, width: bounds.width, height: 2).fill()
        }
        let drawInk = ink
        let attrs: [NSAttributedString.Key: Any] = [.font: font ?? NSFont.systemFont(ofSize: 13), .foregroundColor: drawInk]
        let style = NSMutableParagraphStyle()
        style.alignment = .center; style.lineBreakMode = .byTruncatingTail
        var textAttributes = attrs; textAttributes[.paragraphStyle] = style
        let str = NSAttributedString(string: title, attributes: textAttributes)
        let size = str.size()
        let textRect: NSRect
        if let image = image {
            let padding = max(4, horizontalPadding)
            let imageSize: CGFloat = 14
            let gap: CGFloat = title.isEmpty ? 0 : 7
            let available = max(0, bounds.width - padding * 2)
            let textWidth = title.isEmpty ? 0 : min(size.width, max(0, available - imageSize - gap))
            let groupWidth = imageSize + gap + textWidth
            let groupLeading = max(padding, (bounds.width - groupWidth) / 2)
            let rect = NSRect(x: title.isEmpty ? (bounds.width - imageSize) / 2 : groupLeading,
                              y: (bounds.height - imageSize) / 2, width: imageSize, height: imageSize)
            let img = image.copy() as! NSImage
            img.isTemplate = false
            img.lockFocus()
            drawInk.set()
            NSRect(origin: .zero, size: img.size).fill(using: .sourceAtop)
            img.unlockFocus()
            img.draw(in: rect)
            textRect = NSRect(x: groupLeading + imageSize + gap,
                              y: (bounds.height - size.height) / 2,
                              width: textWidth, height: size.height)
        } else {
            // Keep text-only controls' centered, truncating drawing unchanged.
            let leading = max(4, horizontalPadding)
            textRect = NSRect(x: leading, y: (bounds.height - size.height) / 2,
                              width: max(0, bounds.width - leading - max(4, horizontalPadding)),
                              height: size.height)
        }
        str.draw(in: textRect)
        if window?.firstResponder === self {
            NSColor.keyboardFocusIndicatorColor.setStroke()
            let ring = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: cornerRadius, yRadius: cornerRadius)
            ring.lineWidth = 1; ring.stroke()
        }
    }
}

private let qingyueTabPasteboardType = NSPasteboard.PasteboardType("local.xiaoyu.LightReader.tab")

final class DraggableTabButton: ActionButton, NSDraggingSource {
    var tabID: UUID?
    var doubleClickHandler: (() -> Void)?
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { doubleClickHandler?(); return }
        guard let window = window, let id = tabID else { super.mouseDown(with: event); return }
        let start = event.locationInWindow
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp {
                if bounds.contains(convert(next.locationInWindow, from: nil)) { performClick(nil) }
                return
            }
            let point = next.locationInWindow
            if hypot(point.x - start.x, point.y - start.y) >= 5 {
                let paste = NSPasteboardItem(); paste.setString(id.uuidString, forType: qingyueTabPasteboardType)
                let item = NSDraggingItem(pasteboardWriter: paste)
                let image = NSImage(size: bounds.size)
                image.lockFocus(); attributedTitle.draw(in: NSRect(origin: .zero, size: bounds.size)); image.unlockFocus()
                item.setDraggingFrame(bounds, contents: image)
                beginDraggingSession(with: [item], event: next, source: self)
                return
            }
        }
    }
    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation { context == .withinApplication ? .move : [] }
}

final class TabStripView: NSStackView {
    var reorder: ((UUID, Int) -> Void)?
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); registerForDraggedTypes([qingyueTabPasteboardType]) }
    required init?(coder: NSCoder) { super.init(coder: coder); registerForDraggedTypes([qingyueTabPasteboardType]) }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        sender.draggingPasteboard.string(forType: qingyueTabPasteboardType) == nil ? [] : .move
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { draggingEntered(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let value = sender.draggingPasteboard.string(forType: qingyueTabPasteboardType), let id = UUID(uuidString: value) else { return false }
        let x = convert(sender.draggingLocation, from: nil).x
        let insertion = arrangedSubviews.firstIndex(where: { x < $0.frame.midX }) ?? arrangedSubviews.count
        reorder?(id, insertion); return true
    }
}

final class EditorTextView: NSTextView {
    var tabUndo = UndoManager()
    var filesDropped: (([URL]) -> Void)?
    var imagesDropped: (([URL]) -> Bool)?
    var imagePasteHandler: (() -> Bool)?
    var listEditHandler: ((NSRange, MarkdownListAction) -> TextEditResult?)?
    var cancelHandler: (() -> Void)?
    override func cancelOperation(_ sender: Any?) {
        if hasMarkedText() { super.cancelOperation(sender); return }
        if let action = cancelHandler { action() } else { super.cancelOperation(sender) }
    }
    override var undoManager: UndoManager? { tabUndo }
    override func insertTab(_ sender: Any?) {
        if hasMarkedText() { super.insertTab(sender); return }
        if let edit = tableEditHandler?(selectedRange(), false) { applyEdit(edit); return }
        if let edit = listEditHandler?(selectedRange(), .indent) { applyEdit(edit); return }
        applyEdit(TextEditing.indent(text: string, selection: selectedRange(), remove: false, spaces: ReaderTabLayout.columns))
    }
    override func insertBacktab(_ sender: Any?) {
        if hasMarkedText() { super.insertBacktab(sender); return }
        if let edit = tableEditHandler?(selectedRange(), true) { applyEdit(edit); return }
        if let edit = listEditHandler?(selectedRange(), .outdent) { applyEdit(edit); return }
        applyEdit(TextEditing.indent(text: string, selection: selectedRange(), remove: true, spaces: ReaderTabLayout.columns))
    }
    override func insertNewline(_ sender: Any?) {
        if hasMarkedText() { super.insertNewline(sender); return }
        if let edit = tableNewlineHandler?(selectedRange()) { applyEdit(edit); return }
        if let edit = listEditHandler?(selectedRange(), .newline) { applyEdit(edit); return }
        applyEdit(TextEditing.newline(text: string, selection: selectedRange()))
    }
    override func keyDown(with event: NSEvent) {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isReturn = event.keyCode == 36 || event.keyCode == 76 ||
            event.charactersIgnoringModifiers == "\r" || event.charactersIgnoringModifiers == "\n"
        if isReturn, modifiers.contains(.shift), !hasMarkedText(),
           let edit = tableSoftBreakHandler?(selectedRange()) {
            applyEdit(edit)
            return
        }
        super.keyDown(with: event)
    }
    @discardableResult private func applyEdit(_ edit: TextEditResult?) -> Bool {
        guard let edit = edit, isEditable, !hasMarkedText() else { return false }
        if edit.range.length == 0 && edit.replacement.isEmpty {
            setSelectedRange(edit.selection); scrollRangeToVisible(edit.selection); return true
        }
        breakUndoCoalescing()
        if shouldChangeText(in: edit.range, replacementString: edit.replacement) {
            replaceCharacters(in: edit.range, with: edit.replacement); didChangeText(); setSelectedRange(edit.selection)
            breakUndoCoalescing(); return true
        }
        breakUndoCoalescing(); return false
    }
    var tableEditHandler: ((NSRange, Bool) -> TextEditResult?)?
    var tableNewlineHandler: ((NSRange) -> TextEditResult?)?
    var tableSoftBreakHandler: ((NSRange) -> TextEditResult?)?
    var tableMenu: ((Int) -> NSMenu?)?
    var pasteTable: (() -> Bool)?
    var openTableGrid: (() -> Void)?

    private(set) var editorTables: [TextFeatures.EditorTableLayout] = []
    private var tableTheme: ReaderTheme?
    private var tableActionBar: NSView?
    private var tableGridButton: ActionButton?

    func updateTableVisuals(_ tables: [TextFeatures.EditorTableLayout], theme: ReaderTheme) {
        editorTables = tables
        tableTheme = theme
        styleTableActionBar(theme: theme)
        updateTableActionBar()
        needsDisplay = true
    }

    func clearTableVisuals() {
        editorTables = []
        tableActionBar?.isHidden = true
        needsDisplay = true
    }

    func activeEditorTable(at offset: Int? = nil) -> TextFeatures.EditorTableLayout? {
        let location = offset ?? selectedRange().location
        return editorTables.first { location >= $0.range.location && location <= NSMaxRange($0.range) }
    }

    override var typingAttributes: [NSAttributedString.Key: Any] {
        get {
            var attrs = super.typingAttributes
            attrs.removeValue(forKey: .kern)
            return attrs
        }
        set {
            var cleaned = newValue
            cleaned.removeValue(forKey: .kern)
            super.typingAttributes = cleaned
        }
    }

    override func setSelectedRange(_ charRange: NSRange, affinity: NSSelectionAffinity, stillSelecting stillSelectingFlag: Bool) {
        super.setSelectedRange(charRange, affinity: affinity, stillSelecting: stillSelectingFlag)
        if !stillSelectingFlag {
            updateTableActionBar()
            if !editorTables.isEmpty { needsDisplay = true }
        }
    }

    func updateTableActionBar() {
        guard isEditable, !isHidden, openTableGrid != nil,
              let table = activeEditorTable(),
              let theme = tableTheme,
              let rect = tableBoundingRect(for: table) else {
            tableActionBar?.isHidden = true
            return
        }
        ensureTableActionBar(theme: theme)
        guard let bar = tableActionBar else { return }
        let barSize = bar.fittingSize
        let width = max(96, ceil(barSize.width))
        let height = max(28, ceil(barSize.height))
        var x: CGFloat
        var y: CGFloat
        if rect.maxX + 10 + width <= bounds.width - 6 {
            x = rect.maxX + 10
            y = rect.minY
        } else if rect.minY >= height + 6 {
            x = max(rect.minX, rect.maxX - width)
            y = rect.minY - height - 4
        } else {
            x = max(rect.minX, rect.maxX - width)
            y = rect.maxY + 4
        }
        x = min(max(4, x), max(4, bounds.width - width - 4))
        bar.frame = NSRect(x: floor(x), y: floor(y), width: width, height: height)
        bar.isHidden = false
    }

    private func ensureTableActionBar(theme: ReaderTheme) {
        if tableActionBar != nil { styleTableActionBar(theme: theme); return }
        let container = NSView()
        container.wantsLayer = true
        container.layer?.cornerRadius = 7
        container.layer?.borderWidth = 0.75
        container.setAccessibilityIdentifier("EditorTableActionBar")

        func makeButton(_ title: String, id: String, handler: @escaping () -> Void) -> ActionButton {
            let b = ActionButton(title, action: handler)
            b.font = .systemFont(ofSize: 11.5, weight: .medium)
            b.controlHeight = 22
            b.horizontalPadding = 8
            b.cornerRadius = 5
            b.setAccessibilityIdentifier(id)
            b.setAccessibilityLabel(title)
            b.translatesAutoresizingMaskIntoConstraints = false
            return b
        }

        let grid = makeButton("网格编辑", id: "EditorTableGridButton") { [weak self] in self?.openTableGrid?() }
        let stack = NSStackView(views: [grid])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 5, bottom: 3, right: 5)
        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            grid.heightAnchor.constraint(equalToConstant: 22),
            grid.widthAnchor.constraint(greaterThanOrEqualToConstant: 82)
        ])
        addSubview(container)
        tableActionBar = container
        tableGridButton = grid
        styleTableActionBar(theme: theme)
    }

    private func styleTableActionBar(theme: ReaderTheme) {
        guard let bar = tableActionBar else { return }
        bar.layer?.backgroundColor = theme.panel.withAlphaComponent(0.96).cgColor
        bar.layer?.borderColor = theme.border.withAlphaComponent(0.85).cgColor
        if let grid = tableGridButton {
            grid.fill = theme.accent.withAlphaComponent(theme.dark ? 0.30 : 0.16)
            grid.hoverFill = theme.accent.withAlphaComponent(theme.dark ? 0.44 : 0.24)
            grid.borderColor = theme.accent.withAlphaComponent(0.70)
            grid.ink = theme.text
            grid.needsDisplay = true
        }
    }

    private func pipeAdvanceWidth() -> CGFloat {
        let baseFont = font ?? NSFont.monospacedSystemFont(ofSize: 14, weight: .regular)
        return ("|" as NSString).size(withAttributes: [.font: baseFont]).width
    }

    private func glyphX(at charIndex: Int, layoutManager: NSLayoutManager, origin: NSPoint) -> (x: CGFloat, lineRect: NSRect)? {
        guard let storage = textStorage, charIndex >= 0, charIndex < storage.length else { return nil }
        let glyphIndex = layoutManager.glyphIndexForCharacter(at: charIndex)
        guard glyphIndex < layoutManager.numberOfGlyphs else { return nil }
        let lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
        let loc = layoutManager.location(forGlyphAt: glyphIndex)
        return (lineRect.minX + loc.x, lineRect)
    }

    private func tableBoundingRect(for table: TextFeatures.EditorTableLayout) -> NSRect? {
        guard let lm = layoutManager, let storage = textStorage,
              NSMaxRange(table.range) <= storage.length,
              let firstRow = table.rows.first, let lastRow = table.rows.last,
              let firstPipe = firstRow.pipes.first, let lastPipe = firstRow.pipes.last else { return nil }
        let origin = textContainerOrigin
        let pipeW = pipeAdvanceWidth()
        guard let headStart = glyphX(at: firstPipe, layoutManager: lm, origin: origin),
              let headEnd = glyphX(at: lastPipe, layoutManager: lm, origin: origin),
              let tailStart = glyphX(at: lastRow.lineRange.location, layoutManager: lm, origin: origin) else { return nil }
        var minX = headStart.x - 2
        var maxX = headEnd.x + pipeW + 2
        for row in table.rows {
            if let p0 = row.pipes.first, let g0 = glyphX(at: p0, layoutManager: lm, origin: origin) { minX = min(minX, g0.x - 2) }
            if let pN = row.pipes.last, let gN = glyphX(at: pN, layoutManager: lm, origin: origin) { maxX = max(maxX, gN.x + pipeW + 2) }
        }
        let minY = headStart.lineRect.minY
        let maxY = tailStart.lineRect.maxY
        guard maxX > minX + 12, maxY > minY + 4 else { return nil }
        return NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard !editorTables.isEmpty, let theme = tableTheme,
              let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else { return }
        let origin = textContainerOrigin
        let containerRect = rect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = lm.glyphRange(forBoundingRect: containerRect, in: tc)
        let visibleChars = lm.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)
        let pipeW = pipeAdvanceWidth()
        let activeLocation = selectedRange().location

        for table in editorTables {
            guard NSMaxRange(table.range) <= storage.length else { continue }
            guard NSMaxRange(table.range) >= visibleChars.location && table.range.location <= NSMaxRange(visibleChars) else { continue }
            guard let firstRow = table.rows.first, table.rows.count >= 2,
                  firstRow.pipes.count >= 2 else { continue }

            var rowRects: [NSRect] = []
            var wrapped = false
            var minX = CGFloat.greatestFiniteMagnitude
            var maxX: CGFloat = 0
            for row in table.rows {
                guard let firstPipe = row.pipes.first, let lastPipe = row.pipes.last,
                      let g0 = glyphX(at: firstPipe, layoutManager: lm, origin: origin),
                      let gN = glyphX(at: lastPipe, layoutManager: lm, origin: origin) else { wrapped = true; break }
                if abs(g0.lineRect.minY - gN.lineRect.minY) > 1.5 { wrapped = true; break }
                rowRects.append(g0.lineRect)
                minX = min(minX, g0.x - 2)
                maxX = max(maxX, gN.x + pipeW + 2)
            }
            guard !wrapped, rowRects.count == table.rows.count, maxX > minX + 12 else { continue }
            let tableRect = NSRect(x: floor(minX), y: floor(rowRects[0].minY),
                                   width: ceil(maxX - minX), height: ceil(rowRects[rowRects.count - 1].maxY - rowRects[0].minY))
            guard tableRect.intersects(rect) else { continue }

            let isActive = activeLocation >= table.range.location && activeLocation <= NSMaxRange(table.range)

            NSGraphicsContext.saveGraphicsState()
            let outerPath = NSBezierPath(roundedRect: tableRect, xRadius: 5, yRadius: 5)
            outerPath.addClip()

            // Subtle card surface
            let cardTint = theme.dark ? NSColor.white.withAlphaComponent(0.025) : NSColor.black.withAlphaComponent(0.015)
            cardTint.setFill()
            tableRect.fill()

            // Header tint
            let headerRect = NSRect(x: tableRect.minX, y: rowRects[0].minY, width: tableRect.width, height: rowRects[0].height)
            theme.accent.withAlphaComponent(theme.dark ? 0.14 : 0.10).setFill()
            headerRect.fill()

            // Subtle delimiter row tint & alternating data rows
            if rowRects.count > 1 {
                let delimRect = NSRect(x: tableRect.minX, y: rowRects[1].minY, width: tableRect.width, height: rowRects[1].height)
                (theme.dark ? NSColor.white.withAlphaComponent(0.015) : NSColor.black.withAlphaComponent(0.01)).setFill()
                delimRect.fill()
            }
            for rowIndex in stride(from: 3, to: rowRects.count, by: 2) {
                let r = NSRect(x: tableRect.minX, y: rowRects[rowIndex].minY, width: tableRect.width, height: rowRects[rowIndex].height)
                theme.text.withAlphaComponent(theme.dark ? 0.032 : 0.024).setFill()
                r.fill()
            }

            // Horizontal grid lines
            let strongLine = theme.border.withAlphaComponent(theme.dark ? 0.72 : 0.55)
            let softLine = theme.border.withAlphaComponent(theme.dark ? 0.36 : 0.30)
            for rowIndex in 0..<(rowRects.count - 1) {
                let y = floor(rowRects[rowIndex].maxY) + 0.5
                let path = NSBezierPath()
                path.move(to: NSPoint(x: tableRect.minX, y: y))
                path.line(to: NSPoint(x: tableRect.maxX, y: y))
                path.lineWidth = rowIndex == 1 ? 1.0 : 0.5
                (rowIndex == 1 ? strongLine : softLine).setStroke()
                path.stroke()
            }

            // Vertical column lines aligned right through the pipe centers
            let colLineColor = theme.border.withAlphaComponent(theme.dark ? 0.50 : 0.42)
            let innerPipes = firstRow.hasLeadingPipe && firstRow.hasTrailingPipe
                ? Array(firstRow.pipes.dropFirst().dropLast())
                : firstRow.pipes
            colLineColor.setStroke()
            for pipeChar in innerPipes {
                guard let g = glyphX(at: pipeChar, layoutManager: lm, origin: origin) else { continue }
                let x = floor(g.x + pipeW * 0.5) + 0.5
                let path = NSBezierPath()
                path.move(to: NSPoint(x: x, y: tableRect.minY))
                path.line(to: NSPoint(x: x, y: tableRect.maxY))
                path.lineWidth = 0.75
                path.stroke()
            }
            NSGraphicsContext.restoreGraphicsState()

            // Outer border
            let borderPath = NSBezierPath(roundedRect: tableRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5)
            borderPath.lineWidth = isActive ? 1.2 : 0.85
            (isActive ? theme.accent.withAlphaComponent(0.62) : theme.border.withAlphaComponent(0.65)).setStroke()
            borderPath.stroke()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        let point = convert(event.locationInWindow, from: nil)
        let offset = characterIndexForInsertion(at: point)
        guard let submenu = tableMenu?(offset) else { return menu }
        setSelectedRange(NSRange(location: offset, length: 0))
        let result = menu ?? NSMenu()
        result.insertItem(withTitle: "表格", action: nil, keyEquivalent: "", at: 0).submenu = submenu
        return result
    }
    @discardableResult func applyExternalEdit(_ edit: TextEditResult) -> Bool { applyEdit(edit) }
    override func paste(_ sender: Any?) {
        if pasteTable?() == true { return }
        if imagePasteHandler?() == true { return }
        super.paste(sender)
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        if sender.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) { return .copy }
        return super.draggingEntered(sender)
    }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        if let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty {
            let images = urls.filter { Self.isImageURL($0) }
            if !images.isEmpty, imagesDropped?(images) == true { return true }
            filesDropped?(urls); return true
        }
        return super.performDragOperation(sender)
    }
    private static func isImageURL(_ url: URL) -> Bool {
        ["png", "jpg", "jpeg", "gif", "tif", "tiff", "webp", "bmp", "heic"].contains(url.pathExtension.lowercased())
    }
}

final class LineNumberRuler: NSRulerView {
    var lineMarks: [Int: Bool] = [:]
    var savedInk = NSColor(hex: 0x74D6AD)
    var unsavedInk = NSColor(hex: 0xFFBE72)
    weak var editor: NSTextView?
    var ink = NSColor.secondaryLabelColor
    var background = NSColor.windowBackgroundColor
    var starts = [0]
    private var textLength = 0
    init(editor: NSTextView, scroll: NSScrollView) {
        self.editor = editor
        super.init(scrollView: scroll, orientation: .verticalRuler)
        clientView = editor
        ruleThickness = 48
    }
    required init(coder: NSCoder) { fatalError("init(coder:)") }
    func updateLines(_ text: String) {
        starts = [0]
        for (i, c) in text.utf16.enumerated() where c == 10 { starts.append(i + 1) }
        textLength = text.utf16.count
        needsDisplay = true
    }
    /// Called before an accepted text edit. Ranges and offsets use AppKit's UTF-16
    /// coordinates. A line start disappears exactly when its preceding LF is removed.
    func applyEdit(range: NSRange, replacement: String) {
        guard range.location != NSNotFound, range.location >= 0, range.length >= 0,
              range.location <= textLength, range.length <= textLength - range.location else { return }
        let end = range.location + range.length
        func upperBound(_ offset: Int) -> Int {
            var low = 0, high = starts.count
            while low < high {
                let middle = (low + high) / 2
                if starts[middle] <= offset { low = middle + 1 } else { high = middle }
            }
            return low
        }
        // Keep a start at the insertion point: its LF lies before the edit. Remove
        // starts through `end`: their LF lies within the removed half-open range.
        let first = upperBound(range.location)
        let after = upperBound(end)
        var inserted: [Int] = []
        var replacementLength = 0
        for unit in replacement.utf16 {
            replacementLength += 1
            if unit == 10 { inserted.append(range.location + replacementLength) }
        }
        let delta = replacementLength - range.length
        starts.replaceSubrange(first..<after, with: inserted)
        if delta != 0 {
            for index in (first + inserted.count)..<starts.count { starts[index] += delta }
        }
        textLength += delta
        needsDisplay = true
    }
    override func drawHashMarksAndLabels(in rect: NSRect) {
        background.setFill(); bounds.fill()
        guard let editor = editor, let lm = editor.layoutManager, let tc = editor.textContainer else { return }
        let visible = editor.visibleRect
        let inset = editor.textContainerOrigin
        let glyphs = lm.glyphRange(forBoundingRect: visible.offsetBy(dx: -inset.x, dy: -inset.y), in: tc)
        let chars = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular), .foregroundColor: ink]
        // Binary search limits drawing to visible logical lines.
        var low = 0, high = starts.count
        while low < high { let mid = (low + high) / 2; if starts[mid] < chars.location { low = mid + 1 } else { high = mid } }
        var i = max(0, low - 1)
        while i < starts.count && starts[i] <= NSMaxRange(chars) {
            let character = starts[i]
            var y: CGFloat
            if character >= lm.numberOfGlyphs && character == (editor.string as NSString).length {
                y = lm.extraLineFragmentRect.minY
            } else {
                let glyph = lm.glyphIndexForCharacter(at: min(character, max(0, (editor.string as NSString).length - 1)))
                y = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
            }
            let label = NSAttributedString(string: "\(i + 1)", attributes: attrs)
            if let saved = lineMarks[i + 1] {
                (saved ? savedInk : unsavedInk).setFill()
                NSRect(x: 1, y: y + inset.y - visible.minY, width: 4, height: max(12, editor.font?.pointSize ?? 14)).fill()
            }
            let point = NSPoint(x: ruleThickness - label.size().width - 10, y: y + inset.y - visible.minY + 1)
            label.draw(at: point)
            i += 1
        }
    }
}
