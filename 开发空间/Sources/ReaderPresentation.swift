import AppKit

final class ReaderOperation: NSObject {
    let panel: NSPanel
    private let label = NSTextField(labelWithString: "正在读取…")
    private let time = NSTextField(labelWithString: "")
    private let started = Date()
    private var timer: Timer?
    private(set) var cancelled = false
    var onCancel: (() -> Void)?
    init(title: String, parent: NSWindow?) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 390, height: 145), styleMask: [.titled], backing: .buffered, defer: false)
        super.init()
        panel.title = title; panel.isReleasedWhenClosed = false
        let bar = NSProgressIndicator(frame: NSRect(x: 20, y: 60, width: 350, height: 14))
        bar.isIndeterminate = true; bar.style = .bar; bar.startAnimation(nil)
        label.frame = NSRect(x: 20, y: 95, width: 350, height: 25)
        time.frame = NSRect(x: 20, y: 25, width: 220, height: 20); time.font = .systemFont(ofSize: 11)
        let cancel = NSButton(title: "取消", target: self, action: #selector(cancelOperation)); cancel.frame = NSRect(x: 285, y: 18, width: 85, height: 30)
        [label, time, bar, cancel].forEach { panel.contentView?.addSubview($0) }
        if let window = parent { panel.setFrameOrigin(NSPoint(x: window.frame.midX - 195, y: window.frame.midY - 72)); window.addChildWindow(panel, ordered: .above) }
        panel.orderFront(nil)
        timer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }; self.time.stringValue = String(format: "已用 %.1f 秒", Date().timeIntervalSince(self.started))
        }
    }
    func stage(_ text: String) { label.stringValue = text }
    @objc func cancelOperation() { guard !cancelled else { return }; cancelled = true; onCancel?(); finish() }
    func finish() { timer?.invalidate(); timer = nil; panel.parent?.removeChildWindow(panel); panel.orderOut(nil) }
    deinit { timer?.invalidate() }
}

final class ReadingTextView: NSTextView {
    var copyReading: ((NSRange) -> Void)?
    var menuBuilder: ((Int) -> NSMenu)?
    var openAttachment: ((NSTextAttachment) -> Void)?
    var copyCodeSource: ((String) -> Void)?
    var codeBlockSurfaceColor: NSColor = NSColor.gray.withAlphaComponent(0.08) { didSet { needsDisplay = true; updateCodeBlockOverlays() } }
    var codeBlockBadgeColor: NSColor = NSColor.controlBackgroundColor { didSet { updateCodeBlockOverlays() } }
    var codeBlockBorderColor: NSColor = NSColor.gray.withAlphaComponent(0.22) { didSet { needsDisplay = true; updateCodeBlockOverlays() } }
    var codeBlockMutedTextColor: NSColor = NSColor.secondaryLabelColor { didSet { updateCodeBlockOverlays() } }
    var codeBlockAccentColor: NSColor = NSColor.controlAccentColor { didSet { updateCodeBlockOverlays() } }
    var diagramCardSurfaceColor: NSColor = NSColor.gray.withAlphaComponent(0.06) { didSet { needsDisplay = true } }
    private var codeHeaderViews: [Int: CodeBlockHeaderOverlay] = [:]
    private var lastOverlayLayoutKey = ""

