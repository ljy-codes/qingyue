import AppKit

struct ReaderPreferencesState: Equatable {
    var themeID: ReaderThemeID
    var dark: Bool
    var followSystem: Bool
    var showLineNumbers: Bool
    var wrapping: Bool
    var fontSize: CGFloat
    var readingFontName: String
    var readingLineSpacing: CGFloat
    var readingParagraphSpacing: CGFloat
    var readingWidth: CGFloat
    var iconTheme: AppIconTheme
    var readingRhythm: ReadingRhythm = .still
    var txtFontName: String = "PingFang SC"
    var writingWidth: CGFloat = 720
    var highlightCurrentLine: Bool = true
    var focusDimInactiveParagraphs: Bool = true
    var typewriterScrolling: Bool = false
    var autoHeadingStyling: Bool = true
    var showInsertionCursor: Bool = true
    var webSearchConfig: WebSearchConfig = .defaults

    static func defaults(dark: Bool) -> ReaderPreferencesState {
        ReaderPreferencesState(themeID: .classic, dark: dark, followSystem: true,
                               showLineNumbers: true, wrapping: true, fontSize: 14,
                               readingFontName: "PingFang SC", readingLineSpacing: 6,
                               readingParagraphSpacing: 13, readingWidth: 680, iconTheme: .sky,
                               readingRhythm: .still, txtFontName: "PingFang SC", writingWidth: 720,
                               highlightCurrentLine: true, focusDimInactiveParagraphs: true,
                               typewriterScrolling: false, autoHeadingStyling: true,
                               showInsertionCursor: true, webSearchConfig: .defaults)
    }
}

private func systemDarkAppearance() -> Bool {
    NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
}

private func preferencesLabel(_ text: String, size: CGFloat = 12, color: NSColor = .secondaryLabelColor) -> NSTextField {
    let field = NSTextField(wrappingLabelWithString: text)
    field.font = .systemFont(ofSize: size)
    field.textColor = color
    return field
}

private final class PreferencesContentView: NSView {
    var arrange: (() -> Void)?
    override var isFlipped: Bool { true }
    override func layout() { super.layout(); arrange?() }
}

private final class PreferencesFlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// These buttons show the actual theme roles, including its current light/dark
/// variant. The application palette itself remains the single source of color.
final class ThemeCardButton: NSButton {
    let themeID: ReaderThemeID
    var dark: Bool
    var selected: Bool { didSet { state = selected ? .on : .off; needsDisplay = true } }
    var onSelect: (() -> Void)?

    init(themeID: ReaderThemeID, dark: Bool, selected: Bool) {
        self.themeID = themeID
        self.dark = dark
        self.selected = selected
        super.init(frame: .zero)
        isBordered = false
        title = ""
        target = self
        action = #selector(selectTheme)
        state = selected ? .on : .off
        focusRingType = .exterior
        setAccessibilityLabel(themeID.label)
        setAccessibilityHelp(themeID.detail)
        setAccessibilityIdentifier("preferences-theme-" + themeID.rawValue)
        toolTip = themeID.detail
        setAccessibilityValue((dark ? "深色" : "浅色") + (selected ? "，已选中" : "，未选中"))
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func selectTheme() { onSelect?() }

    func update(dark: Bool, selected: Bool) {
        self.dark = dark
        self.selected = selected
        setAccessibilityValue((dark ? "深色" : "浅色") + (selected ? "，已选中" : "，未选中"))
        needsDisplay = true
    }

    var detailColor: NSColor {
        let theme = ReaderTheme(id: themeID, dark: dark)
        // Preserve the confirmed classic card; the refreshed cards keep their
        // description readable when their selected surface changes.
        if themeID == .classic { return theme.muted }
        return theme.muted.readerEnsureContrast(against: selected ? theme.selection : theme.panel, target: 4.5)
    }

    override func draw(_ dirtyRect: NSRect) {
        let theme = ReaderTheme(id: themeID, dark: dark)
        let rect = bounds.insetBy(dx: 1, dy: 1)
        let path = NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8)
        (selected ? theme.selection : theme.panel).setFill(); path.fill()
        (selected ? theme.accent : theme.border).setStroke()
        path.lineWidth = selected ? 2 : 1; path.stroke()
        let swatches = themeID.swatches(dark: dark).map { NSColor(hex: $0) }
        let swatchWidth = max(1, (bounds.width - 24) / CGFloat(swatches.count))
        for (index, color) in swatches.enumerated() {
            color.setFill()
            NSBezierPath(roundedRect: NSRect(x: 12 + CGFloat(index) * swatchWidth,
                                            y: bounds.height - 25, width: swatchWidth - 2, height: 13),
                         xRadius: 3, yRadius: 3).fill()
        }
        NSAttributedString(string: themeID.label, attributes: [
            .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: theme.text
        ]).draw(at: NSPoint(x: 12, y: 27))
        NSAttributedString(string: themeID.detail, attributes: [
            .font: NSFont.systemFont(ofSize: 10), .foregroundColor: detailColor
        ]).draw(in: NSRect(x: 12, y: 6, width: max(1, bounds.width - 24), height: 15))
    }
}

private final class PreferencesThemeGrid: NSView {
    var cards: [ThemeCardButton] = []
    var heightConstraint: NSLayoutConstraint?
    override var isFlipped: Bool { true }
    override func layout() {
        super.layout()
        let gap: CGFloat = 8
        let columns = bounds.width >= 260 ? 2 : 1
        let rows = (cards.count + columns - 1) / columns
        let requiredHeight = max(72, CGFloat(rows * 80 - 8))
        if heightConstraint?.constant != requiredHeight { heightConstraint?.constant = requiredHeight }
        let width = max(1, (bounds.width - CGFloat(columns - 1) * gap) / CGFloat(columns))
        for (index, card) in cards.enumerated() {
            card.frame = NSRect(x: CGFloat(index % columns) * (width + gap),
                                y: CGFloat(index / columns) * 80, width: width, height: 72)
        }
    }
}

private final class PreferencesIconButton: NSButton {
    let iconTheme: AppIconTheme
    var selected = false { didSet { state = selected ? .on : .off; needsDisplay = true } }
    var theme = ReaderTheme(id: .classic, dark: false) { didSet { needsDisplay = true } }
    var onSelect: (() -> Void)?
    private let originalImage: NSImage?