    override func copy(_ sender: Any?) { if let action = copyReading { action(selectedRange()) } else { super.copy(sender) } }
    override func menu(for event: NSEvent) -> NSMenu? {
        let point = convert(event.locationInWindow, from: nil)
        let index = layoutManager?.characterIndex(for: NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y), in: textContainer!, fractionOfDistanceBetweenInsertionPoints: nil) ?? selectedRange().location
        return menuBuilder?(min(index, string.utf16.count)) ?? super.menu(for: event)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 {
            let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
            let glyph = lm.glyphIndex(for: local, in: tc)
            if glyph < lm.numberOfGlyphs {
                let index = lm.characterIndexForGlyph(at: glyph)
                let bounds = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
                if bounds.contains(point), index < storage.length {
                    if let attachment = storage.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment {
                        openAttachment?(attachment); return
                    }
                    if let fnID = storage.attribute(TextFeatures.footnoteIDAttribute, at: index, effectiveRange: nil) as? String {
                        scrollToFootnoteTarget(fnID); return
                    }
                }
            }
        }
        super.mouseDown(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        let point = convert(event.locationInWindow, from: nil)
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else { return }
        let local = NSPoint(x: point.x - textContainerOrigin.x, y: point.y - textContainerOrigin.y)
        let glyph = lm.glyphIndex(for: local, in: tc)
        if glyph < lm.numberOfGlyphs {
            let index = lm.characterIndexForGlyph(at: glyph)
            let bounds = lm.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: tc).offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
            if bounds.contains(point), index < storage.length {
                if storage.attribute(.attachment, at: index, effectiveRange: nil) != nil ||
                   storage.attribute(TextFeatures.footnoteIDAttribute, at: index, effectiveRange: nil) != nil {
                    NSCursor.pointingHand.set(); return
                }
            }
        }
    }

    private func scrollToFootnoteTarget(_ id: String) {
        guard let storage = textStorage, storage.length > 0 else { return }
        var targetRange: NSRange?
        storage.enumerateAttribute(TextFeatures.footnoteTargetAttribute, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            if value as? String == id { targetRange = range; stop.pointee = true }
        }
        if let targetRange {
            scrollRangeToVisible(targetRange)
            showFindIndicator(for: targetRange)
        }
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else { return }
        let origin = textContainerOrigin
        let containerRect = rect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = lm.glyphRange(forBoundingRect: containerRect, in: tc)
        guard visibleGlyphs.length > 0 else { return }
        let visibleChars = lm.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)
        let containerWidth = tc.containerSize.width

        // 1. Draw rounded 8pt surface cards behind fenced code blocks.
        let searchRange = NSRange(location: max(0, visibleChars.location), length: min(storage.length - max(0, visibleChars.location), visibleChars.length))
        var drawnCodeBlocks = Set<Int>()
        storage.enumerateAttribute(TextFeatures.codeBlockIDAttribute, in: searchRange) { value, range, _ in
            guard let blockID = value as? Int, drawnCodeBlocks.insert(blockID).inserted else { return }
            var fullRange = range
            _ = storage.attribute(TextFeatures.codeBlockIDAttribute, at: range.location, longestEffectiveRange: &fullRange, in: NSRange(location: 0, length: storage.length))
            let glyphRange = lm.glyphRange(forCharacterRange: fullRange, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            let box = lm.boundingRect(forGlyphRange: glyphRange, in: tc).offsetBy(dx: origin.x, dy: origin.y)
            let lastGlyph = max(glyphRange.location, NSMaxRange(glyphRange) - 1)
            let lastUsed = lm.lineFragmentUsedRect(forGlyphAt: lastGlyph, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
            let cardTop = floor(box.minY - 8)
            let cardBottom = ceil(max(box.minY + 24, lastUsed.maxY + 8))
            let cardX = max(4, origin.x - 10)
            let cardW = max(120, containerWidth + 20)
            let card = NSRect(x: cardX, y: cardTop, width: cardW, height: max(28, cardBottom - cardTop))
            if card.intersects(rect) {
                let path = NSBezierPath(roundedRect: card.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
                codeBlockSurfaceColor.setFill(); path.fill()
                codeBlockBorderColor.setStroke(); path.lineWidth = 0.75; path.stroke()
            }
        }

        // 2. Draw crisp 2pt vertical bars for blockquotes (per nesting depth).
        storage.enumerateAttribute(TextFeatures.quoteDepthAttribute, in: searchRange) { value, range, _ in
            guard let depth = value as? Int, depth > 0 else { return }
            let barColor = (storage.attribute(TextFeatures.quoteBarColorAttribute, at: range.location, effectiveRange: nil) as? NSColor)
                ?? codeBlockAccentColor.withAlphaComponent(0.40)
            let glyphRange = lm.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            var lineRect = lm.boundingRect(forGlyphRange: glyphRange, in: tc).offsetBy(dx: origin.x, dy: origin.y)
            // Trim trailing paragraph spacing so consecutive quote lines connect smoothly without overshooting.
            let lastGlyph = max(glyphRange.location, NSMaxRange(glyphRange) - 1)
            let lastUsed = lm.lineFragmentUsedRect(forGlyphAt: lastGlyph, effectiveRange: nil).offsetBy(dx: origin.x, dy: origin.y)
            lineRect.size.height = max(14, lastUsed.maxY - lineRect.minY)
            guard lineRect.intersects(rect) else { return }
            barColor.setFill()
            for level in 0..<min(6, depth) {
                let x = origin.x + CGFloat(level) * 16 + 4
                let bar = NSRect(x: floor(x), y: floor(lineRect.minY + 1), width: 2, height: max(12, ceil(lineRect.height - 2)))
                NSBezierPath(roundedRect: bar, xRadius: 1, yRadius: 1).fill()
            }
        }
    }

    func clearCodeBlockOverlays() {
        for view in codeHeaderViews.values { view.removeFromSuperview() }
        codeHeaderViews.removeAll()
        lastOverlayLayoutKey = ""
    }

    func updateCodeBlockOverlays() {
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage, storage.length > 0 else {
            clearCodeBlockOverlays(); return
        }
        let origin = textContainerOrigin
        let containerWidth = tc.containerSize.width
        let visible = visibleRect
        let key = "\(storage.length)|\(Int(origin.x))|\(Int(containerWidth))|\(Int(visible.minY))|\(Int(visible.height))"
        if key == lastOverlayLayoutKey && !codeHeaderViews.isEmpty { return }
        lastOverlayLayoutKey = key

        let queryRect = visible.isEmpty
            ? NSRect(x: 0, y: 0, width: max(100, bounds.width), height: max(400, bounds.height))
            : visible.insetBy(dx: 0, dy: -200)
        let containerRect = queryRect.offsetBy(dx: -origin.x, dy: -origin.y)
        let visibleGlyphs = lm.glyphRange(forBoundingRect: containerRect, in: tc)
        let visibleChars = visibleGlyphs.length > 0
            ? lm.characterRange(forGlyphRange: visibleGlyphs, actualGlyphRange: nil)
            : NSRange(location: 0, length: min(storage.length, 4000))
        let searchRange = NSRange(location: max(0, visibleChars.location), length: min(storage.length - max(0, visibleChars.location), visibleChars.length))

        var activeIDs = Set<Int>()
        storage.enumerateAttribute(TextFeatures.codeBlockIDAttribute, in: searchRange) { value, range, _ in
            guard let blockID = value as? Int, activeIDs.insert(blockID).inserted else { return }
            var fullRange = range
            _ = storage.attribute(TextFeatures.codeBlockIDAttribute, at: range.location, longestEffectiveRange: &fullRange, in: NSRange(location: 0, length: storage.length))
            let lang = (storage.attribute(TextFeatures.codeLanguageAttribute, at: fullRange.location, effectiveRange: nil) as? String) ?? ""
            let source = (storage.attribute(TextFeatures.codeSourceAttribute, at: fullRange.location, effectiveRange: nil) as? String) ?? ""
            guard !source.isEmpty else { return }
            let glyphRange = lm.glyphRange(forCharacterRange: fullRange, actualCharacterRange: nil)
            guard glyphRange.length > 0 else { return }
            let box = lm.boundingRect(forGlyphRange: glyphRange, in: tc).offsetBy(dx: origin.x, dy: origin.y)
            let overlay: CodeBlockHeaderOverlay
            if let existing = codeHeaderViews[blockID] {
                overlay = existing
            } else {
                let created = CodeBlockHeaderOverlay(language: lang) { [weak self] in
                    self?.copyCodeSource?(source)
                }
                addSubview(created)
                codeHeaderViews[blockID] = created
                overlay = created
            }
            overlay.applyColors(surface: codeBlockBadgeColor, border: codeBlockBorderColor, text: codeBlockMutedTextColor, accent: codeBlockAccentColor)
            let size = overlay.fittingSize
            let overlayWidth = min(max(60, ceil(size.width)), max(60, containerWidth - 16))
            let overlayHeight: CGFloat = 22
            let x = origin.x + max(8, containerWidth - overlayWidth - 8)
            let y = max(0, floor(box.minY - 2))
            overlay.frame = NSRect(x: floor(x), y: y, width: overlayWidth, height: overlayHeight)
            overlay.isHidden = false
        }
        for (id, view) in codeHeaderViews where !activeIDs.contains(id) {
            view.removeFromSuperview()
            codeHeaderViews.removeValue(forKey: id)
        }
    }
}

private final class CodeBlockHeaderOverlay: NSView {
    private let languageLabel = NSTextField(labelWithString: "")
    private let copyButton = NSButton(title: "复制", target: nil, action: nil)
    private let onCopy: () -> Void
    private var resetTimer: DispatchWorkItem?

    init(language: String, onCopy: @escaping () -> Void) {
        self.onCopy = onCopy
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = 5
        layer?.borderWidth = 0.5
        setAccessibilityIdentifier("CodeBlockHeaderOverlay")

        languageLabel.stringValue = language.isEmpty ? "" : language.uppercased()
        languageLabel.font = .monospacedSystemFont(ofSize: 10, weight: .medium)
        languageLabel.isHidden = language.isEmpty

        copyButton.isBordered = false
        copyButton.font = .systemFont(ofSize: 10.5, weight: .medium)
        copyButton.target = self
        copyButton.action = #selector(performCopy)
        copyButton.setAccessibilityIdentifier("CodeBlockCopyButton")
        copyButton.setAccessibilityLabel("复制代码块")
        copyButton.toolTip = "复制代码"

        let stack = NSStackView(views: language.isEmpty ? [copyButton] : [languageLabel, copyButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 6
        stack.edgeInsets = NSEdgeInsets(top: 2, left: 7, bottom: 2, right: 7)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func applyColors(surface: NSColor, border: NSColor, text: NSColor, accent: NSColor) {
        layer?.backgroundColor = surface.withAlphaComponent(0.92).cgColor
        layer?.borderColor = border.cgColor
        languageLabel.textColor = text
        copyButton.contentTintColor = accent
    }

    @objc private func performCopy() {
        onCopy()
        copyButton.title = "已复制"
        resetTimer?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.copyButton.title = "复制" }
        resetTimer = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.4, execute: task)
    }
}

private final class ZoomImageView: NSImageView {
    var zoom: ((CGFloat) -> Void)?
    var toggleFitActual: (() -> Void)?
    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.control) || event.modifierFlags.contains(.command) { zoom?(event.scrollingDeltaY > 0 ? 1.12 : 1 / 1.12) }
        else { super.scrollWheel(with: event) }
    }
    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { toggleFitActual?(); return }
        super.mouseDown(with: event)
    }
}