    init(_ icon: AppIconTheme) {
        iconTheme = icon
        originalImage = AppIconTheme.load(icon)
        super.init(frame: .zero)
        title = ""; isBordered = false
        target = self; action = #selector(selectIcon)
        focusRingType = .exterior
        setAccessibilityLabel(icon.label)
        setAccessibilityIdentifier("preferences-icon-" + icon.rawValue.lowercased())
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    @objc private func selectIcon() { onSelect?() }
    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 8, yRadius: 8)
        (selected ? theme.selection : theme.panel).setFill(); shape.fill()
        (selected ? theme.accent : theme.border).setStroke(); shape.lineWidth = selected ? 2 : 1; shape.stroke()
        originalImage?.draw(in: NSRect(x: (bounds.width - 64) / 2, y: 32, width: 64, height: 64),
                            from: .zero, operation: .sourceOver, fraction: 1)
        let title = NSAttributedString(string: iconTheme.label, attributes: [
            .font: NSFont.systemFont(ofSize: 12), .foregroundColor: theme.text
        ])
        title.draw(at: NSPoint(x: (bounds.width - title.size().width) / 2, y: 11))
    }
}

/// One read-only document viewport, shared by the Reading / JSON selector.
/// Its content uses the same Markdown renderer and JSON highlighter as files.
final class ThemePreviewPanel: NSView {
    let textView = ReadingTextView(frame: NSRect(x: 0, y: 0, width: 320, height: 300))
    let scrollView = NSScrollView()
    let imageCard: NSImageView? = NSImageView()
    private var theme = ReaderTheme(id: .classic, dark: false)
    private var showsImage = true
    private var readingWidth: CGFloat = 680
    private var layingOutText = false
    override var isFlipped: Bool { true }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.cornerRadius = 10; layer?.masksToBounds = true; layer?.borderWidth = 1
        setAccessibilityLabel("设置预览")
        setAccessibilityIdentifier("preferences-preview")
        textView.isEditable = false; textView.isSelectable = true
        textView.setAccessibilityLabel("设置预览正文")
        textView.setAccessibilityIdentifier("preferences-preview-text")
        textView.drawsBackground = true
        textView.textContainerInset = NSSize(width: 22, height: 20)
        textView.isVerticallyResizable = true; textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 276, height: CGFloat.greatestFiniteMagnitude)
        scrollView.hasVerticalScroller = true; scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay; scrollView.drawsBackground = true; scrollView.borderType = .noBorder
        scrollView.documentView = textView
        scrollView.setAccessibilityLabel("设置预览滚动区域")
        addSubview(scrollView)
        if let imageCard {
            imageCard.imageScaling = .scaleProportionallyUpOrDown
            imageCard.wantsLayer = true; imageCard.layer?.cornerRadius = 8; imageCard.layer?.masksToBounds = true
            imageCard.setAccessibilityLabel("阅读预览图表：四周阅读时间")
            textView.addSubview(imageCard)
        }
    }
    convenience init() { self.init(frame: .zero) }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func update(theme: ReaderTheme, attributed: NSAttributedString, showsImage: Bool, readingWidth: CGFloat) {
        self.theme = theme; self.showsImage = showsImage; self.readingWidth = readingWidth
        textView.textStorage?.setAttributedString(attributed)
        // Setting textColor after attributed content would erase JSON colors.
        textView.backgroundColor = theme.editor
        textView.codeBlockSurfaceColor = theme.muted.withAlphaComponent(theme.dark ? 0.14 : 0.08)
        textView.codeBlockBorderColor = theme.border.withAlphaComponent(0.55)
        textView.codeBlockMutedTextColor = theme.muted
        textView.codeBlockAccentColor = theme.accentText
        textView.selectedTextAttributes = [.backgroundColor: theme.selection, .foregroundColor: theme.text]
        textView.linkTextAttributes = [.foregroundColor: theme.accentText]
        scrollView.backgroundColor = theme.editor
        imageCard?.isHidden = !showsImage
        imageCard?.image = showsImage ? Self.sampleImage(theme: theme) : nil
        layer?.backgroundColor = theme.editor.cgColor; layer?.borderColor = theme.border.cgColor
        needsLayout = true; needsDisplay = true
    }

    override func layout() {
        super.layout()
        guard !layingOutText else { return }
        layingOutText = true
        defer { layingOutText = false }
        scrollView.frame = bounds.insetBy(dx: 1, dy: 1)
        scrollView.tile()
        guard let container = textView.textContainer, let manager = textView.layoutManager else { return }
        let width = max(1, scrollView.contentSize.width)
        let textWidth = showsImage ? min(max(1, width - 44), readingWidth) : max(1, width - 32)
        let inset = max(showsImage ? 22 : 16, (width - textWidth) / 2)
        textView.textContainerInset = NSSize(width: inset, height: 20)
        textView.setFrameSize(NSSize(width: width, height: max(1, scrollView.contentSize.height)))
        container.containerSize = NSSize(width: textWidth, height: CGFloat.greatestFiniteMagnitude)
        manager.ensureLayout(for: container)
        let textBottom = ceil(manager.usedRect(for: container).maxY) + 20
        let cardHeight = min(160, max(96, textWidth * 0.42))
        imageCard?.frame = NSRect(x: inset, y: textBottom + 14, width: textWidth, height: cardHeight)
        let height = textBottom + (showsImage ? cardHeight + 34 : 20)
        textView.setFrameSize(NSSize(width: width, height: max(scrollView.contentSize.height, height)))
    }

    /// Offline sample data; original user documents and remote images are not
    /// opened while editing appearance settings.
    private static func sampleImage(theme: ReaderTheme) -> NSImage {
        let size = NSSize(width: 640, height: 220)
        let image = NSImage(size: size)
        image.lockFocus()
        theme.panel.setFill(); NSRect(origin: .zero, size: size).fill()
        let title = NSAttributedString(string: "四周阅读时间", attributes: [
            .font: NSFont.systemFont(ofSize: 18, weight: .medium), .foregroundColor: theme.text
        ])
        title.draw(at: NSPoint(x: 24, y: 176))
        for (index, value) in [CGFloat(54), 86, 118, 98].enumerated() {
            let x = 58 + CGFloat(index) * 143
            theme.accent.setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 38, width: 74, height: value), xRadius: 5, yRadius: 5).fill()
            NSAttributedString(string: "第\(index + 1)周", attributes: [
                .font: NSFont.systemFont(ofSize: 14), .foregroundColor: theme.muted
            ]).draw(at: NSPoint(x: x + 14, y: 12))
        }
        image.unlockFocus()
        return image
    }
}

final class PreferencesWindowController: NSWindowController, NSWindowDelegate {
    /// Called once when Apply commits the draft. Preview, Cancel, and closing
    /// the window never write preferences or change the application icon.
    var onChange: ((ReaderPreferencesState) -> Void)?
    private var state: ReaderPreferencesState
    private var enteredState: ReaderPreferencesState
    private weak var entryWindow: NSWindow?
    private weak var entryResponder: NSResponder?
    private let root = PreferencesContentView()
    private let categoryPanel = PreferencesFlippedView()
    private let header = preferencesLabel("阅读排版", size: 22)
    private let subtitle = preferencesLabel("调整阅读习惯，在右侧查看效果。", size: 12)
    private let parameterScroll = NSScrollView()
    private let parameterDocument = PreferencesFlippedView()
    private let parameters = NSStackView()
    private let readingGroup = NSStackView()
    private let themeGroup = NSStackView()
    private let iconGroup = NSStackView()
    private let searchGroup = NSStackView()
    private let searchEngineListStack = NSStackView()
    private let defaultSearchPopup = NSPopUpButton()
    private let customSearchNameField = NSTextField()
    private let customSearchURLField = NSTextField()
    private let customSearchFeedback = preferencesLabel("", size: 11)
    private let addCustomSearchButton = NSButton(title: "添加搜索引擎", target: nil, action: nil)
    private let resetSearchButton = NSButton(title: "恢复默认引擎", target: nil, action: nil)
    private let preview = ThemePreviewPanel()
    private let previewTitle = preferencesLabel("效果预览", size: 13)
    private let previewMode = NSSegmentedControl(labels: ["阅读", "JSON"], trackingMode: .selectOne, target: nil, action: nil)
    private let paneMode = NSSegmentedControl(labels: ["参数", "预览"], trackingMode: .selectOne, target: nil, action: nil)
    private let footer = NSView()
    private let footerRule = NSView()
    private let draftLabel = preferencesLabel("更改仅在点击应用后保存", size: 11)
    private var sectionButtons: [NSButton] = []
    private var sectionDescriptions: [NSTextField] = []
    private var themeCards: [ThemeCardButton] = []
    private var iconButtons: [PreferencesIconButton] = []
    private let themeGrid = PreferencesThemeGrid()
    private var themedLabels: [NSTextField] = []
    private let lineNumbersCheck = NSButton(checkboxWithTitle: "显示行号", target: nil, action: nil)
    private let wrappingCheck = NSButton(checkboxWithTitle: "自动换行", target: nil, action: nil)
    private let currentLineCheck = NSButton(checkboxWithTitle: "当前行高亮提示", target: nil, action: nil)
    private let autoHeadingCheck = NSButton(checkboxWithTitle: "TXT 自动标题化显示（放大与着色）", target: nil, action: nil)
    private let insertionCursorCheck = NSButton(checkboxWithTitle: "显示输入光标（竖线）", target: nil, action: nil)
    private let focusDimCheck = NSButton(checkboxWithTitle: "专注时淡化非当前段落", target: nil, action: nil)
    private let typewriterCheck = NSButton(checkboxWithTitle: "打字机滚动（光标行居中）", target: nil, action: nil)
    private let followSystemCheck = NSButton(checkboxWithTitle: "跟随系统外观", target: nil, action: nil)
    private let darkCheck = NSButton(checkboxWithTitle: "深色外观", target: nil, action: nil)
    private let themePopup = NSPopUpButton()
    private let iconPopup = NSPopUpButton()
    private let fontSizePopup = NSPopUpButton()
    private let fontPopup = NSPopUpButton()
    private let txtFontPopup = NSPopUpButton()
    private let writingWidthPopup = NSPopUpButton()
    private let spacingPopup = NSPopUpButton()
    private let paragraphPopup = NSPopUpButton()
    private let widthPopup = NSPopUpButton()
    private let rhythmPopup = NSPopUpButton()
    private let applyButton = NSButton(title: "应用", target: nil, action: nil)
    private let cancelButton = NSButton(title: "取消", target: nil, action: nil)
    private let resetButton = NSButton(title: "恢复默认", target: nil, action: nil)
    private var selectedSection = 0
    private var applyingState = false
    private var committing = false