final class ReaderResourceWindow: NSWindowController {
    private let scroll = NSScrollView()
    private var imageView: ZoomImageView?
    private var originalSize = NSSize.zero
    private var factor: CGFloat = 1
    private var monitor: Any?
    init(image: NSImage, title: String) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 850, height: 650), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = title; win.isReleasedWhenClosed = false
        super.init(window: win); setup()
        let view = ZoomImageView(frame: NSRect(origin: .zero, size: image.size)); view.image = image; view.imageScaling = .scaleAxesIndependently
        originalSize = image.size; imageView = view; scroll.documentView = view
        view.zoom = { [weak self] delta in self?.scale(delta) }
        view.toggleFitActual = { [weak self] in
            guard let self else { return }
            if abs(self.factor - 1) < 0.04 { self.fit() } else { self.actual() }
        }
        let controls = NSStackView(); controls.orientation = .horizontal; controls.spacing = 8
        for (title, action) in [("适应窗口", #selector(fit)), ("解码尺寸", #selector(actual)), ("放大", #selector(zoomIn)), ("缩小", #selector(zoomOut)), ("复制位图", #selector(copyImage))] {
            controls.addArrangedSubview(NSButton(title: title, target: self, action: action))
        }
        controls.frame = NSRect(x: 12, y: 606, width: 810, height: 36); controls.autoresizingMask = [.width, .minYMargin]; win.contentView?.addSubview(controls)
        fit()
    }
    init(text: NSAttributedString, title: String) {
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 640), styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        win.title = title; win.isReleasedWhenClosed = false
        super.init(window: win); setup()
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 1800, height: 600)); view.isEditable = false
        view.textStorage?.setAttributedString(text); view.textContainerInset = NSSize(width: 20, height: 20)
        view.isHorizontallyResizable = false; view.isVerticallyResizable = true; view.textContainer?.containerSize = NSSize(width: 1760, height: CGFloat.greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = false; scroll.documentView = view
    }
    required init?(coder: NSCoder) { fatalError() }
    private func setup() {
        guard let win = window, let root = win.contentView else { return }
        scroll.frame = NSRect(x: 0, y: 0, width: root.bounds.width, height: root.bounds.height - 50); scroll.autoresizingMask = [.width, .height]
        scroll.hasHorizontalScroller = true; scroll.hasVerticalScroller = true; root.addSubview(scroll); win.center()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.window === self?.window && event.keyCode == 53 { self?.close(); return nil }; return event
        }
    }
    @objc private func fit() { factor = min(1, min(scroll.contentSize.width / max(1, originalSize.width), scroll.contentSize.height / max(1, originalSize.height))); resize() }
    @objc private func actual() { factor = 1; resize() }
    @objc private func zoomIn() { scale(1.25) }
    @objc private func zoomOut() { scale(0.8) }
    private func scale(_ delta: CGFloat) { factor = min(8, max(0.05, factor * delta)); resize() }
    private func resize() { imageView?.setFrameSize(NSSize(width: originalSize.width * factor, height: originalSize.height * factor)) }
    @objc private func copyImage() { if let image = imageView?.image { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([image]) } }
    deinit { if let monitor = monitor { NSEvent.removeMonitor(monitor) } }
}