    init(state: ReaderPreferencesState) {
        self.state = state; enteredState = state
        let visible = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let contentSize = NSSize(width: min(960, visible.width), height: min(660, max(440, visible.height - 28)))
        let panel = NSWindow(contentRect: NSRect(origin: .zero, size: contentSize),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        panel.title = "轻阅设置"
        panel.minSize = NSSize(width: min(720, visible.width), height: min(480, visible.height))
        panel.isReleasedWhenClosed = false; panel.tabbingMode = .disallowed
        super.init(window: panel)
        panel.delegate = self
        buildInterface()
        update(state: state)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func buildInterface() {
        window?.contentView = root
        root.arrange = { [weak self] in self?.arrange() }
        root.setAccessibilityIdentifier("preferences-content")
        for view in [categoryPanel, header, subtitle, parameterScroll, previewTitle, previewMode, preview, paneMode, footer] {
            root.addSubview(view)
        }
        categoryPanel.wantsLayer = true
        let appTitle = preferencesLabel("设置", size: 16)
        appTitle.font = .systemFont(ofSize: 16, weight: .semibold)
        appTitle.frame = NSRect(x: 16, y: 18, width: 96, height: 24)
        categoryPanel.addSubview(appTitle)
        themedLabels.append(appTitle)
        let names = ["阅读排版", "主题外观", "应用图标", "网页搜索"]
        let details = ["字体与阅读节奏", "四套阅读主题", "四款原始图标", "引擎与自定义 AI"]
        let keys = ["reading", "theme", "icon", "search"]
        for index in names.indices {
            let button = NSButton(title: names[index], target: self, action: #selector(changeSection(_:)))
            button.tag = index; button.isBordered = false; button.alignment = .left
            button.font = .systemFont(ofSize: 13, weight: .medium)
            button.frame = NSRect(x: 10, y: 65 + CGFloat(index) * 71, width: 108, height: 32)
            button.wantsLayer = true; button.layer?.cornerRadius = 6
            button.setAccessibilityIdentifier("preferences-section-" + keys[index])
            categoryPanel.addSubview(button); sectionButtons.append(button)
            let detail = preferencesLabel(details[index], size: 10)
            detail.frame = NSRect(x: 18, y: 99 + CGFloat(index) * 71, width: 100, height: 19)
            categoryPanel.addSubview(detail); sectionDescriptions.append(detail)
        }
        header.font = .systemFont(ofSize: 22, weight: .semibold)
        parameterScroll.documentView = parameterDocument
        parameterScroll.hasVerticalScroller = true; parameterScroll.autohidesScrollers = true
        parameterScroll.drawsBackground = false; parameterScroll.borderType = .noBorder
        parameterScroll.setAccessibilityIdentifier("preferences-parameters-scroll")
        parameters.orientation = .vertical; parameters.alignment = .leading; parameters.spacing = 0
        parameters.translatesAutoresizingMaskIntoConstraints = false
        parameterDocument.addSubview(parameters)
        parameterDocument.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            parameterDocument.widthAnchor.constraint(equalTo: parameterScroll.contentView.widthAnchor),
            parameters.leadingAnchor.constraint(equalTo: parameterDocument.leadingAnchor),
            parameters.trailingAnchor.constraint(equalTo: parameterDocument.trailingAnchor, constant: -8),
            parameters.topAnchor.constraint(equalTo: parameterDocument.topAnchor, constant: 2),
            parameters.bottomAnchor.constraint(equalTo: parameterDocument.bottomAnchor, constant: -16)
        ])
        for group in [readingGroup, themeGroup, iconGroup, searchGroup] {
            group.orientation = .vertical; group.alignment = .leading; group.spacing = 14
            parameters.addArrangedSubview(group)
            group.widthAnchor.constraint(equalTo: parameters.widthAnchor).isActive = true
        }
        configurePopup(fontSizePopup, titles: (10...30).map(String.init), label: "字号", key: "font-size")
        configurePopup(fontPopup, titles: ["苹方", "宋体", "系统字体"], label: "阅读字体", key: "font")
        configurePopup(spacingPopup, titles: ["紧凑 · 2", "舒适 · 6", "宽松 · 11"], label: "阅读行距", key: "line-spacing")
        configurePopup(paragraphPopup, titles: ["无段距", "紧凑 · 6", "标准 · 13", "宽松 · 24"], label: "段间距", key: "paragraph-spacing")
        configurePopup(widthPopup, titles: ["紧凑 · 520", "标准 · 680", "宽 · 840", "全宽"], label: "阅读版心", key: "width")
        configurePopup(txtFontPopup, titles: ["苹方（正文）", "宋体（书卷）", "霞鹜文楷 / 楷体", "等宽字体"], label: "TXT 正文字体", key: "txt-font")
        configurePopup(writingWidthPopup, titles: ["紧凑 · 600", "标准 · 720", "宽 · 860", "全宽"], label: "TXT 写作版心", key: "writing-width")
        configurePopup(rhythmPopup, titles: ["静读", "编织", "纸感"], label: "阅读节奏", key: "rhythm")
        configurePopup(themePopup, titles: ReaderThemeID.allCases.map(\.label), label: "外观主题", key: "theme")
        configurePopup(iconPopup, titles: AppIconTheme.allCases.map(\.label), label: "应用图标", key: "icon")
        addRow("阅读节奏", control: rhythmPopup, to: readingGroup)
        let rhythmDetail = preferencesLabel("静读与编织保留自定排版；纸感使用宋体与疏朗行距。", size: 11)
        themedLabels.append(rhythmDetail); readingGroup.addArrangedSubview(rhythmDetail)
        addRow("阅读字体", control: fontPopup, to: readingGroup)
        addRow("字号", control: fontSizePopup, to: readingGroup)
        addRow("行距", control: spacingPopup, to: readingGroup)
        addRow("段间距", control: paragraphPopup, to: readingGroup)
        addRow("阅读版心", control: widthPopup, to: readingGroup)
        let editingLabel = preferencesLabel("TXT 写作与编辑显示", size: 13)
        editingLabel.font = .systemFont(ofSize: 13, weight: .semibold)
        themedLabels.append(editingLabel); readingGroup.addArrangedSubview(editingLabel)
        addRow("TXT 字体", control: txtFontPopup, to: readingGroup)
        addRow("写作版心", control: writingWidthPopup, to: readingGroup)
        for check in [lineNumbersCheck, wrappingCheck, currentLineCheck, autoHeadingCheck, insertionCursorCheck, focusDimCheck, typewriterCheck, followSystemCheck, darkCheck] {
            check.font = .systemFont(ofSize: 12); check.target = self; check.action = #selector(settingsChanged(_:))
        }
        lineNumbersCheck.setAccessibilityIdentifier("preferences-line-numbers")
        wrappingCheck.setAccessibilityIdentifier("preferences-wrapping")
        currentLineCheck.setAccessibilityIdentifier("preferences-current-line")
        autoHeadingCheck.setAccessibilityIdentifier("preferences-auto-heading")
        insertionCursorCheck.setAccessibilityIdentifier("preferences-insertion-cursor")
        focusDimCheck.setAccessibilityIdentifier("preferences-focus-dim")
        typewriterCheck.setAccessibilityIdentifier("preferences-typewriter")
        followSystemCheck.setAccessibilityIdentifier("preferences-follow-system")
        darkCheck.setAccessibilityIdentifier("preferences-dark")
        readingGroup.addArrangedSubview(lineNumbersCheck); readingGroup.addArrangedSubview(wrappingCheck)
        readingGroup.addArrangedSubview(currentLineCheck); readingGroup.addArrangedSubview(autoHeadingCheck)
        readingGroup.addArrangedSubview(insertionCursorCheck); readingGroup.addArrangedSubview(focusDimCheck)
        readingGroup.addArrangedSubview(typewriterCheck)
        themeGroup.addArrangedSubview(followSystemCheck); themeGroup.addArrangedSubview(darkCheck)
        addRow("当前主题", control: themePopup, to: themeGroup)
        themeGrid.translatesAutoresizingMaskIntoConstraints = false
        let themeGridHeight = themeGrid.heightAnchor.constraint(equalToConstant: 152)
        themeGrid.heightConstraint = themeGridHeight
        themeGridHeight.isActive = true
        for id in ReaderThemeID.allCases {
            let card = ThemeCardButton(themeID: id, dark: effectiveDark, selected: id == state.themeID)
            card.onSelect = { [weak self] in self?.state.themeID = id; self?.refreshUI() }
            themeGrid.addSubview(card); themeCards.append(card)
        }
        themeGrid.cards = themeCards; themeGroup.addArrangedSubview(themeGrid)
        let iconDescription = preferencesLabel("应用到 Dock 与窗口图标，保留图标原始颜色。", size: 11)
        themedLabels.append(iconDescription); iconGroup.addArrangedSubview(iconDescription)
        for rowIndex in 0..<2 {
            let row = NSStackView(); row.orientation = .horizontal; row.distribution = .fillEqually; row.spacing = 8
            for icon in AppIconTheme.allCases[(rowIndex * 2)..<(rowIndex * 2 + 2)] {
                let button = PreferencesIconButton(icon)
                button.heightAnchor.constraint(equalToConstant: 112).isActive = true
                button.onSelect = { [weak self] in self?.state.iconTheme = icon; self?.refreshUI() }
                row.addArrangedSubview(button); iconButtons.append(button)
            }
            iconGroup.addArrangedSubview(row)
        }
        addRow("应用图标", control: iconPopup, to: iconGroup)

        // Search engines section
        defaultSearchPopup.font = .systemFont(ofSize: 12)
        defaultSearchPopup.target = self
        defaultSearchPopup.action = #selector(defaultSearchEngineChanged(_:))
        defaultSearchPopup.setAccessibilityLabel("默认搜索引擎")
        defaultSearchPopup.setAccessibilityIdentifier("preferences-default-search")
        addRow("默认引擎", control: defaultSearchPopup, to: searchGroup)
        let searchHint = preferencesLabel("右键选中文本时直接调用默认引擎，也可从子菜单切换其他引擎或自定义 AI 搜索。", size: 11)
        themedLabels.append(searchHint); searchGroup.addArrangedSubview(searchHint)
        searchEngineListStack.orientation = .vertical
        searchEngineListStack.alignment = .leading
        searchEngineListStack.spacing = 6
        searchGroup.addArrangedSubview(searchEngineListStack)
        let customHeader = preferencesLabel("添加自定义搜索 / AI 入口", size: 12)
        customHeader.font = .systemFont(ofSize: 12, weight: .semibold)
        themedLabels.append(customHeader); searchGroup.addArrangedSubview(customHeader)
        customSearchNameField.placeholderString = "名称，如 Perplexity / ChatGPT"
        customSearchNameField.font = .systemFont(ofSize: 12)
        customSearchNameField.setAccessibilityIdentifier("preferences-custom-search-name")
        customSearchURLField.placeholderString = "URL 模板，含 {query}（不填则自动复制选区并打开）"
        customSearchURLField.font = .systemFont(ofSize: 12)
        customSearchURLField.setAccessibilityIdentifier("preferences-custom-search-url")
        searchGroup.addArrangedSubview(customSearchNameField)
        searchGroup.addArrangedSubview(customSearchURLField)
        addCustomSearchButton.bezelStyle = .rounded; addCustomSearchButton.font = .systemFont(ofSize: 12)
        addCustomSearchButton.target = self; addCustomSearchButton.action = #selector(addCustomSearchEngine)
        addCustomSearchButton.setAccessibilityIdentifier("preferences-custom-search-add")
        resetSearchButton.bezelStyle = .rounded; resetSearchButton.font = .systemFont(ofSize: 12)
        resetSearchButton.target = self; resetSearchButton.action = #selector(resetSearchEngines)
        resetSearchButton.setAccessibilityIdentifier("preferences-custom-search-reset")
        let searchBtnRow = NSStackView(views: [addCustomSearchButton, resetSearchButton])
        searchBtnRow.orientation = .horizontal; searchBtnRow.spacing = 8
        searchGroup.addArrangedSubview(searchBtnRow)
        customSearchFeedback.isHidden = true
        searchGroup.addArrangedSubview(customSearchFeedback)

        // NSStackView accepts edge/center alignment, not the width attribute.
        // Explicit widths keep every section at the leading edge on resize,
        // make descriptions wrap, and give the theme/icon grids real columns.
        for group in [readingGroup, themeGroup, iconGroup, searchGroup] {
            for view in group.arrangedSubviews {
                view.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
            }
        }
        previewTitle.font = .systemFont(ofSize: 13, weight: .semibold)
        previewMode.selectedSegment = 0; previewMode.target = self; previewMode.action = #selector(changePreview)
        previewMode.setAccessibilityLabel("预览模式"); previewMode.setAccessibilityIdentifier("preferences-preview-mode")
        paneMode.selectedSegment = 0; paneMode.target = self; paneMode.action = #selector(changePane)
        paneMode.setAccessibilityLabel("参数与预览"); paneMode.setAccessibilityIdentifier("preferences-pane-mode")
        footer.wantsLayer = true; footerRule.wantsLayer = true
        footer.addSubview(footerRule); footer.addSubview(draftLabel)
        for (button, action, key) in [(applyButton, #selector(applyPreferences), "apply"),
                                      (cancelButton, #selector(cancelPreferences), "cancel"),
                                      (resetButton, #selector(restoreDefaults), "reset")] {
            button.bezelStyle = .rounded; button.font = .systemFont(ofSize: 12)
            button.target = self; button.action = action
            button.setAccessibilityIdentifier("preferences-" + key)
            footer.addSubview(button)
        }
        applyButton.keyEquivalent = "\r"; cancelButton.keyEquivalent = "\u{1b}"
    }

    private func configurePopup(_ popup: NSPopUpButton, titles: [String], label: String, key: String) {
        popup.addItems(withTitles: titles); popup.font = .systemFont(ofSize: 12)
        popup.target = self; popup.action = #selector(settingsChanged(_:))
        popup.setAccessibilityLabel(label); popup.setAccessibilityIdentifier("preferences-" + key)
    }

    private func addRow(_ title: String, control: NSView, to group: NSStackView) {
        let label = preferencesLabel(title, size: 12)
        label.widthAnchor.constraint(equalToConstant: 76).isActive = true
        themedLabels.append(label)
        let row = NSStackView(views: [label, control])
        row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 10
        control.setContentHuggingPriority(.defaultLow, for: .horizontal)
        control.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        group.addArrangedSubview(row)
    }

    private var effectiveDark: Bool { state.followSystem ? systemDarkAppearance() : state.dark }

    private func arrange() {
        let width = root.bounds.width, height = root.bounds.height
        let rail: CGFloat = 128, gap: CGFloat = 20, footerHeight: CGFloat = 58
        categoryPanel.frame = NSRect(x: 0, y: 0, width: rail, height: max(1, height - footerHeight))
        let x = rail + gap, available = max(1, width - x - gap)
        header.frame = NSRect(x: x, y: 21, width: available, height: 30)
        subtitle.frame = NSRect(x: x, y: 57, width: available, height: 34)
        let compact = width < 900
        paneMode.isHidden = !compact
        paneMode.frame = NSRect(x: x, y: 98, width: min(240, available), height: 28)
        let top: CGFloat = compact ? 140 : 105
        let bodyHeight = max(1, height - footerHeight - top - 18)
        let showParameters = !compact || paneMode.selectedSegment == 0
        let showPreview = !compact || paneMode.selectedSegment == 1
        parameterScroll.isHidden = !showParameters
        preview.isHidden = !showPreview; previewMode.isHidden = !showPreview; previewTitle.isHidden = !showPreview
        let parameterWidth: CGFloat = compact ? available : 304
        parameterScroll.frame = NSRect(x: x, y: top, width: parameterWidth, height: bodyHeight)
        let previewX = compact ? x : x + parameterWidth + gap
        let previewWidth = compact ? available : max(1, available - parameterWidth - gap)
        previewTitle.frame = NSRect(x: previewX, y: top + 5, width: max(1, previewWidth - 144), height: 22)
        previewMode.frame = NSRect(x: previewX + max(0, previewWidth - 138), y: top, width: min(138, previewWidth), height: 28)
        preview.frame = NSRect(x: previewX, y: top + 40, width: previewWidth, height: max(1, bodyHeight - 40))
        footer.frame = NSRect(x: 0, y: height - footerHeight, width: width, height: footerHeight)
        footerRule.frame = NSRect(x: 0, y: footerHeight - 1, width: width, height: 1)
        resetButton.frame = NSRect(x: 16, y: 15, width: 88, height: 28)
        applyButton.frame = NSRect(x: width - 98, y: 15, width: 78, height: 28)
        cancelButton.frame = NSRect(x: width - 186, y: 15, width: 78, height: 28)
        draftLabel.frame = NSRect(x: rail + gap, y: 19, width: max(1, width - rail - gap - 205), height: 19)
        themeGrid.needsLayout = true; preview.needsLayout = true
    }

    private func refreshUI() {
        applyingState = true
        defer { applyingState = false }
        let theme = ReaderTheme(id: state.themeID, dark: effectiveDark)
        window?.appearance = NSAppearance(named: effectiveDark ? .darkAqua : .aqua)
        window?.backgroundColor = theme.window
        categoryPanel.layer?.backgroundColor = theme.panel.cgColor
        footer.layer?.backgroundColor = theme.window.cgColor; footerRule.layer?.backgroundColor = theme.border.cgColor
        for label in themedLabels + sectionDescriptions + [subtitle, draftLabel] { label.textColor = theme.muted }
        header.textColor = theme.text; previewTitle.textColor = theme.text
        for (index, button) in sectionButtons.enumerated() {
            button.contentTintColor = index == selectedSection ? theme.accentText : theme.text
            button.layer?.backgroundColor = (index == selectedSection ? theme.selection : theme.panel).cgColor
            button.state = index == selectedSection ? .on : .off
        }
        let titles = ["阅读排版", "主题外观", "应用图标", "网页搜索"]
        let descriptions = [
            "调整字体、版心和阅读节奏。更改先在预览中呈现。",
            "选择熟悉的配色，明暗外观使用同一套主题角色。",
            "从四款原始图标中选择，点击应用后更新。",
            "自定义默认搜索引擎，支持谷歌、维基百科、百度、夸克以及任意 AI 搜索链接。"
        ]
        header.stringValue = titles[selectedSection]; subtitle.stringValue = descriptions[selectedSection]
        readingGroup.isHidden = selectedSection != 0
        themeGroup.isHidden = selectedSection != 1
        iconGroup.isHidden = selectedSection != 2
        searchGroup.isHidden = selectedSection != 3
        for card in themeCards { card.update(dark: effectiveDark, selected: card.themeID == state.themeID) }
        for button in iconButtons { button.theme = theme; button.selected = button.iconTheme == state.iconTheme }
        lineNumbersCheck.state = state.showLineNumbers ? .on : .off
        wrappingCheck.state = state.wrapping ? .on : .off
        currentLineCheck.state = state.highlightCurrentLine ? .on : .off
        autoHeadingCheck.state = state.autoHeadingStyling ? .on : .off
        insertionCursorCheck.state = state.showInsertionCursor ? .on : .off
        focusDimCheck.state = state.focusDimInactiveParagraphs ? .on : .off
        typewriterCheck.state = state.typewriterScrolling ? .on : .off
        refreshSearchSectionUI(theme: theme)
        followSystemCheck.state = state.followSystem ? .on : .off
        darkCheck.state = effectiveDark ? .on : .off; darkCheck.isEnabled = !state.followSystem
        themePopup.selectItem(at: ReaderThemeID.allCases.firstIndex(of: state.themeID) ?? 0)
        iconPopup.selectItem(at: AppIconTheme.allCases.firstIndex(of: state.iconTheme) ?? 0)
        fontSizePopup.selectItem(withTitle: String(Int(state.fontSize)))
        fontPopup.selectItem(at: state.readingFontName == "Songti SC" ? 1 : state.readingFontName == "system" ? 2 : 0)
        let txtFonts = ["PingFang SC", "Songti SC", "LXGW WenKai", "monospaced"]
        txtFontPopup.selectItem(at: txtFonts.firstIndex(of: state.txtFontName) ?? 0)
        selectPreservingCustom(writingWidthPopup, value: state.writingWidth, options: [600, 720, 860, 1_000_000])
        selectPreservingCustom(spacingPopup, value: state.readingLineSpacing, options: [2, 6, 11])
        selectPreservingCustom(paragraphPopup, value: state.readingParagraphSpacing, options: [0, 6, 13, 24])
        selectPreservingCustom(widthPopup, value: state.readingWidth, options: [520, 680, 840, 1_000_000])
        rhythmPopup.selectItem(at: ReadingRhythm.allCases.firstIndex(of: state.readingRhythm) ?? 0)
        applyButton.contentTintColor = theme.accentText
        draftLabel.stringValue = state == enteredState ? "更改仅在点击应用后保存" : "有尚未应用的更改"
        refreshPreview(theme: theme)
        root.needsLayout = true
    }

    private func selectPreservingCustom(_ popup: NSPopUpButton, value: CGFloat, options: [CGFloat]) {
        while popup.numberOfItems > options.count { popup.removeItem(at: popup.numberOfItems - 1) }
        if let index = options.firstIndex(where: { abs($0 - value) < 0.1 }) { popup.selectItem(at: index) }
        else { popup.addItem(withTitle: "自定 · \(Int(value))"); popup.selectItem(at: options.count) }
    }

    private func refreshPreview(theme: ReaderTheme) {
        let reading = previewMode.selectedSegment == 0
        if reading {
            let paper = state.readingRhythm == .ink
            let sample = "# 在山中喝茶\n清晨的雾还未散，竹叶在窗外轻轻翻动。\n\n> 阅读不是逃离，而是把注意力还给当下。\n\n`let focus = true`\n\n把喜欢的句子留下，也为新的想法留一点空白。"
            let document = ReadingDocument.build(text: sample, kind: .markdown, palette: theme.palette,
                                                 fontSize: state.fontSize,
                                                 readingFontName: paper ? "Songti SC" : state.readingFontName,
                                                 lineSpacing: paper ? 10 : state.readingLineSpacing,
                                                 paragraphSpacing: paper ? 18 : state.readingParagraphSpacing)
            let result = NSMutableAttributedString(attributedString: document.attributedText)
            if result.string.hasSuffix("\n") { result.deleteCharacters(in: NSRange(location: result.length - 1, length: 1)) }
            preview.update(theme: theme, attributed: result, showsImage: true, readingWidth: paper ? 680 : state.readingWidth)
        } else {
            let accent = ReaderThemeCatalog.definition(for: state.themeID, dark: effectiveDark).accent
            let code = "{\n  \"theme\": \"\(state.themeID.label)\",\n  \"accent\": \"#\(String(format: "%06X", accent))\",\n  \"reading\": true,\n  \"fontSize\": \(Int(state.fontSize)),\n  \"rhythm\": \"\(state.readingRhythm.rawValue)\"\n}\n"
            let font = NSFont.monospacedSystemFont(ofSize: state.fontSize, weight: .regular)
            let storage = NSTextStorage(string: code, attributes: [.font: font, .foregroundColor: theme.text])
            TextFeatures.highlight(storage, kind: .json, palette: theme.palette, font: font)
            preview.update(theme: theme, attributed: storage, showsImage: false, readingWidth: state.readingWidth)
        }
    }

    @objc private func settingsChanged(_ sender: NSControl) {
        guard !applyingState else { return }
        if sender === lineNumbersCheck { state.showLineNumbers = lineNumbersCheck.state == .on }
        else if sender === wrappingCheck { state.wrapping = wrappingCheck.state == .on }
        else if sender === currentLineCheck { state.highlightCurrentLine = currentLineCheck.state == .on }
        else if sender === autoHeadingCheck { state.autoHeadingStyling = autoHeadingCheck.state == .on }
        else if sender === insertionCursorCheck { state.showInsertionCursor = insertionCursorCheck.state == .on }
        else if sender === focusDimCheck { state.focusDimInactiveParagraphs = focusDimCheck.state == .on }
        else if sender === typewriterCheck { state.typewriterScrolling = typewriterCheck.state == .on }
        else if sender === followSystemCheck { state.followSystem = followSystemCheck.state == .on }
        else if sender === darkCheck { state.dark = darkCheck.state == .on }
        else if sender === themePopup { state.themeID = ReaderThemeID.allCases[max(0, themePopup.indexOfSelectedItem)] }
        else if sender === iconPopup { state.iconTheme = AppIconTheme.allCases[max(0, iconPopup.indexOfSelectedItem)] }
        else if sender === fontSizePopup { state.fontSize = CGFloat(Int(fontSizePopup.titleOfSelectedItem ?? "14") ?? 14) }
        else if sender === fontPopup { state.readingFontName = ["PingFang SC", "Songti SC", "system"][max(0, fontPopup.indexOfSelectedItem)] }
        else if sender === txtFontPopup { state.txtFontName = ["PingFang SC", "Songti SC", "LXGW WenKai", "monospaced"][max(0, txtFontPopup.indexOfSelectedItem)] }
        else if sender === writingWidthPopup, writingWidthPopup.indexOfSelectedItem < 4 { state.writingWidth = [600, 720, 860, 1_000_000][max(0, writingWidthPopup.indexOfSelectedItem)] }
        else if sender === spacingPopup, spacingPopup.indexOfSelectedItem < 3 { state.readingLineSpacing = [2, 6, 11][max(0, spacingPopup.indexOfSelectedItem)] }
        else if sender === paragraphPopup, paragraphPopup.indexOfSelectedItem < 4 { state.readingParagraphSpacing = [0, 6, 13, 24][max(0, paragraphPopup.indexOfSelectedItem)] }
        else if sender === widthPopup, widthPopup.indexOfSelectedItem < 4 { state.readingWidth = [520, 680, 840, 1_000_000][max(0, widthPopup.indexOfSelectedItem)] }
        else if sender === rhythmPopup { state.readingRhythm = ReadingRhythm.allCases[max(0, rhythmPopup.indexOfSelectedItem)] }
        refreshUI()
    }

    private func refreshSearchSectionUI(theme: ReaderTheme) {
        let normalized = state.webSearchConfig.normalized()
        state.webSearchConfig = normalized
        defaultSearchPopup.removeAllItems()
        let enabled = normalized.enabledEngines
        for engine in enabled {
            defaultSearchPopup.addItem(withTitle: engine.name)
            defaultSearchPopup.lastItem?.representedObject = engine.id
        }
        if let idx = enabled.firstIndex(where: { $0.id == normalized.defaultEngine.id }) {
            defaultSearchPopup.selectItem(at: idx)
        }
        searchEngineListStack.arrangedSubviews.forEach {
            searchEngineListStack.removeArrangedSubview($0)
            $0.removeFromSuperview()
        }
        for (index, engine) in normalized.engines.enumerated() {
            let row = NSStackView()
            row.orientation = .horizontal
            row.alignment = .centerY
            row.spacing = 6

            let check = NSButton(checkboxWithTitle: engine.name, target: self, action: #selector(toggleSearchEngineEnabled(_:)))
            check.font = .systemFont(ofSize: 12, weight: .medium)
            check.state = engine.enabled ? .on : .off
            check.tag = index
            check.setContentHuggingPriority(.required, for: .horizontal)
            row.addArrangedSubview(check)

            let urlLabel = NSTextField(labelWithString: engine.urlTemplate)
            urlLabel.font = .systemFont(ofSize: 10.5)
            urlLabel.textColor = theme.muted
            urlLabel.lineBreakMode = .byTruncatingMiddle
            urlLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            row.addArrangedSubview(urlLabel)

            if !engine.isBuiltIn {
                let del = NSButton(title: "删除", target: self, action: #selector(deleteCustomSearchEngine(_:)))
                del.bezelStyle = .rounded
                del.controlSize = .small
                del.font = .systemFont(ofSize: 11)
                del.tag = index
                row.addArrangedSubview(del)
            }
            searchEngineListStack.addArrangedSubview(row)
            row.widthAnchor.constraint(equalTo: searchEngineListStack.widthAnchor).isActive = true
        }
    }

    @objc private func defaultSearchEngineChanged(_ sender: NSPopUpButton) {
        guard !applyingState, let id = sender.selectedItem?.representedObject as? String else { return }
        state.webSearchConfig.defaultEngineID = id
        refreshUI()
    }

    @objc private func toggleSearchEngineEnabled(_ sender: NSButton) {
        guard !applyingState, state.webSearchConfig.engines.indices.contains(sender.tag) else { return }
        let wantOn = sender.state == .on
        if !wantOn && state.webSearchConfig.engines.filter(\.enabled).count <= 1 {
            sender.state = .on
            customSearchFeedback.stringValue = "至少保留一个启用的搜索引擎"
            customSearchFeedback.textColor = .systemOrange
            customSearchFeedback.isHidden = false
            return
        }
        customSearchFeedback.isHidden = true
        state.webSearchConfig.engines[sender.tag].enabled = wantOn
        state.webSearchConfig = state.webSearchConfig.normalized()
        refreshUI()
    }

    @objc private func deleteCustomSearchEngine(_ sender: NSButton) {
        guard state.webSearchConfig.engines.indices.contains(sender.tag),
              !state.webSearchConfig.engines[sender.tag].isBuiltIn else { return }
        state.webSearchConfig.engines.remove(at: sender.tag)
        state.webSearchConfig = state.webSearchConfig.normalized()
        customSearchFeedback.isHidden = true
        refreshUI()
    }

    @objc private func addCustomSearchEngine() {
        let name = customSearchNameField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let template = customSearchURLField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else {
            customSearchFeedback.stringValue = "请输入搜索引擎名称"
            customSearchFeedback.textColor = .systemOrange
            customSearchFeedback.isHidden = false
            return
        }
        guard WebSearchEngine.isValidTemplate(template) else {
            customSearchFeedback.stringValue = "请输入有效的 http:// 或 https:// 网址模板"
            customSearchFeedback.textColor = .systemOrange
            customSearchFeedback.isHidden = false
            return
        }
        let custom = WebSearchEngine(
            id: "custom-" + UUID().uuidString.prefix(8),
            name: name,
            urlTemplate: template,
            enabled: true,
            isBuiltIn: false
        )
        state.webSearchConfig.engines.append(custom)
        state.webSearchConfig = state.webSearchConfig.normalized()
        customSearchNameField.stringValue = ""
        customSearchURLField.stringValue = ""
        customSearchFeedback.stringValue = "已添加“\(name)”，点击“应用”后保存"
        customSearchFeedback.textColor = .secondaryLabelColor
        customSearchFeedback.isHidden = false
        refreshUI()
    }

    @objc private func resetSearchEngines() {
        state.webSearchConfig = .defaults
        customSearchFeedback.isHidden = true
        refreshUI()
    }

    func selectSection(_ index: Int) {
        guard (0..<sectionButtons.count).contains(index) else { return }
        selectedSection = index
        paneMode.selectedSegment = 0
        parameterScroll.contentView.scroll(to: .zero)
        refreshUI()
    }

    @objc private func changeSection(_ sender: NSButton) {
        selectSection(sender.tag)
    }
    @objc private func changePreview() { refreshPreview(theme: ReaderTheme(id: state.themeID, dark: effectiveDark)) }
    @objc private func changePane() { root.needsLayout = true }
    @objc private func restoreDefaults() { state = ReaderPreferencesState.defaults(dark: systemDarkAppearance()); refreshUI() }
    @objc private func applyPreferences() {
        enteredState = state
        onChange?(state)
        committing = true; window?.performClose(nil); committing = false
    }
    @objc private func cancelPreferences() { window?.performClose(nil) }

    func update(state: ReaderPreferencesState) {
        self.state = state; enteredState = state
        refreshUI()
    }

    func windowWillClose(_ notification: Notification) {
        if !committing { state = enteredState; refreshUI() }
        if let entryWindow, entryWindow.isVisible {
            entryWindow.makeKeyAndOrderFront(nil)
            if let entryResponder { entryWindow.makeFirstResponder(entryResponder) }
        }
    }

    func present(relativeTo parent: NSWindow?) {
        entryWindow = parent; entryResponder = parent?.firstResponder
        if let panel = window {
            let visible = parent?.screen?.visibleFrame ?? panel.screen?.visibleFrame ?? NSScreen.main?.visibleFrame
            var frame = panel.frame
            if let parent { frame.origin = NSPoint(x: parent.frame.midX - frame.width / 2, y: parent.frame.midY - frame.height / 2) }
            else if let visible { frame.origin = NSPoint(x: visible.midX - frame.width / 2, y: visible.midY - frame.height / 2) }
            if let visible {
                frame.size.width = min(frame.width, visible.width); frame.size.height = min(frame.height, visible.height)
                frame.origin.x = max(visible.minX, min(frame.origin.x, visible.maxX - frame.width))
                frame.origin.y = max(visible.minY, min(frame.origin.y, visible.maxY - frame.height))
            }
            panel.setFrame(frame, display: true)
        }
        showWindow(nil); window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(sectionButtons.first)
    }
}
