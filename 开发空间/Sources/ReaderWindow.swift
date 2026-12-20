import AppKit
import UniformTypeIdentifiers

final class ReaderTab {
    let file: TextFile
    let undo = UndoManager()
    var selection = NSRange(location: 0, length: 0)
    var scroll = NSPoint.zero
    var readingScroll = NSPoint.zero
    var isReading = false
    var splitPreview = false
    var renderKey: String?
    var mediaTask: ReadingMediaTask?
    var mediaGeneration = 0
    var mediaNotices: [String] = []
    var navigation: [Int] = []
    var openedText: String
    var savedText: String
    var sourceAnchor = 0
    var automaticallyNamed = false
    var automaticKind = true
    var recoverDraft = true
    var hasWorkspacePosition = false
    var rendered: ReadingDocument?
    var kind: TextKind
    init(_ file: TextFile) {
        self.file = file
        openedText = file.text; savedText = file.text
        kind = TextKind.detect(url: file.url, text: file.text)
        isReading = kind == .markdown
        undo.levelsOfUndo = 100
    }
    var opensForReadingFromHome: Bool { kind == .plain || kind == .markdown }
    func updateKindAfterPathChange() {
        if automaticKind { kind = TextKind.detect(url: file.url ?? file.suggestedName.map { URL(fileURLWithPath: $0) }, text: file.text) }
    }
    func releasePresentation() {
        mediaGeneration += 1; mediaTask?.cancel(); mediaTask = nil
        rendered = nil; renderKey = nil; mediaNotices = []
    }
}

final class ReaderWindow: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSSearchFieldDelegate, NSMenuItemValidation, NSSplitViewDelegate {
    var onDocumentActivated: (() -> Void)?
    var onReadingSelection: (() -> Void)?
    var onDocumentOpenFailure: ((Error) -> Bool)?
    var onHomeStateChange: (() -> Void)?
    var onReturnHome: (() -> Void)?
    var onOpenFiles: (() -> Void)?
    var isHomePresented: (() -> Bool)?
    var documentCountForTests: Int { tabs.count }
    var isRestoringForTests: Bool { restoringWorkspace }
    var sourceAnchorForTests: Int { active?.sourceAnchor ?? 0 }
    static var automaticSaveIntervalForTests: TimeInterval { automaticSaveInterval }
    var sidebarToggleForTests: NSButton { sidebarToggleButton }
    var retainedPresentationCountForTests: Int { tabs.filter { $0.rendered != nil }.count }
    private var tabs: [ReaderTab] = []
    private var current = 0
    private var changing = false
    private var lineIndexUpdated = false
    let preferenceDefaults: UserDefaults
    private var dark: Bool
    private var themeID: ReaderThemeID
    private var preferencesController: PreferencesWindowController?
    private var systemDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    private var theme: ReaderTheme { ReaderTheme(id: themeID, dark: dark) }
    private var fontSize: CGFloat
    private var wrapping: Bool
    private var reading = false
    private var focused = false
    private var restoringLocation = false
    private var liveResizeAnchor: Int?
    private var followSystemAppearance: Bool
    private var readingWidth: CGFloat
    private var showingSidebar = true
    private var showingNavigation: Bool { ReaderDefaults.navigationVisible(in: preferenceDefaults) }
    private var searchVisible = false
    private var recent: [String] { get { preferenceDefaults.stringArray(forKey: "recent") ?? [] } set { preferenceDefaults.set(newValue, forKey: "recent") } }
    private var active: ReaderTab? { tabs.indices.contains(current) ? tabs[current] : nil }
    private let root = ColorView()
    private let navigation = ReaderNavigationRail()
    private var navigationWidth: NSLayoutConstraint!
    private var saveButton: ActionButton!
    private var sidebarSelector: WindowsPopupButton!
    private let sidebar = ColorView()
    private let sidebarDivider = ReaderSidebarDivider()
    private let canvas = ColorView()
    private let header = NSView()
    private let menuRow = ColorView()
    private let windowMenuBar = WindowMenuBar()
    private var menuRowHeight: NSLayoutConstraint!
    private var menuBarWidth: NSLayoutConstraint!
    private var headerMenuLeading: NSLayoutConstraint!
    private var headerFullLeading: NSLayoutConstraint!
    private var sidebarToggleButton: ActionButton!
    private var navigationToggleButton: ActionButton!
    private var sidebarCloseButton: ActionButton!
    private var branding: NSStackView!
    private var focusHiddenActions: [NSView] = []
    private let titleLabel = NSTextField(labelWithString: "轻阅")
    private let subtitle = NSTextField(labelWithString: "本机文本 · 阅读与编辑")
    private let sideTitle = NSTextField(labelWithString: "最近打开")
    private let sideNote = NSTextField(wrappingLabelWithString: "⌘O  打开文件\n⌘S  保存修改\n⌘F  查找文本")
    private let recentStack = FlippedStackView()
    private let tabsStack = TabStripView()
    private var tabViewIDs: [UUID] = []
    private var tabTitleButtons: [ActionButton] = []
    private let tabScroll = NSScrollView()
    private let editorScroll = NSScrollView()
    private let editor = EditorTextView(frame: .zero)
    private let preview = ReadingTextView(frame: .zero)
    private let previewScroll = NSScrollView()
    private let documentSplit = NSSplitView()
    private var layingOutPanes = false
    private var splitFraction: CGFloat = 0.5
    private var presentationGeneration = 0
    private var formattingGeneration = 0
    private var splitTask: DispatchWorkItem?
    private var searchReturnOffset: Int?
    private var contextualOffset = 0
    private var resourceWindows: [NSWindowController] = []
    private var externalCheckRunning = false
    private var operation: ReaderOperation?
    private var installedPresentation: NSAttributedString?
    private var outlineMode = false
    private let sidebarMode = NSSegmentedControl(labels: ["目录", "最近"], trackingMode: .selectOne, target: nil, action: nil)
    private var outlineButtons: [(Int, ActionButton)] = []
    private var ruler: LineNumberRuler!
    private let tools = WindowsFlowToolbar()
    private let toolsContainer = ColorView()
    private let tabRow = ColorView()
    private let workspaceBody = NSView()
    private let footer = ColorView()
    private var clearRecentButton: ActionButton!
    private var sidebarRecentButton: ActionButton!
    private var sidebarOutlineButton: ActionButton!
    private var toolbarCopyButton: ActionButton!
    private var toolbarOptions: WindowsPopupButton!
    private var markdownEditOptions: WindowsPopupButton!
    private var returnPositionButton: ActionButton!
    private let presentationHint = NSTextField(labelWithString: "")
    private let markdownStateBadge = NSTextField(labelWithString: "")
    private let markdownWritingHint = NSTextField(labelWithString: "- + 空格 → 圆点 · Tab / Shift+Tab 调整层级")
    private let searchBar = NSStackView()
    private let replaceBar = NSStackView()
    private var replacementVisible = false
    private let searchContainer = NSView()
    private let searchOptionsRow = NSStackView()
    private let caseCheck = NSButton(checkboxWithTitle: "区分大小写", target: nil, action: nil)
    private let regexCheck = NSButton(checkboxWithTitle: "正则", target: nil, action: nil)
    private let wordCheck = NSButton(checkboxWithTitle: "全词", target: nil, action: nil)
    private let findCounter = NSTextField(labelWithString: "")
    private var cancelSearchButton: ActionButton!
    private let searchQueue = DispatchQueue(label: "qingyue.search", qos: .userInitiated)
    private var searchTask: DispatchWorkItem?
    private var searchCancellation: TextSearchCancellation?
    private var selectionHighlightTask: DispatchWorkItem?
    private var selectionHighlightCancellation: TextSearchCancellation?
    private var selectionHighlightVersion = 0
    private var selectionHighlightMatches: [SearchMatch] = []
    private weak var paintedBackgroundView: NSTextView?
    private var paintedBackgroundRanges: [NSRange] = []
    private var searchVersion = 0
    private var searchReady = false
    private var searchMatches: [SearchMatch] = []
    private var searchIndex = -1
    private var pendingFind: Bool?
    private var openingPaths = Set<String>()
    private var openPathRevisions: [String: Int] = [:]
    private var openingGeneration = 0
    private let fileOpenQueue = DispatchQueue(label: "qingyue.file-open", qos: .userInitiated)
    private var showLineNumbers: Bool
    private var readingFontName: String
    private var readingLineSpacing: CGFloat
    private var readingParagraphSpacing: CGFloat
    private let searchField = NSSearchField()
    private let replaceField = NSTextField()
    private let statusLeft = NSTextField(labelWithString: "就绪")
    private let statusRight = NSTextField(labelWithString: "行 1，列 1")
    private let kindPopup = WindowsPopupButton()
    private let codecPopup = WindowsPopupButton()
    private let endingPopup = WindowsPopupButton()
    private var sidebarWidth: NSLayoutConstraint!
    private var rulerWidth: NSLayoutConstraint!
    private var searchHeight: NSLayoutConstraint!
    private var buttons: [ActionButton] = []
    private var themeButton: ActionButton!
    private var readButton: ActionButton!
    private var wrapButton: ActionButton!
    private var formatButton: ActionButton!
    private var formatOptionsMenu: WindowsPopupButton!
    private var formatToolbarGroup: FormattingToolbarGroup!
    private var lastFormattingSkips: [String] = []
    private var splitButton: ActionButton!
    private var structureButton: ActionButton!
    private var focusButton: ActionButton!
    private var replacementButtons: [ActionButton] = []
    private var tabsHeight: NSLayoutConstraint!
    private var toolsHeight: NSLayoutConstraint!
    private var headerHeight: NSLayoutConstraint!
    private var canvasInsetLeading: NSLayoutConstraint!
    private var canvasFullLeading: NSLayoutConstraint!
    private var statusNormalTrailing: NSLayoutConstraint!
    private var statusReadingTrailing: NSLayoutConstraint!
    private var highlightTask: DispatchWorkItem?
    private var recoveryTask: DispatchWorkItem?
    private var automaticSaveTimer: Timer?
    private static let automaticSaveInterval: TimeInterval = 5 * 60
    private var generation = 0
    private var shuttingDown = false
    private lazy var workspace = WorkspaceStore(root: dataDirectory)
    private var annotationStore: AnnotationStore!
    private var readingListStore: ReadingListStore!
    private var bookmarkStore: BookmarkStore!
    private var readingListSaveTask: DispatchWorkItem?
    private var relocationNeedsSave = false
    private var suppressedReadingPaths = Set<String>()
    private var unavailableReadingPaths = Set<String>()
    private var workspaceRoot: URL?
    private var pendingFileOffsets: [String: Int] = [:]
    private var pendingHomePaths = Set<String>()
    private var updateRequest: URLSessionDataTask?
    private var externalConflictID: UUID?
    private var keepExternalButton: ActionButton!
    private var acceptExternalButton: ActionButton!
    private var recheckExternalButton: ActionButton!
    private var restoringWorkspace = false
    private var deferredOpenURLs: [URL] = []
    private var pendingNewDocument = false
    private var recoveryEnabled: Bool
    private var restoreSessionEnabled: Bool
    private var restoreNotices: [String] = []
    private var excludedDraftPaths: Set<String> { get { Set(preferenceDefaults.stringArray(forKey: "excludedDraftPaths") ?? []) } set { preferenceDefaults.set(Array(newValue).sorted(), forKey: "excludedDraftPaths") } }
    private var persistenceGeneration = 0
    private var lastDraftSave: Date?
    private var quickOpenController: QuickOpenController?
    private var recentMenu: NSMenu?
    private var modalDepth = 0
    private var deferredDocumentMutations: [() -> Void] = []
    private var savingAll = false
    private var closeBatch = false
    private let supportOverride: URL?
    private let createsInitialDocument: Bool
    private let isolatesWindowPreferences: Bool
    private var dataDirectory: URL {
        if let path = supportOverride { return path }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LightReader", isDirectory: true)
    }
    private var recoveryURL: URL { dataDirectory.appendingPathComponent("Recovery.json") }

    init(supportDirectory: URL? = nil, defaults: UserDefaults? = nil, createsInitialDocument: Bool = true) {
        supportOverride = ReaderDefaults.resolvedSupportDirectory(supportDirectory)
        preferenceDefaults = defaults ?? ReaderDefaults.make(supportDirectory: supportDirectory)
        showingSidebar = preferenceDefaults.object(forKey: "documentSidebarVisible") as? Bool ?? true
        outlineMode = preferenceDefaults.object(forKey: "documentSidebarOutline") as? Bool ?? false
        self.createsInitialDocument = createsInitialDocument
        isolatesWindowPreferences = supportOverride != nil || preferenceDefaults !== UserDefaults.standard
        dark = preferenceDefaults.object(forKey: "dark") as? Bool ?? true
        themeID = ReaderThemeID.stored(preferenceDefaults.string(forKey: "readerThemeID"), legacy: preferenceDefaults.string(forKey: "readerTheme"))
        fontSize = CGFloat(preferenceDefaults.double(forKey: "fontSize") == 0 ? 14 : preferenceDefaults.double(forKey: "fontSize"))
        wrapping = preferenceDefaults.object(forKey: "wrapping") as? Bool ?? true
        followSystemAppearance = preferenceDefaults.object(forKey: "followSystemAppearance") as? Bool ?? true
        let typography = ReadingRhythm.stored(in: preferenceDefaults).typography(in: preferenceDefaults)
        readingWidth = CGFloat(typography.width)
        showLineNumbers = preferenceDefaults.object(forKey: "lineNumbers") as? Bool ?? true
        readingFontName = typography.fontName
        readingLineSpacing = CGFloat(typography.lineSpacing)
        readingParagraphSpacing = CGFloat(typography.paragraphSpacing)
        recoveryEnabled = preferenceDefaults.object(forKey: "recoveryEnabled") as? Bool ?? true
        restoreSessionEnabled = preferenceDefaults.object(forKey: "restoreSession") as? Bool ?? true
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 762), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        win.title = "轻阅旗舰版"
        win.minSize = NSSize(width: 820, height: 492)
        win.isReleasedWhenClosed = false
        win.tabbingMode = .disallowed
        super.init(window: win)
        win.delegate = self
        annotationStore = AnnotationStore(root: dataDirectory)
        restoreNotices.append(contentsOf: annotationStore.load())
        readingListStore = ReadingListStore(root: dataDirectory)
        restoreNotices.append(contentsOf: readingListStore.load())
        bookmarkStore = BookmarkStore(root: dataDirectory)
        restoreNotices.append(contentsOf: bookmarkStore.load())
        if let path = preferenceDefaults.string(forKey: "workspaceRoot") { workspaceRoot = URL(fileURLWithPath: path) }
        let defaults = preferenceDefaults
        if defaults.string(forKey: "readerThemeID") == nil, defaults.string(forKey: "readerTheme") == "WarmPaper" {
            if defaults.object(forKey: "followSystemAppearance") as? Bool ?? true {
                // Build 10 only applied warm paper while system following was off.
                themeID = .classic
            } else {
                themeID = .coffee
                dark = false
                defaults.set(ReaderThemeID.coffee.rawValue, forKey: "readerThemeID")
                defaults.set(false, forKey: "dark")
            }
        }
        buildInterface()
        applyTheme()
        updateModeControls()
        if isolatesWindowPreferences {
            if let savedFrame = preferenceDefaults.string(forKey: ReaderDefaults.frameKey) { win.setFrame(from: savedFrame) }
            else { win.center() }
        } else {
            if !win.setFrameUsingName("QingyueMainWindow") { win.center() }
            win.setFrameAutosaveName("QingyueMainWindow")
        }
        if tabs.isEmpty && createsInitialDocument { newDocument(nil) }
        restoreWorkspace()
        startAutomaticSaveTimer()
        refreshRecent()
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: editorScroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: previewScroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(navigationVisibilityChanged), name: ReaderDefaults.navigationVisibilityDidChange, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemAppearanceChanged), name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    private func label(_ text: String, _ size: CGFloat = 12, bold: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        field.textColor = theme.muted
        return field
    }
    private func button(_ title: String, symbol: String? = nil, primary: Bool = false, _ action: @escaping () -> Void) -> ActionButton {
        let b = ActionButton(title, symbol: symbol, action: action)
        b.controlHeight = 26; b.horizontalPadding = 10
        b.isEmphasized = primary; buttons.append(b)
        return b
    }
    private func fixed(_ view: NSView, height: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
    }
    private func add(_ child: NSView, to parent: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(child)
    }
    private func stack(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
        let s = NSStackView(views: views); s.orientation = .horizontal; s.alignment = .centerY; s.spacing = spacing
        return s
    }
    private func buildInterface() {
        guard let window = window else { return }
        window.contentView = root
        func identify(_ view: NSView, _ name: String) { view.identifier = NSUserInterfaceItemIdentifier(name) }
        identify(menuRow, "QingyueMenuRow"); identify(header, "QingyueHeader"); identify(tabRow, "QingyueTabRow")
        identify(searchContainer, "QingyueSearchPanel"); identify(workspaceBody, "QingyueBody"); identify(sidebar, "QingyueSidebar")
        identify(toolsContainer, "QingyueContextToolbar"); identify(footer, "QingyueFooter")
        [navigation, menuRow, tabRow, searchContainer, workspaceBody, footer].forEach { add($0, to: root) }
        navigation.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case "home": self.onReturnHome?()
            case "files": self.onOpenFiles?()
            case "annotations": self.showAnnotations(nil)
            case "settings": self.showPreferences(nil)
            case "quick": self.quickOpen(nil)
            default: self.window?.makeKeyAndOrderFront(nil)
            }
        }
        navigation.onClose = { [weak self] in self?.setNavigationVisible(false) }
        navigationWidth = navigation.widthAnchor.constraint(equalToConstant: 148)
        add(header, to: menuRow)
        add(windowMenuBar, to: menuRow)
        windowMenuBar.prepareMenu = { [weak self] _ in self?.refreshRecentMenu() }
        navigationToggleButton = button("", symbol: "sidebar.leading") { [weak self] in self?.toggleNavigation(nil) }
        navigationToggleButton.setAccessibilityIdentifier("ReaderNavigationToggle")
        navigationToggleButton.widthAnchor.constraint(equalToConstant: 30).isActive = true
        add(navigationToggleButton, to: header)
        sidebarToggleButton = button("", symbol: "sidebar.left") { [weak self] in self?.toggleSidebar(nil) }
        sidebarToggleButton.setAccessibilityLabel("显示或隐藏侧栏"); sidebarToggleButton.toolTip = "显示 / 隐藏侧栏 · ⌘B"
        sidebarToggleButton.setAccessibilityIdentifier("QingyueSidebarToggle")
        sidebarToggleButton.widthAnchor.constraint(equalToConstant: 30).isActive = true
        add(sidebarToggleButton, to: header)
        titleLabel.font = .systemFont(ofSize: 18, weight: .semibold)
        subtitle.stringValue = "阅读与编辑"; subtitle.font = .systemFont(ofSize: 10, weight: .medium)
        branding = NSStackView(views: [titleLabel, subtitle]); branding.orientation = .vertical; branding.alignment = .leading; branding.spacing = 3; add(branding, to: header)
        let open = button("打开", symbol: "folder") { [weak self] in self?.openDocument(nil) }
        saveButton = button("保存", primary: true) { [weak self] in _ = self?.saveCurrent() }
        saveButton.setAccessibilityIdentifier("ReaderSave")
        readButton = button("阅读模式", primary: true) { [weak self] in self?.toggleReading(nil) }
        focusButton = button("专注") { [weak self] in self?.toggleFocus(nil) }
        let settingsButton = button("设置", symbol: "gearshape") { [weak self] in self?.showPreferences(nil) }
        settingsButton.setAccessibilityLabel("阅读外观与编辑设置")
        let homeButton = button("", symbol: "house") { [weak self] in self?.onReturnHome?() }
        homeButton.setAccessibilityIdentifier("ReaderReturnHome"); homeButton.setAccessibilityLabel("返回书房")
        add(homeButton, to: tabRow)
        let headerActions = stack([open, saveButton, readButton, focusButton], spacing: 8); add(headerActions, to: header)
        // Theme/settings remain in their menu locations, as in Windows.
        themeButton = button("切换明暗主题") { [weak self] in self?.toggleTheme(nil) }
        tabsStack.orientation = .horizontal; tabsStack.alignment = .centerY; tabsStack.spacing = 3; tabsStack.translatesAutoresizingMaskIntoConstraints = false
        tabsStack.reorder = { [weak self] id, insertion in self?.reorderTab(id: id, insertion: insertion) }
        tabScroll.drawsBackground = false; tabScroll.hasHorizontalScroller = true; tabScroll.autohidesScrollers = true; tabScroll.scrollerStyle = .overlay; tabScroll.documentView = tabsStack; add(tabScroll, to: tabRow)
        let plus = button("+") { [weak self] in self?.newDocument(nil) }; plus.font = .systemFont(ofSize: 20); plus.setAccessibilityLabel("新建文档"); add(plus, to: tabRow)
        let tabGesture = NSClickGestureRecognizer(target: self, action: #selector(tabBlankDoubleClick(_:))); tabGesture.numberOfClicksRequired = 2; tabScroll.addGestureRecognizer(tabGesture)

        searchField.placeholderString = "输入查找内容"; searchField.font = .systemFont(ofSize: 13); searchField.setAccessibilityLabel("查找文本"); searchField.target = self; searchField.action = #selector(findNext); searchField.delegate = self
        replaceField.placeholderString = "替换内容；正则捕获组使用 $1"; replaceField.font = .systemFont(ofSize: 13); replaceField.setAccessibilityLabel("替换为"); replaceField.delegate = self
        for row in [searchBar, replaceBar, searchOptionsRow] { row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 8; add(row, to: searchContainer) }
        let previous = button("上一个") { [weak self] in self?.find(backward: true) }
        let next = button("下一个") { [weak self] in self?.find(backward: false) }
        let close = button("关闭") { [weak self] in self?.hideFind() }; close.toolTip = "Esc"
        [searchField, previous, next, close].forEach { searchBar.addArrangedSubview($0) }
        searchField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        replacementButtons = [button("替换") { [weak self] in self?.replaceOne(nil) }, button("全部替换") { [weak self] in self?.replaceAll(nil) }]
        [replaceField, replacementButtons[0], replacementButtons[1]].forEach { replaceBar.addArrangedSubview($0) }; replaceField.setContentHuggingPriority(.defaultLow, for: .horizontal)
        for c in [caseCheck, regexCheck, wordCheck] { c.font = .systemFont(ofSize: 12); c.target = self; c.action = #selector(searchOptionsChanged) }
        findCounter.font = .systemFont(ofSize: 11); findCounter.lineBreakMode = .byTruncatingTail
        findCounter.setContentHuggingPriority(.defaultLow, for: .horizontal)
        cancelSearchButton = button("取消查找") { [weak self] in self?.hideFind() }
        cancelSearchButton.setAccessibilityLabel("取消查找")
        [caseCheck, regexCheck, wordCheck, findCounter, cancelSearchButton].forEach { searchOptionsRow.addArrangedSubview($0) }
        searchContainer.isHidden = true; replaceBar.isHidden = true

        add(sidebar, to: workspaceBody); add(canvas, to: workspaceBody)
        add(sidebarDivider, to: sidebar)
        sidebarDivider.onResize = { [weak self] delta in
            guard let self else { return }
            let anchor = self.currentSourceOffset()
            self.sidebarWidth.constant = min(max(180, self.sidebarWidth.constant + delta), min(340, max(180, self.root.bounds.width - self.navigationWidth.constant - 420)))
            self.preferenceDefaults.set(Double(self.sidebarWidth.constant), forKey: "documentSidebarWidth")
            self.root.layoutSubtreeIfNeeded(); self.updateContextToolbar(); self.layoutDocumentPanes()
            if self.reading { self.updateReadingWidth(); self.scrollToSource(anchor) } else { self.updateWrap() }
        }
        let sideTabs = NSStackView(); sideTabs.orientation = .horizontal; sideTabs.alignment = .centerY; sideTabs.spacing = 8
        sideTabs.identifier = NSUserInterfaceItemIdentifier("ReaderSidebarSelector")
        sidebarRecentButton = button("最近打开") { [weak self] in self?.setSidebarOutline(false) }
        sidebarOutlineButton = button("文档目录") { [weak self] in self?.setSidebarOutline(true) }
        sidebarSelector = WindowsPopupButton(frame: .zero, pullsDown: false)
        sidebarSelector.addItems(withTitles: ["文档目录", "最近打开"])
        sidebarSelector.selectItem(at: 1); sidebarSelector.target = self; sidebarSelector.action = #selector(sidebarSelectionChanged(_:))
        sidebarSelector.setAccessibilityIdentifier("ReaderSidebarSelector"); sidebarSelector.setAccessibilityLabel("侧栏内容")
        sidebarSelector.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        sidebarSelector.setContentHuggingPriority(.defaultLow, for: .horizontal)
        sidebarCloseButton = button("", symbol: "xmark") { [weak self] in self?.setSidebarVisible(false) }
        sidebarCloseButton.controlHeight = 28; sidebarCloseButton.widthAnchor.constraint(equalToConstant: 28).isActive = true
        sidebarCloseButton.setAccessibilityIdentifier("ReaderSidebarClose"); sidebarCloseButton.identifier = NSUserInterfaceItemIdentifier("ReaderSidebarClose")
        sidebarCloseButton.setAccessibilityLabel("收起文档侧栏"); sidebarCloseButton.toolTip = "收起文档侧栏 · ⌘B"
        sideTabs.addArrangedSubview(sidebarSelector); sideTabs.addArrangedSubview(sidebarCloseButton); add(sideTabs, to: sidebar)
        let recentScroll = NSScrollView(); recentScroll.contentView = FlippedClipView(); recentScroll.drawsBackground = false; recentScroll.hasVerticalScroller = true; recentScroll.autohidesScrollers = true
        recentStack.orientation = .vertical; recentStack.alignment = .leading; recentStack.spacing = 4; recentStack.translatesAutoresizingMaskIntoConstraints = false
        recentScroll.identifier = NSUserInterfaceItemIdentifier("ReaderSidebarScroll"); recentScroll.setAccessibilityIdentifier("ReaderSidebarScroll")
        recentScroll.documentView = recentStack; add(recentScroll, to: sidebar)
        clearRecentButton = button("清除最近记录") { [weak self] in self?.clearRecent(nil) }; clearRecentButton.font = .systemFont(ofSize: 11); add(clearRecentButton, to: sidebar)
        sideNote.stringValue = "留一点空间给阅读。\n⌘O 打开 · ⌘R 阅读"; sideNote.font = .systemFont(ofSize: 11); add(sideNote, to: sidebar)

        add(toolsContainer, to: canvas); add(tools, to: toolsContainer)
        formatButton = button("格式化文档", symbol: "text.alignleft") { [weak self] in self?.formatDocument(nil) }
        formatButton.font = .systemFont(ofSize: 12, weight: .semibold)
        formatButton.setAccessibilityIdentifier("ReaderFormat")
        formatOptionsMenu = WindowsPopupButton(frame: .zero, pullsDown: true)
        formatOptionsMenu.setAccessibilityIdentifier("ReaderFormatOptions")
        formatOptionsMenu.setAccessibilityLabel("格式化操作")
        let formattingMenu = NSMenu()
        formattingMenu.addItem(NSMenuItem(title: "▾", action: nil, keyEquivalent: ""))
        for (title, action) in [("预览更改…", #selector(previewFormatting(_:))), ("格式化选项…", #selector(showFormattingOptions(_:))), ("查看保留原因…", #selector(showFormattingSkips(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; formattingMenu.addItem(item)
        }
        formatOptionsMenu.menu = formattingMenu
        formatToolbarGroup = FormattingToolbarGroup(command: formatButton, menu: formatOptionsMenu)
        structureButton = button("JSON 结构") { [weak self] in self?.showJSONStructure(nil) }
        splitButton = button("分屏编辑") { [weak self] in self?.toggleSplitPreview(nil) }
        toolbarCopyButton = button("复制全文（含图片）") { [weak self] in self?.copyReadingFull(nil) }
        toolbarOptions = WindowsPopupButton(frame: .zero, pullsDown: true); toolbarOptions.font = .systemFont(ofSize: 12); toolbarOptions.setAccessibilityLabel("更多阅读操作"); toolbarOptions.setAccessibilityIdentifier("ReaderMore")
        let options = NSMenu(); options.autoenablesItems = true
        options.addItem(NSMenuItem(title: "更多 ▾", action: nil, keyEquivalent: ""))
        for (title, action) in [("专注阅读", #selector(toggleFocus(_:))), ("返回跳转前位置", #selector(returnReadingPosition(_:))), ("添加 / 移除书签", #selector(toggleBookmark(_:))), ("查看批注…", #selector(showAnnotations(_:))), ("复制全文（含图片）", #selector(copyReadingFull(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; options.addItem(item)
        }
        options.addItem(.separator())
        for (title, action) in [("复制全文纯文本", #selector(copyReadingPlain(_:))), ("复制 Markdown 源文", #selector(copyMarkdownSource(_:))), ("复制当前代码块", #selector(copyCodeBlock(_:))), ("复制当前表格", #selector(copyTableBlock(_:))), ("导出 HTML（含图片）…", #selector(exportReadingHTML(_:)))] { let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self; options.addItem(i) }
        toolbarOptions.menu = options
        markdownEditOptions = WindowsPopupButton(frame: .zero, pullsDown: true)
        markdownEditOptions.font = .systemFont(ofSize: 12); markdownEditOptions.setAccessibilityLabel("Markdown 编辑")
        let markdownMenu = NSMenu()
        markdownMenu.addItem(NSMenuItem(title: "Markdown 编辑 ▾", action: nil, keyEquivalent: ""))
        for (tag, title) in ["插入表格…", "插入多级标题", "插入分隔线", "插入日期时间"].enumerated() {
            let item = markdownMenu.addItem(withTitle: title, action: #selector(insertBlock(_:)), keyEquivalent: "")
            item.tag = tag; item.target = self
        }
        let gridEditor = markdownMenu.addItem(withTitle: "网格编辑当前表格…", action: #selector(openGridTableEditor(_:)), keyEquivalent: "")
        gridEditor.target = self
        let normalizeTable = markdownMenu.addItem(withTitle: "整理当前表格源码", action: #selector(normalizeCurrentTable(_:)), keyEquivalent: "")
        normalizeTable.target = self
        markdownMenu.addItem(.separator())
        for (title, action) in [("插入表格行", #selector(insertMarkdownTableRow(_:))), ("删除表格行", #selector(deleteMarkdownTableRow(_:))), ("插入表格列", #selector(insertMarkdownTableColumn(_:))), ("删除表格列", #selector(deleteMarkdownTableColumn(_:))), ("左对齐当前列", #selector(alignMarkdownTableLeft(_:))), ("居中当前列", #selector(alignMarkdownTableCenter(_:))), ("右对齐当前列", #selector(alignMarkdownTableRight(_:))), ("粘贴 TSV 为表格", #selector(pasteMarkdownTable(_:))), ("插入图片…", #selector(insertMarkdownImage(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; markdownMenu.addItem(item)
        }
        markdownEditOptions.menu = markdownMenu
        returnPositionButton = button("返回位置") { [weak self] in self?.returnReadingPosition(nil) }; returnPositionButton.toolTip = "返回目录跳转前的阅读位置 · ⌥←"
        presentationHint.font = .systemFont(ofSize: 11); presentationHint.lineBreakMode = .byTruncatingTail
        markdownStateBadge.font = .systemFont(ofSize: 11); markdownStateBadge.setAccessibilityLabel("当前Markdown块状态")
        markdownStateBadge.isBezeled = false; markdownStateBadge.drawsBackground = true; markdownStateBadge.wantsLayer = true; markdownStateBadge.layer?.cornerRadius = 9
        markdownWritingHint.font = .systemFont(ofSize: 11); markdownWritingHint.setAccessibilityLabel("Markdown编辑提示"); markdownWritingHint.lineBreakMode = .byTruncatingTail
        let directory = button("目录", symbol: "list.bullet") { [weak self] in
            guard let self else { return }; self.setSidebarOutline(true)
            if !self.showingSidebar { self.toggleSidebar(nil) }
        }
        directory.setAccessibilityIdentifier("ReaderDirectory")
        let find = button("查找", symbol: "magnifyingglass") { [weak self] in self?.showFind(nil) }
        find.setAccessibilityIdentifier("ReaderFind")
        settingsButton.title = "Aa"; settingsButton.image = nil; settingsButton.setAccessibilityIdentifier("ReaderTypography")
        [directory, find, settingsButton, toolbarOptions!, formatToolbarGroup!, structureButton!, splitButton!, markdownEditOptions!, markdownStateBadge].forEach { tools.addArrangedSubview($0) }
        keepExternalButton = button("保留当前编辑") { [weak self] in self?.keepExternalEdits(nil) }
        acceptExternalButton = button("接纳磁盘版本") { [weak self] in self?.acceptExternalVersion(nil) }
        recheckExternalButton = button("重新检查") { [weak self] in self?.recheckExternalVersion(nil) }
        for control in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { control.isHidden = true; tools.addArrangedSubview(control) }
        // Retain legacy actions only through menus, rather than scattering controls.
        wrapButton = button("自动折行") { [weak self] in self?.toggleWrap(nil) }
        kindPopup.addItems(withTitles: ["自动识别"] + TextKind.allCases.map { $0.label }); kindPopup.target = self; kindPopup.action = #selector(kindChanged); kindPopup.font = .systemFont(ofSize: 11); kindPopup.setAccessibilityLabel("文档语言")
        codecPopup.addItems(withTitles: TextCodec.allCases.map { $0.label }); codecPopup.target = self; codecPopup.action = #selector(codecChanged); codecPopup.font = .systemFont(ofSize: 11); codecPopup.setAccessibilityLabel("保存编码")
        endingPopup.addItems(withTitles: ["LF · Unix / macOS", "CRLF · Windows", "CR · 旧版 Mac", "混合换行"]); endingPopup.target = self; endingPopup.action = #selector(endingChanged); endingPopup.font = .systemFont(ofSize: 11); endingPopup.setAccessibilityLabel("文件换行方式")
        let footerContent = NSStackView(views: [statusLeft, statusRight, kindPopup, codecPopup, endingPopup])
        footerContent.orientation = .horizontal; footerContent.alignment = .centerY; footerContent.spacing = 12
        add(footerContent, to: footer)
        statusRight.lineBreakMode = .byTruncatingTail
        statusRight.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusRight.setContentHuggingPriority(.required, for: .horizontal)
        statusLeft.setContentHuggingPriority(.init(100), for: .horizontal)
        statusLeft.font = .systemFont(ofSize: 11); statusLeft.lineBreakMode = .byTruncatingMiddle; statusLeft.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        statusRight.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)

        editor.isRichText = false; editor.importsGraphics = false; editor.allowsUndo = true
        editor.isAutomaticQuoteSubstitutionEnabled = false; editor.isAutomaticDashSubstitutionEnabled = false; editor.isAutomaticTextReplacementEnabled = false; editor.isAutomaticSpellingCorrectionEnabled = false; editor.isAutomaticLinkDetectionEnabled = false; editor.isContinuousSpellCheckingEnabled = false; editor.isAutomaticDataDetectionEnabled = false; editor.isGrammarCheckingEnabled = false; editor.usesFindBar = false
        editor.textContainerInset = NSSize(width: 18, height: 20); editor.isVerticallyResizable = true; editor.isHorizontallyResizable = false; editor.autoresizingMask = [.width]; editor.minSize = .zero; editor.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        editor.delegate = self; editor.setAccessibilityLabel("文本编辑区"); editor.cancelHandler = { [weak self] in self?.cancelFind() }; editor.filesDropped = { [weak self] in self?.openURLs($0) }
        editor.tableMenu = { [weak self] offset in
            guard let self, self.canEditTable, MarkdownTableEditing.table(in: self.editor.string, at: offset) != nil else { return nil }
            let menu = NSMenu()
            for item in self.markdownEditOptions.menu?.items ?? [] where item.action != nil && item.action != #selector(insertBlock(_:)) && item.action != #selector(insertMarkdownImage(_:)) {
                if let copy = item.copy() as? NSMenuItem { menu.addItem(copy) }
            }
            return menu
        }
        editor.tableEditHandler = { [weak self] selection, backward in
            guard let self, self.canEditTable else { return nil }
            return MarkdownTableEditing.edit(text: self.editor.string, selection: selection, action: .tab(backward: backward))
        }
        editor.tableNewlineHandler = { [weak self] selection in
            guard let self, self.canEditTable else { return nil }
            return MarkdownTableEditing.edit(text: self.editor.string, selection: selection, action: .insertRow)
        }
        editor.tableSoftBreakHandler = { [weak self] selection in
            guard let self, self.canEditTable else { return nil }
            return MarkdownTableEditing.insertCellBreak(text: self.editor.string, selection: selection)
        }
        editor.listEditHandler = { [weak self] selection, action in
            guard let self, self.canEditTable else { return nil }
            if self.active?.kind == .plain {
                let options = ReaderFormattingSettings.load(from: self.preferenceDefaults)
                return options.continueNumbers ? TextFormatting.headingEdit(self.editor.string, selection: selection, action: action, width: options.outlineWidth) : nil
            }
            return MarkdownListEditing.edit(text: self.editor.string, selection: selection, action: action)
        }
        editor.imagesDropped = { [weak self] urls in self?.insertMarkdownImages(urls) ?? false }
        editor.imagePasteHandler = { [weak self] in self?.pasteMarkdownImage() ?? false }
        editor.pasteTable = { [weak self] in self?.pasteTable(explicit: false) ?? false }
        editor.openTableGrid = { [weak self] in self?.openGridTableEditor(nil) }
        editor.registerForDraggedTypes([.fileURL, .png, .tiff])
        editorScroll.hasVerticalScroller = true; editorScroll.hasHorizontalScroller = false; editorScroll.autohidesScrollers = true; editorScroll.borderType = .noBorder; editorScroll.documentView = editor; editorScroll.contentView.postsBoundsChangedNotifications = true
        ruler = LineNumberRuler(editor: editor, scroll: editorScroll); add(ruler, to: canvas)
        documentSplit.isVertical = true; documentSplit.dividerStyle = .thin; documentSplit.delegate = self; documentSplit.addSubview(editorScroll); documentSplit.addSubview(previewScroll); editorScroll.translatesAutoresizingMaskIntoConstraints = true; previewScroll.translatesAutoresizingMaskIntoConstraints = true; add(documentSplit, to: canvas)
        previewScroll.hasVerticalScroller = true; previewScroll.hasHorizontalScroller = true; previewScroll.autohidesScrollers = true; previewScroll.documentView = preview; previewScroll.contentView.postsBoundsChangedNotifications = true
        preview.copyReading = { [weak self] in self?.copyReadingRange($0) }; preview.menuBuilder = { [weak self] in self?.readingContextMenu(offset: $0) ?? NSMenu() }; preview.openAttachment = { [weak self] in self?.showAttachment($0) }
        preview.isEditable = false; preview.isSelectable = true; preview.isRichText = true; preview.textContainerInset = NSSize(width: 32, height: 26); preview.autoresizingMask = [.width]; preview.isVerticallyResizable = true; preview.setAccessibilityLabel("阅读区"); preview.delegate = self; preview.textContainer?.widthTracksTextView = true
        sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: min(340, max(180, preferenceDefaults.object(forKey: "documentSidebarWidth") as? Double ?? 196))); rulerWidth = ruler.widthAnchor.constraint(equalToConstant: showLineNumbers ? 48 : 0)
        searchHeight = searchContainer.heightAnchor.constraint(equalToConstant: 0); tabsHeight = tabRow.heightAnchor.constraint(equalToConstant: 34); toolsHeight = toolsContainer.heightAnchor.constraint(equalToConstant: 42); headerHeight = header.heightAnchor.constraint(equalToConstant: 40); menuRowHeight = menuRow.heightAnchor.constraint(equalToConstant: 40)
        menuBarWidth = windowMenuBar.widthAnchor.constraint(equalToConstant: 310)
        headerMenuLeading = header.leadingAnchor.constraint(equalTo: menuRow.leadingAnchor)
        headerFullLeading = header.leadingAnchor.constraint(equalTo: menuRow.leadingAnchor)
        canvasInsetLeading = canvas.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor); canvasFullLeading = canvas.leadingAnchor.constraint(equalTo: workspaceBody.leadingAnchor)
        // Legacy footer trailing constraints remain inactive; footer has one shared layout.
        statusNormalTrailing = statusRight.trailingAnchor.constraint(lessThanOrEqualTo: kindPopup.leadingAnchor, constant: -10)
        statusReadingTrailing = statusRight.trailingAnchor.constraint(lessThanOrEqualTo: kindPopup.leadingAnchor, constant: -10)
        NSLayoutConstraint.activate([
            navigation.leadingAnchor.constraint(equalTo: root.leadingAnchor), navigation.topAnchor.constraint(equalTo: root.topAnchor), navigation.bottomAnchor.constraint(equalTo: root.bottomAnchor), navigationWidth,
            menuRow.topAnchor.constraint(equalTo: root.topAnchor), menuRow.leadingAnchor.constraint(equalTo: navigation.trailingAnchor), menuRow.trailingAnchor.constraint(equalTo: root.trailingAnchor), menuRowHeight,
            windowMenuBar.leadingAnchor.constraint(equalTo: menuRow.leadingAnchor, constant: 10), windowMenuBar.centerYAnchor.constraint(equalTo: menuRow.centerYAnchor), windowMenuBar.heightAnchor.constraint(equalToConstant: 28), menuBarWidth,
            header.topAnchor.constraint(equalTo: menuRow.topAnchor), headerMenuLeading, header.trailingAnchor.constraint(equalTo: menuRow.trailingAnchor), headerHeight,
            navigationToggleButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 12), navigationToggleButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            sidebarToggleButton.leadingAnchor.constraint(equalTo: navigationToggleButton.trailingAnchor, constant: 4), sidebarToggleButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            branding.leadingAnchor.constraint(equalTo: sidebarToggleButton.trailingAnchor, constant: 8), branding.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            headerActions.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -12), headerActions.centerYAnchor.constraint(equalTo: header.centerYAnchor), headerActions.leadingAnchor.constraint(greaterThanOrEqualTo: branding.trailingAnchor, constant: 12),
            tabRow.topAnchor.constraint(equalTo: menuRow.bottomAnchor), tabRow.leadingAnchor.constraint(equalTo: navigation.trailingAnchor), tabRow.trailingAnchor.constraint(equalTo: root.trailingAnchor), tabsHeight,
            homeButton.leadingAnchor.constraint(equalTo: tabRow.leadingAnchor, constant: 6), homeButton.centerYAnchor.constraint(equalTo: tabRow.centerYAnchor), homeButton.widthAnchor.constraint(equalToConstant: 30),
            tabScroll.leadingAnchor.constraint(equalTo: homeButton.trailingAnchor, constant: 6), tabScroll.topAnchor.constraint(equalTo: tabRow.topAnchor), tabScroll.bottomAnchor.constraint(equalTo: tabRow.bottomAnchor), tabScroll.trailingAnchor.constraint(equalTo: plus.leadingAnchor, constant: -5),
            plus.trailingAnchor.constraint(equalTo: tabRow.trailingAnchor, constant: -5), plus.centerYAnchor.constraint(equalTo: tabRow.centerYAnchor), plus.widthAnchor.constraint(equalToConstant: 40),
            tabsStack.leadingAnchor.constraint(equalTo: tabScroll.contentView.leadingAnchor), tabsStack.topAnchor.constraint(equalTo: tabScroll.contentView.topAnchor), tabsStack.heightAnchor.constraint(equalTo: tabScroll.contentView.heightAnchor),
            searchContainer.topAnchor.constraint(equalTo: tabRow.bottomAnchor), searchContainer.leadingAnchor.constraint(equalTo: navigation.trailingAnchor), searchContainer.trailingAnchor.constraint(equalTo: root.trailingAnchor), searchHeight,
            searchBar.leadingAnchor.constraint(equalTo: searchContainer.leadingAnchor, constant: 18), searchBar.trailingAnchor.constraint(equalTo: searchContainer.trailingAnchor, constant: -18), searchBar.topAnchor.constraint(equalTo: searchContainer.topAnchor, constant: 10), searchBar.heightAnchor.constraint(equalToConstant: 32),
            searchOptionsRow.topAnchor.constraint(equalTo: searchBar.bottomAnchor, constant: 5), searchOptionsRow.leadingAnchor.constraint(equalTo: searchBar.leadingAnchor), searchOptionsRow.heightAnchor.constraint(equalToConstant: 23), searchOptionsRow.trailingAnchor.constraint(lessThanOrEqualTo: searchBar.trailingAnchor),
            replaceBar.topAnchor.constraint(equalTo: searchOptionsRow.bottomAnchor, constant: 6), replaceBar.leadingAnchor.constraint(equalTo: searchBar.leadingAnchor), replaceBar.trailingAnchor.constraint(equalTo: searchBar.trailingAnchor), replaceBar.heightAnchor.constraint(equalToConstant: 32),
            workspaceBody.topAnchor.constraint(equalTo: searchContainer.bottomAnchor), workspaceBody.leadingAnchor.constraint(equalTo: navigation.trailingAnchor), workspaceBody.trailingAnchor.constraint(equalTo: root.trailingAnchor), workspaceBody.bottomAnchor.constraint(equalTo: footer.topAnchor),
            sidebar.topAnchor.constraint(equalTo: workspaceBody.topAnchor), sidebar.bottomAnchor.constraint(equalTo: workspaceBody.bottomAnchor), sidebar.leadingAnchor.constraint(equalTo: workspaceBody.leadingAnchor), sidebarWidth,
            sidebarDivider.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor), sidebarDivider.topAnchor.constraint(equalTo: sidebar.topAnchor), sidebarDivider.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor), sidebarDivider.widthAnchor.constraint(equalToConstant: 5),
            sideTabs.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14), sideTabs.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14), sideTabs.topAnchor.constraint(equalTo: sidebar.topAnchor, constant: 18),
            recentScroll.topAnchor.constraint(equalTo: sideTabs.bottomAnchor, constant: 12), recentScroll.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14), recentScroll.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14), recentScroll.bottomAnchor.constraint(equalTo: clearRecentButton.topAnchor, constant: -10),
            recentStack.leadingAnchor.constraint(equalTo: recentScroll.contentView.leadingAnchor), recentStack.topAnchor.constraint(equalTo: recentScroll.contentView.topAnchor), recentStack.widthAnchor.constraint(equalTo: recentScroll.contentView.widthAnchor),
            clearRecentButton.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 14), clearRecentButton.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14), clearRecentButton.bottomAnchor.constraint(equalTo: sideNote.topAnchor, constant: -18),
            sideNote.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor, constant: 20), sideNote.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor, constant: -14), sideNote.bottomAnchor.constraint(equalTo: sidebar.bottomAnchor, constant: -20),
            canvasInsetLeading, canvas.trailingAnchor.constraint(equalTo: workspaceBody.trailingAnchor), canvas.topAnchor.constraint(equalTo: workspaceBody.topAnchor), canvas.bottomAnchor.constraint(equalTo: workspaceBody.bottomAnchor),
            toolsContainer.leadingAnchor.constraint(equalTo: canvas.leadingAnchor), toolsContainer.trailingAnchor.constraint(equalTo: canvas.trailingAnchor), toolsContainer.topAnchor.constraint(equalTo: canvas.topAnchor), toolsHeight,
            tools.leadingAnchor.constraint(equalTo: toolsContainer.leadingAnchor, constant: 12), tools.trailingAnchor.constraint(equalTo: toolsContainer.trailingAnchor, constant: -12), tools.topAnchor.constraint(equalTo: toolsContainer.topAnchor, constant: 8), tools.bottomAnchor.constraint(equalTo: toolsContainer.bottomAnchor, constant: -8),
            ruler.leadingAnchor.constraint(equalTo: canvas.leadingAnchor), ruler.topAnchor.constraint(equalTo: documentSplit.topAnchor), ruler.bottomAnchor.constraint(equalTo: documentSplit.bottomAnchor), rulerWidth,
            documentSplit.topAnchor.constraint(equalTo: toolsContainer.bottomAnchor), documentSplit.leadingAnchor.constraint(equalTo: ruler.trailingAnchor), documentSplit.trailingAnchor.constraint(equalTo: canvas.trailingAnchor), documentSplit.bottomAnchor.constraint(equalTo: canvas.bottomAnchor),
            footer.leadingAnchor.constraint(equalTo: navigation.trailingAnchor), footer.trailingAnchor.constraint(equalTo: root.trailingAnchor), footer.bottomAnchor.constraint(equalTo: root.bottomAnchor), footer.heightAnchor.constraint(equalToConstant: 34),
            footerContent.leadingAnchor.constraint(equalTo: footer.leadingAnchor, constant: 12), footerContent.trailingAnchor.constraint(equalTo: footer.trailingAnchor, constant: -12), footerContent.centerYAnchor.constraint(equalTo: footer.centerYAnchor),
            kindPopup.widthAnchor.constraint(equalToConstant: 108), codecPopup.widthAnchor.constraint(equalToConstant: 104), endingPopup.widthAnchor.constraint(equalToConstant: 142)
        ])
    }

    private func editorFont() -> NSFont {
        if reading { return NSFont(name: readingFontName, size: fontSize + 1) ?? .systemFont(ofSize: fontSize + 1) }
        return .monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }
    private func applyEditorTabLayout() {
        guard !editor.hasMarkedText() else { return }
        let wasChanging = changing; changing = true
        defer { changing = wasChanging }
        let font = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let style = ReaderTabLayout.paragraphStyle(font: font)
        editor.defaultParagraphStyle = style
        if let storage = editor.textStorage, storage.length > 0 {
            storage.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: storage.length))
        }
        var attributes = editor.typingAttributes
        attributes[.paragraphStyle] = style
        editor.typingAttributes = attributes
    }
    private func applyTheme() {
        if followSystemAppearance { dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        AppIconTheme.apply(AppIconTheme.parse(preferenceDefaults.string(forKey: "iconTheme")), defaults: preferenceDefaults)
        root.color = theme.window; sidebar.color = theme.panel; canvas.color = theme.editor
        menuRow.color = theme.panel; tabRow.color = theme.main; footer.color = theme.panel
        // The context actions sit above the editor. Keeping the container on
        // the editor surface avoids a full-width blue band when a structured
        // document exposes only a few actions on the leading edge.
        toolsContainer.color = theme.editor
        for view in [menuRow, header, tabRow, sidebar, toolsContainer, footer] { view.wantsLayer = true; view.layer?.borderColor = theme.border.cgColor; view.layer?.borderWidth = 0.5 }
        windowMenuBar.applyAppearance(foreground: theme.text, background: theme.panel, highlight: theme.hover)
        navigation.apply(theme: theme)
        for popup in [kindPopup, codecPopup, endingPopup, toolbarOptions!, markdownEditOptions!, sidebarSelector!] { popup.applyTheme(theme) }
        for field in [searchField, replaceField] { field.backgroundColor = theme.editor; field.textColor = theme.text }
        presentationHint.textColor = theme.muted
        markdownStateBadge.textColor = theme.text; markdownStateBadge.backgroundColor = theme.selection
        markdownWritingHint.textColor = theme.accentText
        titleLabel.textColor = theme.text; subtitle.textColor = theme.muted; sideTitle.textColor = theme.muted; sideNote.textColor = theme.muted
        statusLeft.textColor = theme.muted; statusRight.textColor = theme.muted
        findCounter.textColor = theme.muted
        editor.backgroundColor = theme.editor; editor.textColor = theme.text; editor.insertionPointColor = theme.accent
        editor.selectedTextAttributes = [.backgroundColor: theme.selection, .foregroundColor: theme.text]
        previewScroll.backgroundColor = theme.editor
        editorScroll.backgroundColor = theme.editor; preview.backgroundColor = theme.editor; preview.textColor = theme.text
        ruler.ink = theme.muted; ruler.background = theme.panel; ruler.savedInk = theme.saved; ruler.unsavedInk = theme.unsaved; ruler.needsDisplay = true
        for b in buttons { style(b) }
        themeButton.title = followSystemAppearance ? "随系统" : (dark ? "明亮" : "深色")
        refreshTabs(); refreshRecent(); scheduleHighlight(immediate: true)
        if reading || active?.splitPreview == true { renderReading() }
        updateFormattingControl()
        preferencesController?.update(state: preferencesState)
        onHomeStateChange?()
    }
    private func style(_ b: ActionButton) {
        b.fill = b.isEmphasized ? theme.accent : theme.button; b.hoverFill = b.isEmphasized ? theme.accent : theme.hover; b.borderColor = theme.border
        b.ink = b.isEmphasized ? theme.accentForeground : theme.text
    }
    private func refreshTabs() {
        let ids = tabs.map { $0.file.id }
        if ids != tabViewIDs {
            tabsStack.arrangedSubviews.forEach { tabsStack.removeArrangedSubview($0); $0.removeFromSuperview() }
            tabViewIDs = ids; tabTitleButtons = []
            for tab in tabs {
                let id = tab.file.id
                let b = DraggableTabButton(tab.file.title) { [weak self] in
                    if let self = self, let i = self.tabs.firstIndex(where: { $0.file.id == id }) { self.selectTab(i, userInitiated: true) }
                }
                b.doubleClickHandler = { [weak self] in self?.renameDocument(id: id) }
                b.tabID = id; b.controlHeight = 30; b.cornerRadius = 0; b.borderColor = .clear
                b.widthAnchor.constraint(equalToConstant: 116).isActive = true
                let context = NSMenu()
                for (title, action) in [("重命名…", #selector(renameContextTab(_:))), ("关闭此标签", #selector(closeContextTab(_:))), ("关闭其他标签", #selector(closeOtherTabs(_:))), ("关闭全部标签", #selector(closeAllTabs(_:))), ("向左移动", #selector(moveContextLeft(_:))), ("向右移动", #selector(moveContextRight(_:))), ("切换此文件草稿恢复", #selector(toggleContextRecovery(_:))), ("复制路径", #selector(copyContextPath(_:))), ("在 Finder 中显示", #selector(revealContextFile(_:)))] {
                    let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; item.representedObject = id; context.addItem(item)
                }
                b.menu = context
                let x = ActionButton("×") { [weak self] in
                    if let self = self, let i = self.tabs.firstIndex(where: { $0.file.id == id }) { self.closeTab(i) }
                }
                x.fill = .clear; x.ink = theme.muted; x.borderColor = .clear; x.cornerRadius = 0; x.controlHeight = 22; x.horizontalPadding = 0
                x.widthAnchor.constraint(equalToConstant: 22).isActive = true; x.setAccessibilityLabel("关闭 \(tab.file.title)")
                tabsStack.addArrangedSubview(stack([b, x], spacing: 0)); tabTitleButtons.append(b)
            }
        }
        for (index, tab) in tabs.enumerated() {
            let b = tabTitleButtons[index]
            let title = (tab.file.isDirty ? "● " : "") + tab.file.title
            if b.title != title { b.title = title }
            b.fill = index == current ? theme.tabSelected : theme.window; b.ink = index == current ? theme.text : theme.muted
            b.bottomAccent = index == current ? theme.accent : .clear; b.borderColor = .clear; b.hoverFill = theme.hover
            if let cell = b.superview { cell.wantsLayer = true; cell.layer?.backgroundColor = b.fill.cgColor; cell.layer?.borderWidth = 0
                if let close = cell.subviews.compactMap({ $0 as? ActionButton }).first(where: { $0 !== b }) { close.ink = theme.muted; close.fill = b.fill; close.hoverFill = theme.hover }
            }
            b.toolTip = tab.file.url?.path ?? "尚未保存的文档"
            b.constraints.first(where: { $0.firstAttribute == .width && $0.relation == .equal })?.constant = min(210, max(116, CGFloat(tab.file.title.count * 8 + 36)))
        }
        window?.title = "\(active?.file.title ?? "轻阅") — 轻阅旗舰版"
        window?.isDocumentEdited = active?.file.isDirty ?? false
        window?.representedURL = active?.file.url
    }
    private func refreshRecent() {
        recentStack.arrangedSubviews.forEach { recentStack.removeArrangedSubview($0); $0.removeFromSuperview() }
        outlineButtons = []
        if outlineMode { refreshOutlineSidebar(); return }
        updateSidebarTabs()
        let files = recent.filter { FileManager.default.fileExists(atPath: $0) }
        if files.isEmpty {
            let hint = label("打开文件后\n会显示在这里", 12); hint.maximumNumberOfLines = 0
            recentStack.addArrangedSubview(hint)
        }
        for path in files.prefix(15) {
            let row = RecentFileRow(url: URL(fileURLWithPath: path), foreground: theme.text, muted: theme.muted) { [weak self] in self?.openURLs([URL(fileURLWithPath: path)]) }
            row.rowColor = theme.selection; recentStack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: recentStack.widthAnchor).isActive = true
        }
    }
    private func remember(_ url: URL) {
        var items = recent.filter { $0 != url.path }; items.insert(url.path, at: 0); recent = Array(items.prefix(15)); refreshRecent(); refreshRecentMenu()
    }
    @objc func clearRecent(_ sender: Any?) {
        recent = []; preferenceDefaults.removeObject(forKey: "positions"); refreshRecent(); refreshRecentMenu()
    }
    func configureWindowMenus(_ groups: [WindowMenuGroup]) { windowMenuBar.setGroups(groups) }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.action else { return true }
        if action == #selector(toggleSidebar(_:)) { item.state = showingSidebar ? .on : .off }
        if action == #selector(toggleNavigation(_:)) { item.state = showingNavigation ? .on : .off }
        if action == #selector(toggleReading(_:)) { item.state = reading ? .on : .off }
        if action == #selector(toggleFocus(_:)) { item.state = focused ? .on : .off }
        if action == #selector(toggleWrap(_:)) { item.state = wrapping ? .on : .off }
        if action == #selector(toggleCurrentDraftRecovery(_:)) { item.state = active?.recoverDraft == true ? .on : .off }
        if modalDepth > 0 { return false }
        if action == #selector(toggleNavigation(_:)) { return !focused || isHomePresented?() == true }
        if action == #selector(clearRecent(_:)) || action == #selector(showGuide(_:)) || action == #selector(showRestoreNotices(_:)) { return true }
        if restoringWorkspace { return false }
        let documentIndependent: Set<Selector> = [
            #selector(newDocument(_:)), #selector(openDocument(_:)), #selector(openWorkspace(_:)),
            #selector(globalSearch(_:)), #selector(quickOpen(_:)), #selector(showReadingList(_:)),
            #selector(showPreferences(_:)), #selector(toggleTheme(_:)), #selector(checkForUpdates(_:))
        ]
        if documentIndependent.contains(action) { return true }
        if action == #selector(undoEdit(_:)) || action == #selector(redoEdit(_:)) {
            let fieldUndo = (window?.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0.undoManager : nil }
            if reading && fieldUndo == nil { return false }
            let manager = fieldUndo ?? active?.undo
            return action == #selector(undoEdit(_:)) ? manager?.canUndo == true : manager?.canRedo == true
        }
        if action == #selector(formatDocument(_:)) || action == #selector(previewFormatting(_:)) || action == #selector(showFormattingOptions(_:)) { return active != nil && !reading && !shuttingDown && !restoringWorkspace }
        if action == #selector(showFormattingSkips(_:)) { return !lastFormattingSkips.isEmpty && !shuttingDown }
        if action == #selector(formatJSON(_:)) { return active?.kind == .json && !reading }
        let markdownEdits: Set<Selector> = [
            #selector(insertMarkdownTableRow(_:)), #selector(deleteMarkdownTableRow(_:)),
            #selector(insertMarkdownTableColumn(_:)), #selector(deleteMarkdownTableColumn(_:)),
            #selector(alignMarkdownTableLeft(_:)), #selector(alignMarkdownTableCenter(_:)), #selector(alignMarkdownTableRight(_:)),
            #selector(insertBlock(_:)), #selector(pasteMarkdownTable(_:))
        ]
        if markdownEdits.contains(action) { return canEditTable }
        if action == #selector(toggleMarkdownTask(_:)) || action == #selector(insertMarkdownImage(_:)) { return active?.kind == .markdown && !reading }
        if action == #selector(copyCurrentPath(_:)) || action == #selector(revealCurrentFile(_:)) || action == #selector(reloadDocument(_:)) || action == #selector(reopenEncoding(_:)) { return active?.file.url != nil }
        if action == #selector(selectNumberedTab(_:)) { return !tabs.isEmpty && (item.tag == 8 || item.tag < tabs.count) }
        if action == #selector(moveCurrentTabLeft(_:)) { return current > 0 }
        if action == #selector(moveCurrentTabRight(_:)) { return current + 1 < tabs.count }
        return active != nil
    }
    @objc func renameCurrentDocument(_ sender: Any?) { if let id = active?.file.id { renameDocument(id: id) } }
    @objc private func renameContextTab(_ item: NSMenuItem) { if let id = item.representedObject as? UUID { renameDocument(id: id) } }
    private func renameDocument(id: UUID) {
        guard !restoringWorkspace, modalDepth == 0, let i = tabs.firstIndex(where: { $0.file.id == id }) else { return }
        selectTab(i, userInitiated: true); stashCurrent()
        let tab = tabs[i], file = tab.file
        let oldPath = file.url?.path
        let a = NSAlert(); a.messageText = "重命名"
        a.informativeText = file.url == nil ? "先为文档起名；首次保存时再选择位置。" : "修改磁盘上的文件名，尚未保存的正文修改会继续保留在编辑器中。"
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 340, height: 26))
        input.stringValue = file.title == "未命名" ? "未命名.txt" : file.title
        input.setAccessibilityLabel("新的文件名"); a.accessoryView = input
        a.addButton(withTitle: "重命名"); a.addButton(withTitle: "取消")
        a.window.initialFirstResponder = input
        guard runDocumentModal({ a.runModal() }) == .alertFirstButtonReturn else { return }
        do {
            try file.rename(toName: input.stringValue)
            migrateReadingMetadata(tab, oldPath: oldPath)
            tab.automaticallyNamed = false
            if let before = oldPath, let after = file.url?.path, before != after {
                recent = recent.map { $0 == before ? after : $0 }
                var positions = preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
                if let position = positions.removeValue(forKey: before) { positions[after] = position }
                preferenceDefaults.set(positions, forKey: "positions")
                var excluded = excludedDraftPaths
                if excluded.remove(before) != nil { excluded.insert(after) }; excludedDraftPaths = excluded
                remember(file.url!)
            }
            refreshAutomaticKind(tab); refreshTabs(); writeRecovery(); updateStatus("已重命名为 \(file.title)")
        } catch { refreshTabs(); showError(error) }
    }
    func attachRecentMenu(_ menu: NSMenu) { recentMenu = menu; refreshRecentMenu() }
    private func refreshRecentMenu() {
        guard let menu = recentMenu else { return }
        menu.removeAllItems()
        for path in recent {
            let url = URL(fileURLWithPath: path)
            let item = NSMenuItem(title: "\(url.lastPathComponent) — \(url.deletingLastPathComponent().lastPathComponent)", action: #selector(openRecentItem(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = path; item.toolTip = path
            menu.addItem(item)
        }
        if menu.items.isEmpty { let item = NSMenuItem(title: "暂无最近文件", action: nil, keyEquivalent: ""); item.isEnabled = false; menu.addItem(item) }
        menu.addItem(.separator())
        let clear = NSMenuItem(title: "清除最近文件与位置", action: #selector(clearRecent(_:)), keyEquivalent: ""); clear.target = self; menu.addItem(clear)
    }
    @objc private func openRecentItem(_ item: NSMenuItem) { if let path = item.representedObject as? String { openURLs([URL(fileURLWithPath: path)]) } }
    @objc func quickOpen(_ sender: Any?) {
        guard !restoringWorkspace else { return }
        let opened = tabs.map { tab in QuickOpenItem(id: "tab:" + tab.file.id.uuidString, title: tab.file.title, subtitle: tab.file.url?.path ?? "未保存的文本", isOpen: true) }
        let paths = Set(tabs.compactMap { $0.file.url?.standardizedFileURL.path })
        let recentItems = recent.filter { !paths.contains($0) }.map { path in QuickOpenItem(id: "path:" + path, title: URL(fileURLWithPath: path).lastPathComponent, subtitle: path, isOpen: false) }
        quickOpenController?.close()
        quickOpenController = QuickOpenController(items: opened + recentItems) { [weak self] id in
            guard let self = self else { return }
            if id.hasPrefix("tab:") { self.homeActivateQuickItem(id) }
            else if id.hasPrefix("path:") { self.openURLs([URL(fileURLWithPath: String(id.dropFirst(5)))]) }
            self.window?.makeKeyAndOrderFront(nil)
        }
        quickOpenController?.present(relativeTo: window)
    }
    @objc func showDraftManagement(_ sender: Any?) {
        guard !restoringWorkspace else { return }
        let a = NSAlert(); a.messageText = "会话与恢复草稿"
        a.informativeText = "恢复草稿在本机按文档后台保存，不会自动写回原文件。手动关闭标签会移除对应会话与草稿；退出时可选择保留草稿。"
        let recover = NSButton(checkboxWithTitle: "自动保存恢复草稿", target: nil, action: nil); recover.state = recoveryEnabled ? .on : .off
        let session = NSButton(checkboxWithTitle: "启动时恢复上次标签会话", target: nil, action: nil); session.state = restoreSessionEnabled ? .on : .off
        let currentDraft = NSButton(checkboxWithTitle: "当前文件允许保存草稿", target: nil, action: nil); currentDraft.state = active?.recoverDraft == false ? .off : .on; currentDraft.isEnabled = active != nil
        let time = lastDraftSave.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .medium) } ?? "本次尚未保存"
        let detail = label("最近成功写入：" + time)
        let content = NSStackView(views: [recover, session, currentDraft, detail]); content.orientation = .vertical; content.alignment = .leading; content.spacing = 12
        content.frame = NSRect(x: 0, y: 0, width: 400, height: 125); a.accessoryView = content
        a.addButton(withTitle: "应用"); a.addButton(withTitle: "取消"); a.addButton(withTitle: "清除已存草稿")
        let answer = runDocumentModal({ a.runModal() })
        if answer == .alertThirdButtonReturn { clearDraftFiles(); return }
        guard answer == .alertFirstButtonReturn else { return }
        if recoveryEnabled && recover.state == .off {
            guard alert("关闭恢复并清除已存草稿？", "当前编辑内容仍在窗口内，但关闭后无法依靠草稿恢复，请及时保存原文件。", buttons: ["关闭并清除", "取消"]) == .alertFirstButtonReturn else { return }
        }
        recoveryEnabled = recover.state == .on; restoreSessionEnabled = session.state == .on
        preferenceDefaults.set(recoveryEnabled, forKey: "recoveryEnabled"); preferenceDefaults.set(restoreSessionEnabled, forKey: "restoreSession")
        if let tab = active {
            tab.recoverDraft = currentDraft.state == .on
            if let path = tab.file.url?.standardizedFileURL.path {
                var excluded = excludedDraftPaths
                if tab.recoverDraft { excluded.remove(path) } else { excluded.insert(path) }
                excludedDraftPaths = excluded
            }
        }
        writeRecovery(); updateStatus("会话与草稿设置已更新")
    }
    @objc func toggleCurrentDraftRecovery(_ sender: Any?) {
        guard let tab = active else { return }
        if tab.recoverDraft && alert("排除此文档的恢复草稿？", "当前内容仍在编辑器中，已存草稿会清除；关闭前请保存原文件。", buttons: ["排除并清除", "取消"]) != .alertFirstButtonReturn { return }
        tab.recoverDraft.toggle()
        if let path = tab.file.url?.standardizedFileURL.path {
            var paths = excludedDraftPaths
            if tab.recoverDraft { paths.remove(path) } else { paths.insert(path) }
            excludedDraftPaths = paths
        }
        writeRecovery(); updateStatus(tab.recoverDraft ? "当前文档允许恢复草稿" : "当前文档已排除恢复草稿")
    }
    private func clearDraftFiles() {
        guard alert("清除全部恢复草稿？", "不会删除原文件或窗口内的编辑内容。继续编辑后，已启用恢复的文档会重新生成草稿。", buttons: ["清除", "取消"]) == .alertFirstButtonReturn else { return }
        recoveryTask?.cancel(); persistenceGeneration += 1
        workspace.clearDrafts { [weak self] error in
            if let error = error { self?.showError(error) }
            else { self?.lastDraftSave = nil; self?.updateStatus("已清除草稿 · 继续编辑后按设置重新保存") }
        }
    }
    @objc func showRestoreNotices(_ sender: Any?) {
        _ = alert("会话恢复详情", restoreNotices.isEmpty ? "没有恢复错误。" : restoreNotices.joined(separator: "\n"), buttons: ["关闭"])
    }
    private func rememberPosition(_ tab: ReaderTab) {
        guard let path = tab.file.url?.path else { return }
        var positions = preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
        positions[path] = [Double(tab.selection.location), Double(tab.selection.length), Double(tab.scroll.x), Double(tab.scroll.y), Double(tab.readingScroll.y), tab.isReading ? 1 : 0, Double(tab.sourceAnchor)]
        if positions.count > 100 { positions = positions.filter { recent.prefix(80).contains($0.key) || $0.key == path } }
        preferenceDefaults.set(positions, forKey: "positions")
    }
    private func restorePosition(_ tab: ReaderTab) {
        guard let path = tab.file.url?.path else { return }
        do {
            if try readingListStore.reconcileIdentity(path: path) || readingListStore.invalidatedPaths.contains(path) {
                tab.sourceAnchor = 0; tab.selection = NSRange(location: 0, length: 0)
                tab.hasWorkspacePosition = true
                pendingFileOffsets[path] = 0
                return
            }
        } catch { updateStatus("文件身份无法读取 · \(error.localizedDescription)") }
        if let item = readingListStore.item(for: path) {
            tab.sourceAnchor = min(item.sourceAnchor, tab.file.text.utf16.count)
            tab.selection = NSRange(location: tab.sourceAnchor, length: 0)
            tab.hasWorkspacePosition = true
            return
        }
        guard let p = (preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]])?[path], p.count >= 5,
              p.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 100_000_000 }) else { return }
        tab.selection = NSRange(location: Int(p[0]), length: Int(p[1]))
        tab.scroll = NSPoint(x: p[2], y: p[3]); tab.readingScroll = NSPoint(x: 0, y: p[4])
        if p.count >= 7 { tab.isReading = p[5] == 1; tab.sourceAnchor = min(Int(p[6]), tab.file.text.utf16.count) }
    }

    @objc func newDocument(_ sender: Any?) {
        if modalDepth > 0 { deferredDocumentMutations.append { [weak self] in self?.newDocument(sender) }; return }
        if restoringWorkspace { pendingNewDocument = true; return }
        stashCurrent()
        var number = 1; while tabs.contains(where: { $0.file.title == "新文件 \(number).txt" }) { number += 1 }
        let file = TextFile(); file.suggestedName = "新文件 \(number).txt"
        let newTab = ReaderTab(file); newTab.automaticallyNamed = true; tabs.append(newTab); selectTab(tabs.count - 1, stash: false); scheduleRecovery()
        onDocumentActivated?()
    }
    @objc func openDocument(_ sender: Any?) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false
        p.message = "打开本机文本文件 · TXT / JSON / YAML / MD / 配置文件"
        if runDocumentModal({ p.runModal() }) == .OK { openURLs(p.urls) }
    }
    @objc func openWorkspace(_ sender: Any?) {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false; panel.prompt = "打开工作区"
        guard runDocumentModal({ panel.runModal() }) == .OK, let root = panel.url else { return }
        workspaceRoot = root.standardizedFileURL; preferenceDefaults.set(workspaceRoot?.path, forKey: "workspaceRoot")
        let controller = WorkspaceBrowserWindow(rootURL: root, defaults: preferenceDefaults)
        controller.openFile = { [weak self] url in self?.openURLs([url]) }
        controller.rootChanged = { [weak self] root in self?.workspaceRoot = root; self?.preferenceDefaults.set(root.path, forKey: "workspaceRoot") }
        retainResource(controller); controller.showWindow(nil)
    }
    @objc private func openWorkspacePath(_ item: NSMenuItem) {
        if let target = item.representedObject as? [String: Any], let path = target["path"] as? String, let offset = target["offset"] as? Int {
            pendingFileOffsets[URL(fileURLWithPath: path).standardizedFileURL.path] = offset
            openURLs([URL(fileURLWithPath: path)]); return
        }
        if let url = item.representedObject as? URL { openURLs([url]) }
    }
    @objc func globalSearch(_ sender: Any?) {
        let root: URL
        if let workspaceRoot { root = workspaceRoot }
        else {
            let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.prompt = "选择工作区"
            guard runDocumentModal({ panel.runModal() }) == .OK, let selected = panel.url else { return }
            root = selected.standardizedFileURL; workspaceRoot = root; preferenceDefaults.set(root.path, forKey: "workspaceRoot")
        }
        let controller = GlobalSearchWindow(rootURL: root)
        controller.openResult = { [weak self] url, offset in
            guard let self else { return }
            self.pendingFileOffsets[url.standardizedFileURL.path] = offset; self.openURLs([url])
        }
        controller.canReplaceFile = { [weak self] url in
            guard let self else { return false }
            return !self.tabs.contains { $0.file.url?.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL }
        }
        retainResource(controller); controller.showWindow(nil)
    }
    @objc func showReadingList(_ sender: Any?) {
        let controller = ReadingListWindow(store: readingListStore)
        controller.sourceLengthProvider = { [weak self] item in self?.homeOpenDocumentText[item.path]?.utf16.count }
        controller.openItem = { [weak self] item in
            guard let self else { return }
            self.pendingFileOffsets[URL(fileURLWithPath: item.path).standardizedFileURL.path] = item.sourceAnchor
            self.openURLs([URL(fileURLWithPath: item.path)])
        }
        retainResource(controller); controller.present(relativeTo: window)
    }
    @objc func addCurrentToReadingList(_ sender: Any?) {
        guard let path = active?.file.url?.path else { updateStatus("未保存文档不能加入阅读清单"); return }
        do { _ = try readingListStore.upsert(path: path, pinned: true, sourceAnchor: currentSourceOffset()); try readingListStore.save(); updateStatus("已加入阅读清单") }
        catch { updateStatus("阅读清单保存失败 · \(error.localizedDescription)") }
    }
    @objc func markCurrentRead(_ sender: Any?) {
        guard let path = active?.file.url?.path else { return }
        do { _ = try readingListStore.upsert(path: path, completed: true, progress: 1, sourceAnchor: currentSourceOffset()); try readingListStore.save(); updateStatus("已标记为已读") }
        catch { updateStatus("阅读清单保存失败 · \(error.localizedDescription)") }
    }
    @objc func toggleBookmark(_ sender: Any?) {
        guard let tab = active else { return }
        let offset = currentSourceOffset(), source = tab.file.text as NSString
        let line = source.lineRange(for: NSRange(location: min(offset, source.length), length: 0))
        let existing = bookmarkStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path)
            .first { $0.sourceAnchor >= line.location && $0.sourceAnchor <= NSMaxRange(line) }
        do {
            if let existing { _ = bookmarkStore.remove(id: existing.id) }
            else { _ = try bookmarkStore.add(documentID: tab.file.id, path: tab.file.url?.path, sourceAnchor: offset, text: tab.file.text) }
            try bookmarkStore.save(); updateStatus(existing == nil ? "已添加当前位置书签" : "已移除当前位置书签")
        } catch { showError(error) }
    }
    @objc func showBookmarks(_ sender: Any?) {
        guard let tab = active else { return }
        let menu = NSMenu(title: "当前文档书签")
        for bookmark in bookmarkStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path) {
            let item = NSMenuItem(title: bookmark.label, action: #selector(jumpBookmark(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = bookmark.sourceAnchor; menu.addItem(item)
        }
        if menu.items.isEmpty { menu.addItem(NSMenuItem(title: "暂无书签 · ⌘D 添加", action: nil, keyEquivalent: "")) }
        menu.popUp(positioning: nil, at: NSPoint(x: 20, y: 0), in: tools)
    }
    @objc private func jumpBookmark(_ item: NSMenuItem) {
        if let offset = item.representedObject as? Int { pushNavigation(); scrollToSource(offset) }
    }
    private func migrateReadingMetadata(_ tab: ReaderTab, oldPath: String?) {
        guard let path = tab.file.url?.path, path != oldPath else { return }
        let changedAnnotations = annotationStore.migratePath(documentID: tab.file.id, oldPath: oldPath, newPath: path)
        let changedBookmarks = bookmarkStore.migratePath(documentID: tab.file.id, oldPath: oldPath, newPath: path)
        do {
            if changedBookmarks > 0 { try bookmarkStore.save() }
            if changedAnnotations > 0 { let result = annotationStore.save(); if !result.errors.isEmpty { updateStatus(result.errors.joined(separator: "；")) } }
            if let oldPath, let entry = readingListStore.item(for: oldPath) {
                _ = try readingListStore.upsert(path: path, pinned: entry.pinned, completed: entry.completed, progress: entry.progress, sourceAnchor: entry.sourceAnchor, lastLine: entry.lastLine, lastOpenedAt: entry.lastOpenedAt ?? entry.updatedAt)
                _ = readingListStore.remove(path: oldPath); try readingListStore.save()
            }
        } catch { updateStatus("文件已保存，阅读记录迁移失败 · \(error.localizedDescription)") }
    }
    private func repairAnnotations(_ tab: ReaderTab) {
        let items = annotationStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path)
        guard !items.isEmpty else { return }
        let repairs = items.map { AnnotationAnchorResolver.repair($0, in: tab.file.text) }
        if annotationStore.applyAnchorRepairs(repairs) > 0 {
            let result = annotationStore.save()
            if !result.errors.isEmpty { updateStatus(result.errors.joined(separator: "；")) }
        }
    }
    func openURLs(_ urls: [URL]) {
        openURLs(urls, fromHome: isHomePresented?() ?? false)
    }
    private func openURLs(_ urls: [URL], fromHome: Bool) {
        if modalDepth > 0 { deferredDocumentMutations.append { [weak self] in self?.openURLs(urls, fromHome: fromHome) }; return }
        var seen = Set<String>()
        let urls = urls.filter { seen.insert($0.resolvingSymlinksInPath().standardizedFileURL.path).inserted }
        if fromHome { pendingHomePaths.formUnion(urls.map { $0.standardizedFileURL.path }) }
        if restoringWorkspace { deferredOpenURLs += urls; return }
        for url in urls {
            let resolved = url.resolvingSymlinksInPath().standardizedFileURL
            if let i = tabs.firstIndex(where: { $0.file.url?.resolvingSymlinksInPath().standardizedFileURL == resolved }) {
                let requestPath = url.standardizedFileURL.path
                if let path = tabs[i].file.url?.path {
                    do {
                        if try readingListStore.reconcileIdentity(path: path) || readingListStore.invalidatedPaths.contains(path) {
                            tabs[i].sourceAnchor = 0; tabs[i].selection = NSRange(location: 0, length: 0)
                            pendingFileOffsets[path] = 0; pendingFileOffsets[requestPath] = 0
                        }
                    } catch { updateStatus("文件身份无法读取 · \(error.localizedDescription)") }
                }
                if let actualPath = tabs[i].file.url?.standardizedFileURL.path, actualPath != requestPath,
                   let offset = pendingFileOffsets.removeValue(forKey: requestPath) { pendingFileOffsets[actualPath] = offset }
                if pendingHomePaths.remove(url.standardizedFileURL.path) != nil {
                    stashCurrent()
                    prepareHomeOpening(tabs[i])
                    selectTab(i, stash: false, userInitiated: true)
                } else { selectTab(i, userInitiated: true) }
                onDocumentActivated?(); continue
            }
            guard openingPaths.insert(resolved.path).inserted else { continue }
            let identityPath = TextFile.locationIdentity(url).path
            let pathRevision = openPathRevisions[identityPath] ?? 0
            if tabs.count >= 200 {
                updateStatus("最多同时打开200份文档"); openingPaths.remove(resolved.path)
                pendingHomePaths.remove(url.standardizedFileURL.path)
                pendingFileOffsets.removeValue(forKey: url.standardizedFileURL.path)
                continue
            }
            openingGeneration += 1; let openToken = openingGeneration
            let progress = ReaderOperation(title: "打开 \(url.lastPathComponent)", parent: window); operation = progress
            statusLeft.stringValue = "正在读取 \(url.lastPathComponent)…"
            fileOpenQueue.async { [weak self] in
                let result = Result { try TextFile.open(url) }
                DispatchQueue.main.async {
                    guard let self = self else { progress.finish(); return }
                    self.performDocumentMutation { [weak self] in
                        guard let self = self, !self.shuttingDown else { progress.finish(); return }
                        guard self.openPathRevisions[identityPath, default: 0] == pathRevision else { progress.finish(); return }
                        self.openingPaths.remove(resolved.path)
                        guard !progress.cancelled else {
                            self.pendingHomePaths.remove(url.standardizedFileURL.path)
                            self.pendingFileOffsets.removeValue(forKey: url.standardizedFileURL.path)
                            progress.finish(); self.updateStatus("打开已取消"); return
                        }
                        switch result {
                        case .success(let file):
                            progress.stage("正在解析…")
                            // Yield once between reading and native presentation so cancellation
                            // can be processed before building the view.
                            DispatchQueue.main.async {
                                guard !progress.cancelled else {
                                    self.pendingHomePaths.remove(url.standardizedFileURL.path)
                                    self.pendingFileOffsets.removeValue(forKey: url.standardizedFileURL.path)
                                    progress.finish(); return
                                }
                                self.performDocumentMutation {
                                    guard self.openPathRevisions[identityPath, default: 0] == pathRevision else { progress.finish(); return }
                                    self.stashCurrent()
                                    if self.tabs.count == 1, let initial = self.tabs.first, initial.file.url == nil, initial.file.text.isEmpty, initial.file.suggestedName == nil || initial.automaticallyNamed { self.tabs.removeAll() }
                                    self.unavailableReadingPaths.remove(url.standardizedFileURL.path)
                                    let tab = ReaderTab(file); tab.recoverDraft = !self.excludedDraftPaths.contains(url.standardizedFileURL.path); self.restorePosition(tab)
                                    if self.pendingHomePaths.remove(url.standardizedFileURL.path) != nil { self.prepareHomeOpening(tab) }
                                    progress.stage("正在排版…")
                                    self.tabs.append(tab); self.selectTab(self.tabs.count - 1, stash: false, userInitiated: true); self.remember(url); self.scheduleRecovery()
                                    self.onDocumentActivated?()
                                    if self.window?.isVisible == false { self.showWindow(nil) }
                                    progress.finish()
                                    if self.openingGeneration == openToken { self.operation = nil }
                                }
                            }
                        case .failure(let error):
                            self.unavailableReadingPaths.insert(url.standardizedFileURL.path)
                            progress.finish()
                            self.pendingHomePaths.remove(url.standardizedFileURL.path)
                            self.pendingFileOffsets.removeValue(forKey: url.standardizedFileURL.path)
                            if self.onDocumentOpenFailure?(error) != true { self.showError(error) }
                        }
                    }
                }
            }
        }
    }
    private func stashCurrent() {
        guard let tab = active else { return }
        editor.breakUndoCoalescing()
        tab.selection = editor.selectedRange()
        if reading { tab.readingScroll = previewScroll.contentView.bounds.origin }
        else { tab.scroll = editorScroll.contentView.bounds.origin }
        if !reading { tab.file.text = editor.string }
        tab.isReading = reading
        if !restoringLocation { tab.sourceAnchor = currentSourceOffset() }
        rememberPosition(tab)
        updateReadingListProgress()
    }
    private func selectTab(_ index: Int, stash: Bool = true, userInitiated: Bool = false) {
        lastFormattingSkips = []
        guard modalDepth == 0 else { return }
        guard tabs.indices.contains(index) else { return }
        formattingGeneration += 1
        if stash { stashCurrent() }
        changing = true
        for button in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { button.isHidden = true }
        for (i, tab) in tabs.enumerated() where i != index { tab.releasePresentation() }
        installedPresentation = nil
        preview.textStorage?.setAttributedString(NSAttributedString(string: ""))
        pendingFind = nil
        changing = true; current = index
        guard let tab = active else { changing = false; return }
        reading = tab.isReading
        editor.tabUndo = tab.undo
        editor.string = tab.file.text; editor.font = editorFont(); applyEditorTabLayout()
        editor.setSelectedRange(NSRange(location: min(tab.selection.location, (editor.string as NSString).length), length: min(tab.selection.length, max(0, (editor.string as NSString).length - tab.selection.location))))
        kindPopup.selectItem(at: tab.automaticKind ? 0 : (TextKind.allCases.firstIndex(of: tab.kind) ?? 0) + 1)
        codecPopup.selectItem(at: TextCodec.allCases.firstIndex(of: tab.file.codec) ?? 0)
        endingPopup.selectItem(at: [.lf, .crlf, .cr, .mixed].firstIndex(of: tab.file.lineEnding) ?? 0)
        ruler.updateLines(editor.string)
        if reading { editor.clearTableVisuals() }
        updateWrap(); refreshTabs(); updateStatus(); scheduleHighlight(immediate: !reading)
        updateModeControls()
        if let path = tab.file.url?.standardizedFileURL.path, let pending = pendingFileOffsets[path] {
            tab.sourceAnchor = min(max(0, pending), tab.file.text.utf16.count)
        }
        let anchor = tab.sourceAnchor
        let needsDeferredRestore = tab.hasWorkspacePosition
        if reading || active?.splitPreview == true { renderReading() }
        window?.contentView?.layoutSubtreeIfNeeded()
        if reading || needsDeferredRestore { scrollToSource(anchor); tab.hasWorkspacePosition = false }
        else {
            restoringLocation = true
            scrollDocument(editorScroll, to: tab.scroll)
            restoringLocation = false
        }
        if needsDeferredRestore {
            // Workspace restoration can finish before AppKit has laid out the
            // context toolbar. Reapply the source anchor after that layout so
            // the first line cannot sit underneath the toolbar on launch.
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active?.file.id == tab.file.id, tab.sourceAnchor == anchor else { return }
                self.window?.contentView?.layoutSubtreeIfNeeded()
                self.updateContextToolbar()
                self.layoutDocumentPanes()
                self.scrollToSource(anchor)
            }
        }
        scheduleSearch(); scheduleSelectionHighlight(); updateChangeMarks()
        if let path = tab.file.url?.standardizedFileURL.path, let offset = pendingFileOffsets.removeValue(forKey: path) {
            scrollToSource(offset)
            if !reading { editor.setSelectedRange(NSRange(location: min(max(0, offset), editor.string.utf16.count), length: 0)) }
        }
        window?.makeFirstResponder(reading ? preview : editor)
        changing = false
        if userInitiated {
            do { try recordReadingPosition(explicitSelection: true) }
            catch { updateStatus("阅读记录保存失败 · \(error.localizedDescription)") }
            if let path = tab.file.url?.path { readingListStore.acknowledgeInvalidation(path: path) }
            onReadingSelection?()
        }
        scheduleRecovery(); checkExternalFile(tab)
    }
    @objc func saveDocument(_ sender: Any?) { _ = saveCurrent() }
    @objc func undoEdit(_ sender: Any?) {
        if let field = window?.firstResponder as? NSTextView, field.isFieldEditor { field.undoManager?.undo(); return }
        guard !reading, let undo = active?.undo, undo.canUndo else { return }
        editor.breakUndoCoalescing(); window?.makeFirstResponder(editor); undo.undo()
    }
    @objc func redoEdit(_ sender: Any?) {
        if let field = window?.firstResponder as? NSTextView, field.isFieldEditor { field.undoManager?.redo(); return }
        guard !reading, let undo = active?.undo, undo.canRedo else { return }
        editor.breakUndoCoalescing(); window?.makeFirstResponder(editor); undo.redo()
    }
    @objc func saveAs(_ sender: Any?) { _ = saveCurrent(saveAs: true) }
    @discardableResult private func saveCurrent(saveAs: Bool = false, overwrite: Bool = false, chosenDestination: URL? = nil) -> Bool {
        guard let tab = active else { return true }
        stashCurrent()
        var destination: URL? = chosenDestination
        if chosenDestination == nil && (saveAs || tab.file.url == nil) {
            let panel = NSSavePanel(); panel.nameFieldStringValue = tab.file.url?.lastPathComponent ?? "未命名.txt"
            panel.canCreateDirectories = true; panel.message = "保存到本机，保留所选编码与换行符"
            if tab.file.url == nil, let name = tab.file.suggestedName { panel.nameFieldStringValue = name }
            if let dir = tab.file.url?.deletingLastPathComponent() { panel.directoryURL = dir }
            guard runDocumentModal({ panel.runModal() }) == .OK, let url = panel.url else { return false }
            destination = url
        }
        do {
            let oldPath = tab.file.url?.path
            try tab.file.save(to: destination, allowOverwrite: overwrite)
            migrateReadingMetadata(tab, oldPath: oldPath)
            if let path = tab.file.url?.path { try readingListStore.refreshIdentityAfterSave(path: path) }
            try recordReadingPosition(explicitSelection: oldPath == nil)
            refreshAutomaticKind(tab)
            if !tab.recoverDraft, let path = tab.file.url?.path { var excluded = excludedDraftPaths; excluded.insert(path); excludedDraftPaths = excluded }
            if let url = tab.file.url { remember(url) }
            tab.savedText = tab.file.text; updateChangeMarks()
            refreshTabs(); updateStatus("已保存"); writeRecoveryAndWait(); return true
        } catch TextFileError.externalChange {
            let result = alert("文件已在外部修改", "为避免覆盖其他程序的修改，请选择处理方式。当前编辑内容仍然保留。", buttons: ["另存为", "取消", "覆盖磁盘文件"])
            if result == .alertFirstButtonReturn { return saveCurrent(saveAs: true) }
            if result == .alertThirdButtonReturn { return saveCurrent(overwrite: true, chosenDestination: destination) }
            return false
        } catch TextFileError.mixedLineEndings {
            let result = alert("文件包含混合换行", "继续保存需要统一换行符。请选择目标格式，或取消以保留当前编辑内容。", buttons: ["统一为 LF", "取消", "统一为 CRLF"])
            if result == .alertSecondButtonReturn { return false }
            tab.file.lineEnding = result == .alertFirstButtonReturn ? .lf : .crlf
            endingPopup.selectItem(at: result == .alertFirstButtonReturn ? 0 : 1)
            // Keep the Save As destination selected earlier.
            do { let oldPath = tab.file.url?.path; try tab.file.save(to: destination, allowOverwrite: overwrite); migrateReadingMetadata(tab, oldPath: oldPath); if let path = tab.file.url?.path { try readingListStore.refreshIdentityAfterSave(path: path) }; try recordReadingPosition(explicitSelection: oldPath == nil); refreshAutomaticKind(tab); refreshTabs(); updateStatus("已保存"); writeRecoveryAndWait(); return true }
            catch { showError(error); return false }
        } catch { showError(error); return false }
    }
    @objc func closeCurrent(_ sender: Any?) { closeTab(current) }
    @objc func saveAllDocuments(_ sender: Any?) {
        guard !savingAll && !restoringWorkspace else { return }
        stashCurrent(); savingAll = true
        let selected = active?.file.id
        var summary = ""
        defer {
            savingAll = false
            if let id = selected, let i = tabs.firstIndex(where: { $0.file.id == id }) { selectTab(i) }
            writeRecovery()
            updateStatus(summary)
        }
        let ids = tabs.filter { $0.file.isDirty && (!$0.file.text.isEmpty || $0.file.url != nil || $0.file.suggestedName != nil && !$0.automaticallyNamed) }.map { $0.file.id }
        var count = 0
        for id in ids {
            guard let i = tabs.firstIndex(where: { $0.file.id == id }) else { continue }
            selectTab(i)
            guard saveCurrent() else { summary = "保存全部已停止 · 已保存 \(count) 份，其余内容仍保留"; return }
            count += 1
        }
        summary = "保存全部完成 · \(count) 份"
    }
    @objc func closeAllTabs(_ sender: Any?) {
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { return }
        closeBatch = true
        defer { closeBatch = false; if tabs.isEmpty { window?.performClose(nil) }; writeRecovery() }
        let ids = tabs.map { $0.file.id }
        for id in ids.reversed() { if let i = tabs.firstIndex(where: { $0.file.id == id }), !closeTab(i) { break } }
    }
    private func reorderTab(id: UUID, insertion: Int) {
        guard let from = tabs.firstIndex(where: { $0.file.id == id }) else { return }
        stashCurrent(); let selected = active?.file.id
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: min(tabs.count, max(0, insertion > from ? insertion - 1 : insertion)))
        current = tabs.firstIndex(where: { $0.file.id == selected }) ?? 0
        refreshTabs(); writeRecovery()
    }
    @objc func moveCurrentTabLeft(_ sender: Any?) { if let id = active?.file.id, current > 0 { reorderTab(id: id, insertion: current - 1) } }
    @objc func moveCurrentTabRight(_ sender: Any?) { if let id = active?.file.id, current + 1 < tabs.count { reorderTab(id: id, insertion: current + 2) } }
    @objc private func moveContextLeft(_ item: NSMenuItem) { if let i = contextIndex(item), i > 0 { reorderTab(id: tabs[i].file.id, insertion: i - 1) } }
    @objc private func moveContextRight(_ item: NSMenuItem) { if let i = contextIndex(item), i + 1 < tabs.count { reorderTab(id: tabs[i].file.id, insertion: i + 2) } }
    @objc private func toggleContextRecovery(_ item: NSMenuItem) { if let i = contextIndex(item) { selectTab(i); toggleCurrentDraftRecovery(nil) } }
    @discardableResult private func closeTab(_ index: Int) -> Bool {
        // Closing a tab is destructive for an untitled buffer. All small-close
        // entry points share this confirmation, including keyboard and menus.
        // Ignore nested close requests while a modal prompt owns the document.
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { return false }
        guard tabs.indices.contains(index) else { return true }
        // Keep the current editor/undo/selection intact when the user cancels.
        if index == current { stashCurrent() } else { selectTab(index) }
        let tabID = tabs[index].file.id
        let isUntitledDirty = tabs[index].file.url == nil && tabs[index].file.isDirty
            && (!tabs[index].file.text.isEmpty || (tabs[index].file.suggestedName != nil && !tabs[index].automaticallyNamed))
        if isUntitledDirty {
            let result = alert("未保存的临时文档", "这份新文档尚未保存。确定丢弃这份临时文档吗？", buttons: ["丢弃临时文档", "取消"])
            if result != .alertFirstButtonReturn { return false }
            if let error = workspace.removeDraftsAndWait(ids: [tabID]) {
                showError(error)
                return false
            }
        } else if let file = active?.file, file.isDirty && (!file.text.isEmpty || file.url != nil || file.suggestedName != nil && active?.automaticallyNamed != true) {
            let result = alert("保存“\(active!.file.title)”的修改？", "保存会写回本机文件。", buttons: ["保存", "取消", "不保存"])
            if result == .alertFirstButtonReturn {
                if !saveCurrent() { return false }
            } else if result == .alertThirdButtonReturn {
                // Discard only the recoverable edit, never the formal file.
                // Finish this before closing so an immediate process exit
                // cannot resurrect an edit the user explicitly abandoned.
                if let error = workspace.removeDraftsAndWait(ids: [tabID]) {
                    showError(error); return false
                }
            } else { return false }
        }
        tabs[index].releasePresentation()
        changing = true; tabs.remove(at: index)
        installedPresentation = nil; preview.textStorage?.setAttributedString(NSAttributedString(string: ""))
        changing = false
        if tabs.isEmpty { current = 0; refreshTabs(); if !closeBatch { window?.performClose(nil) } }
        else { selectTab(min(index, tabs.count - 1), stash: false) }
        writeRecovery()
        return true
    }
    private func confirmDocumentsClosure(allowKeep: Bool = false, skipUntitled: Bool = false) -> (confirmed: Bool, discarded: Set<UUID>) {
        stashCurrent()
        let selectedID = active?.file.id
        defer { if let index = tabs.firstIndex(where: { $0.file.id == selectedID }) { selectTab(index) } }
        var discarded = Set<UUID>()
        for index in tabs.indices where tabs[index].file.isDirty && (!tabs[index].file.text.isEmpty || tabs[index].file.url != nil || tabs[index].file.suggestedName != nil && !tabs[index].automaticallyNamed) {
            selectTab(index)
            let tab = tabs[index]
            // Skip only untitled documents that explicitly participate in
            // recovery. An excluded draft must still receive a safety prompt.
            if skipUntitled && tab.file.url == nil && recoveryEnabled && tab.recoverDraft { continue }
            let canKeep = allowKeep && recoveryEnabled && tab.recoverDraft
            let choices = canKeep ? ["保存", "取消", "保留草稿", "不保存"] : ["保存", "取消", "不保存"]
            let detail = canKeep ? "可保存原文件，或保留本机草稿供下次恢复。" : "此文档没有启用恢复草稿，退出前请保存或明确放弃修改。"
            let result = alert("如何处理“\(tab.file.title)”的修改？", detail, buttons: choices)
            let choice = result.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard (0..<choices.count).contains(choice) else { return (false, []) }
            if result == .alertSecondButtonReturn { return (false, []) }
            if result == .alertFirstButtonReturn && !saveCurrent() { return (false, []) }
            if (!canKeep && result == .alertThirdButtonReturn) || (canKeep && result.rawValue == NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + 3) { discarded.insert(tab.file.id) }
        }
        return (true, discarded)
    }
    func confirmQuit() -> Bool {
        if shuttingDown { return true }
        guard modalDepth == 0 else { return false }
        if restoringWorkspace { updateStatus("正在恢复上次会话，请稍候再退出"); return false }
        let outcome = confirmDocumentsClosure(allowKeep: true, skipUntitled: recoveryEnabled)
        guard outcome.confirmed else { return false }
        do { try homeRecordCurrentReading() } catch { updateStatus("阅读清单保存失败 · \(error.localizedDescription)"); return false }
        recoveryTask?.cancel()
        if !tabs.isEmpty {
            stashCurrent()
            let snapshot = workspaceSnapshot(discarding: outcome.discarded)
            let result = workspace.saveAndWait(session: snapshot.0, drafts: snapshot.1)
            if !result.errors.isEmpty { updateStatus("会话或草稿保存失败"); showPersistenceErrors(result.errors); return false }
        } else { workspace.flush() }
        automaticSaveTimer?.invalidate(); automaticSaveTimer = nil
        shuttingDown = true
        return true
    }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !restoringWorkspace, modalDepth == 0 else { return false }
        // Closing the window hides it; the tab workspace stays in memory and
        // is persisted, matching the behavior users expect from editors. The
        // separate Quit command still runs the full save/keep-draft/abandon flow.
        let outcome = confirmDocumentsClosure(skipUntitled: recoveryEnabled)
        guard outcome.confirmed else { return false }
        do { try homeRecordCurrentReading() } catch { updateStatus("阅读清单保存失败 · \(error.localizedDescription)"); return false }
        recoveryTask?.cancel(); searchTask?.cancel(); searchCancellation?.cancel(); searchCancellation = nil; searchVersion += 1
        // A window close is a lifecycle boundary. Complete the write before
        // AppKit hides the window so an immediate process exit cannot lose the
        // temporary document.
        let snapshot = workspaceSnapshot(discarding: outcome.discarded)
        let result = workspace.saveAndWait(session: snapshot.0, drafts: snapshot.1)
        if !result.errors.isEmpty {
            updateStatus("关闭前的会话或草稿保存失败")
            showPersistenceErrors(result.errors)
            return false
        }
        return true
    }
    override func showWindow(_ sender: Any?) {
        if tabs.isEmpty && createsInitialDocument { newDocument(nil) }
        super.showWindow(sender)
    }
    @objc func nextTab(_ sender: Any?) { if !tabs.isEmpty { selectTab((current + 1) % tabs.count, userInitiated: true) } }
    @objc func previousTab(_ sender: Any?) { if !tabs.isEmpty { selectTab((current + tabs.count - 1) % tabs.count, userInitiated: true) } }
    @objc func selectNumberedTab(_ sender: NSMenuItem) {
        if !tabs.isEmpty { selectTab(sender.tag == 8 ? tabs.count - 1 : min(sender.tag, tabs.count - 1), userInitiated: true) }
    }
    private func contextIndex(_ item: NSMenuItem) -> Int? { guard let id = item.representedObject as? UUID else { return nil }; return tabs.firstIndex { $0.file.id == id } }
    @objc private func closeContextTab(_ item: NSMenuItem) { if let i = contextIndex(item) { closeTab(i) } }
    @objc private func closeOtherTabs(_ item: NSMenuItem) {
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { return }
        guard let keep = item.representedObject as? UUID else { return }
        let ids = tabs.map { $0.file.id }.filter { $0 != keep }
        for id in ids.reversed() { if let i = tabs.firstIndex(where: { $0.file.id == id }), !closeTab(i) { return } }
        if let i = tabs.firstIndex(where: { $0.file.id == keep }) { selectTab(i) }
    }
    @objc private func copyContextPath(_ item: NSMenuItem) {
        guard let i = contextIndex(item), let url = tabs[i].file.url else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path, forType: .string)
    }
    @objc private func revealContextFile(_ item: NSMenuItem) { if let i = contextIndex(item), let url = tabs[i].file.url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc func copyCurrentPath(_ sender: Any?) {
        guard let url = active?.file.url else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path, forType: .string)
    }
    @objc func revealCurrentFile(_ sender: Any?) { if let url = active?.file.url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc func becameActive() {
        guard !shuttingDown, let tab = active, tab.file.url != nil else { return }
        checkExternalFile(tab)
    }
    @objc func reloadDocument(_ sender: Any?) {
        guard let tab = active, let url = tab.file.url else { return }
        if tab.file.isDirty && alert("重新载入磁盘文件？", "当前尚未保存的修改将被放弃。", buttons: ["取消", "重新载入"]) != .alertSecondButtonReturn { return }
        do { let file = try TextFile.open(url); tabs[current] = ReaderTab(file); selectTab(current, stash: false); writeRecovery() }
        catch { showError(error) }
    }
    @objc func keepExternalEdits(_ sender: Any?) {
        externalConflictID = nil
        for control in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { control.isHidden = true }
        updateContextToolbar(); updateStatus("当前修改已保留，保存时仍会检查磁盘冲突")
    }
    @objc func acceptExternalVersion(_ sender: Any?) {
        reloadDocument(sender)
        if active?.file.id != externalConflictID {
            externalConflictID = nil
            for control in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { control.isHidden = true }
            updateContextToolbar(); updateStatus("已接纳磁盘版本")
        }
    }
    @objc func recheckExternalVersion(_ sender: Any?) { if let tab = active { checkExternalFile(tab) } }
    func textDidChange(_ notification: Notification) {
        guard !changing, !reading, let tab = active else { return }
        lastFormattingSkips = []
        tab.file.text = editor.string
        applyEditorTabLayout()
        tab.releasePresentation()
        if !tab.splitPreview { installedPresentation = nil; preview.textStorage?.setAttributedString(NSAttributedString(string: "")) }
        scheduleSplitRender()
        updateChangeMarks()
        if !lineIndexUpdated { ruler.updateLines(editor.string) }
        lineIndexUpdated = false; ruler.needsDisplay = true
        refreshTabs(); updateStatus(); scheduleHighlight(delay: isCursorInPipeLine() ? 0.05 : 0.3); scheduleRecovery(); scheduleSearch(); scheduleSelectionHighlight()
    }
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard textView === editor else { return false }
        if !changing, !reading, let replacement = replacementString {
            ruler.applyEdit(range: affectedCharRange, replacement: replacement)
            lineIndexUpdated = true
        }
        return true
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        guard !changing else { return }
        updateStatus(); scheduleSelectionHighlight()
        guard !restoringLocation, !restoringWorkspace, notification.object as? NSTextView === displayedTextView,
              let tab = active else { return }
        let offset = min(displayedTextView.selectedRange().location, displayedTextView.string.utf16.count)
        tab.sourceAnchor = reading ? (tab.rendered?.sourceRange(forDisplayOffset: offset).location ?? offset) : offset
        updateReadingListProgress()
        scheduleRecovery()
    }
    @objc private func scrolled() {
        ruler.needsDisplay = true
        guard !changing, !restoringLocation, !restoringWorkspace, liveResizeAnchor == nil else { return }
        active?.sourceAnchor = currentSourceOffset()
        if reading { updateStatus(); highlightOutline() }
        updateReadingListProgress(); scheduleRecovery()
    }
    private func sourceLine(at offset: Int) -> Int {
        var low = 0, high = ruler.starts.count
        while low < high {
            let middle = (low + high) / 2
            if ruler.starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return max(1, low)
    }
    private func recordReadingPosition(explicitSelection: Bool = false) throws {
        guard !restoringWorkspace, !changing, let tab = active, let path = tab.file.url?.path else { return }
        if explicitSelection { suppressedReadingPaths.remove(path) }
        guard !suppressedReadingPaths.contains(path), explicitSelection || readingListStore.item(for: path) != nil else { return }
        let anchor = min(max(0, tab.sourceAnchor), tab.file.text.utf16.count)
        let progress = min(1, max(0, Double(anchor) / Double(max(1, tab.file.text.utf16.count))))
        let line = sourceLine(at: anchor)
        if !explicitSelection, let previous = readingListStore.item(for: path),
           previous.sourceAnchor == anchor, previous.lastLine == line,
           previous.progress == (previous.completed ? 1 : progress) { return }
        _ = try readingListStore.upsert(path: path, progress: progress, sourceAnchor: anchor,
                                       lastLine: line, lastOpenedAt: explicitSelection ? Date() : nil)
    }
    private func updateReadingListProgress() {
        guard !restoringWorkspace, !changing, !restoringLocation else { return }
        do { try recordReadingPosition() } catch { updateStatus("阅读清单更新失败 · \(error.localizedDescription)"); return }
        readingListSaveTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do { try self.readingListStore.save(); self.onHomeStateChange?() }
            catch { self.updateStatus("阅读清单写入失败 · \(error.localizedDescription)") }
        }
        readingListSaveTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: task)
    }
    private func cancelFind() { if searchVisible { hideFind() } else if focused { toggleFocus(nil) } }
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)), !textView.hasMarkedText() { cancelFind(); return true }
        return false
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)), !textView.hasMarkedText() { cancelFind(); return true }
        return false
    }
    private func updateStatus(_ message: String? = nil) {
        updateMarkdownWritingState()
        guard let file = active?.file else { return }
        let text = editor.string as NSString
        let location = min(editor.selectedRange().location, text.length)
        var low = 0, high = ruler.starts.count
        while low < high { let mid = (low + high) / 2; if ruler.starts[mid] <= location { low = mid + 1 } else { high = mid } }
        let line = max(1, low)
        // UTF-16 columns avoid scanning very long JSON lines on every selection change.
        let column = location - ruler.starts[max(0, min(line - 1, ruler.starts.count - 1))] + 1
        if reading {
            let view = preview
            let maximum = max(1, view.bounds.height - previewScroll.contentSize.height)
            let progress = min(100, max(0, Int(previewScroll.contentView.bounds.origin.y / maximum * 100)))
            statusRight.stringValue = "阅读 · \(progress)%"
        } else { statusRight.stringValue = "行 \(line)，列 \(column)" }
        statusLeft.stringValue = message ?? "\(file.isDirty ? "未保存" : "已保存") · \(file.url?.path ?? "新建本机文本")"
        statusLeft.toolTip = file.url?.path
        formatButton.isEnabled = active != nil && !restoringWorkspace && !reading
    }
    private func isCursorInPipeLine() -> Bool {
        guard canEditTable, editor.string.contains("|") else { return false }
        let ns = editor.string as NSString
        let loc = min(editor.selectedRange().location, ns.length)
        let line = ns.substring(with: ns.lineRange(for: NSRange(location: loc, length: 0)))
        return line.contains("|") || editor.activeEditorTable(at: loc) != nil
    }
    private func applyHighlightNow() {
        guard !reading, let tab = active, let storage = editor.textStorage, !editor.hasMarkedText() else { return }
        changing = true
        if storage.length <= 200_000 {
            let font = editorFont()
            TextFeatures.highlight(storage, kind: tab.kind, palette: theme.palette, font: font)
            if tab.kind == .markdown {
                let tables = TextFeatures.applyEditorTables(to: storage, kind: tab.kind, palette: theme.palette, font: font)
                editor.updateTableVisuals(tables, theme: theme)
            } else {
                editor.clearTableVisuals()
            }
            if let diagnostic = TextFeatures.diagnostic(tab.file.text, kind: tab.kind) { updateStatus(diagnostic) }
        } else {
            storage.removeAttribute(.kern, range: NSRange(location: 0, length: storage.length))
            storage.addAttributes([.font: editorFont(), .foregroundColor: theme.text], range: NSRange(location: 0, length: storage.length))
            editor.clearTableVisuals()
            updateStatus("大文本模式 · 已暂停高亮与实时检查")
        }
        editor.typingAttributes = [.font: editorFont(), .foregroundColor: theme.text]
        applyEditorTabLayout()
        changing = false
        paintSearchMatches()
        editor.updateTableActionBar()
    }
    private func scheduleHighlight(delay: TimeInterval = 0.3, immediate: Bool = false) {
        highlightTask?.cancel(); generation += 1
        if immediate {
            applyHighlightNow()
            return
        }
        let token = generation
        let task = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == token else { return }
            self.applyHighlightNow()
        }
        highlightTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
    }
    @objc func systemAppearanceChanged() { if followSystemAppearance { applyTheme() } }
    @objc func toggleTheme(_ sender: Any?) {
        followSystemAppearance = false; dark.toggle()
        preferenceDefaults.set(false, forKey: "followSystemAppearance"); preferenceDefaults.set(dark, forKey: "dark"); applyTheme()
    }
    @objc func toggleSidebar(_ sender: Any?) {
        setSidebarVisible(!showingSidebar)
    }
    private func setSidebarVisible(_ visible: Bool) {
        let anchor = currentSourceOffset()
        if !visible { returnFocusFromHiddenRegion(sidebar) }
        showingSidebar = visible
        preferenceDefaults.set(visible, forKey: "documentSidebarVisible")
        updateModeControls()
        if reading { updateReadingWidth(); scrollToSource(anchor) } else { updateWrap() }
    }
    @objc func toggleNavigation(_ sender: Any?) {
        guard !focused || isHomePresented?() == true else { return }
        setNavigationVisible(!showingNavigation)
    }
    private func setNavigationVisible(_ visible: Bool) {
        if !visible { returnFocusFromHiddenRegion(navigation) }
        ReaderDefaults.setNavigationVisible(visible, in: preferenceDefaults)
    }
    @objc private func navigationVisibilityChanged() {
        let anchor = currentSourceOffset()
        if !showingNavigation { returnFocusFromHiddenRegion(navigation) }
        updateModeControls()
        if reading { updateReadingWidth(); scrollToSource(anchor) } else { updateWrap() }
    }
    private func returnFocusFromHiddenRegion(_ region: NSView) {
        guard let responder = window?.firstResponder as? NSView, responder.isDescendant(of: region) else { return }
        window?.makeFirstResponder(displayedTextView)
    }
    private func updateNavigationLayout() {
        let visible = !focused && showingNavigation
        navigation.isHidden = !visible
        navigationWidth.constant = visible ? (root.bounds.width < 1100 ? 60 : 148) : 0
        navigation.update(currentTitle: active?.file.title, selected: "document", compact: root.bounds.width < 1100)
        navigationToggleButton.isEnabled = !focused
        navigationToggleButton.setAccessibilityLabel(showingNavigation ? "收起页面导航" : "显示页面导航")
        navigationToggleButton.toolTip = focused ? "退出专注后可显示页面导航" : (showingNavigation ? "收起页面导航" : "显示页面导航")
    }
    @objc func toggleFocus(_ sender: Any?) {
        let anchor = currentSourceOffset(); focused.toggle(); updateModeControls(); updateReadingWidth(); scrollToSource(anchor)
    }
    private func updateModeControls() {
        let hideSidebar = focused || !showingSidebar
        sidebar.isHidden = hideSidebar
        sidebarToggleButton.title = ""; sidebarToggleButton.setAccessibilityLabel(showingSidebar ? "收起侧栏" : "展开侧栏")
        sidebarToggleButton.toolTip = (showingSidebar ? "收起侧栏" : "展开侧栏") + " · ⌘B"
        menuRow.isHidden = false; windowMenuBar.isHidden = true; menuRowHeight.constant = 40
        headerMenuLeading.isActive = !focused; headerFullLeading.isActive = focused
        canvasInsetLeading.isActive = !hideSidebar; canvasFullLeading.isActive = hideSidebar
        tabsHeight.constant = focused ? 0 : 34; tabRow.isHidden = focused
        headerHeight.constant = 40; branding.isHidden = false
        updateNavigationLayout()
        focusButton.isHidden = !focused; saveButton.isHidden = reading
        saveButton.isEmphasized = !reading; readButton.isEmphasized = reading; formatButton.isEmphasized = false
        [saveButton!, readButton!, formatButton!].forEach { style($0) }
        titleLabel.stringValue = active?.file.title ?? "轻阅"
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitle.stringValue = reading ? "正在阅读" : "编辑原文"
        focusButton.title = focused ? "退出专注" : "专注"
        toolbarOptions.menu?.items.first(where: { $0.action == #selector(toggleFocus(_:)) })?.title = focused ? "退出专注" : "专注阅读"
        readButton.title = reading ? "编辑原文" : "返回预览"
        let kind = active?.kind
        let md = kind == .markdown, json = kind == .json || kind == .jsonc
        splitButton.isHidden = !md || reading; splitButton.title = active?.splitPreview == true ? "关闭分屏" : "分屏编辑"
        structureButton.isHidden = !json
        toolbarCopyButton.isHidden = true
        toolbarOptions.isHidden = false
        // Markdown has source-structure commands. TXT stays a literal editor;
        // its old generic insertion dropdown is intentionally not shown.
        markdownEditOptions.isHidden = !md || reading
        markdownEditOptions.menu?.items.first?.title = "Markdown 编辑 ▾"
        markdownEditOptions.setAccessibilityLabel("Markdown 编辑")
        markdownEditOptions.menu?.items.last?.isHidden = !md
        presentationHint.isHidden = true
        markdownStateBadge.isHidden = !md || reading; markdownWritingHint.isHidden = true
        updateMarkdownWritingState()
        returnPositionButton.isEnabled = active?.navigation.isEmpty == false
        navigation.update(currentTitle: active?.file.title, selected: "document", compact: root.bounds.width < 1100)
        formatButton.isHidden = reading
        formatToolbarGroup.isHidden = reading
        formatButton.isEnabled = active != nil && !restoringWorkspace && !reading
        formatOptionsMenu.isEnabled = formatButton.isEnabled
        updateFormattingControl()
        presentationHint.stringValue = md ? (reading ? "Markdown 预览 · 需要修改时点击编辑原文" : active?.splitPreview == true ? "左侧编辑 · 右侧预览" : "Markdown 原文 · 可开启分屏编辑") : ""
        kindPopup.isHidden = reading; codecPopup.isHidden = reading; endingPopup.isHidden = reading; statusLeft.isHidden = false
        replaceBar.isHidden = !replacementVisible
        editorScroll.isHidden = reading; previewScroll.isHidden = !reading && active?.splitPreview != true
        ruler.isHidden = reading || !showLineNumbers; rulerWidth.constant = reading || !showLineNumbers ? 0 : 48
        window?.contentView?.layoutSubtreeIfNeeded(); updateContextToolbar()
        layoutDocumentPanes(); updateSidebarTabs()
    }
    private func updateMarkdownWritingState() {
        guard active?.kind == .markdown, !reading else { return }
        let selected = editor.selectedRange()
        if let item = MarkdownListEditing.item(in: editor.string, at: selected.location) {
            markdownStateBadge.stringValue = "  \(item.task ? "任务列表" : item.ordered ? "有序列表" : "无序列表") · 第 \(item.level + 1) 层 · 选区 \(selected.length)  "
        } else {
            markdownStateBadge.stringValue = "  Markdown 正文 · 选区 \(selected.length)  "
        }
    }
    private func updateContextToolbar() {
        let width = max(100, canvas.bounds.width - 24)
        updateFormattingControl()
        let height = tools.arrange(width: width)
        if abs(toolsHeight.constant - (height + 16)) > 0.5 { toolsHeight.constant = height + 16 }
    }
    private func updateSidebarTabs() {
        sidebarSelector.selectItem(at: outlineMode ? 0 : 1)
        clearRecentButton.isHidden = outlineMode
        for (button, selected) in [(sidebarRecentButton, !outlineMode), (sidebarOutlineButton, outlineMode)] {
            guard let button = button else { continue }; button.fill = selected ? theme.panel : theme.window; button.ink = selected ? theme.text : theme.muted
            button.borderColor = .clear; button.bottomAccent = selected ? theme.accent : .clear; button.hoverFill = theme.hover
        }
    }
    @objc private func sidebarSelectionChanged(_ sender: NSPopUpButton) { setSidebarOutline(sender.indexOfSelectedItem == 0) }
    private func setSidebarOutline(_ value: Bool) { outlineMode = value; preferenceDefaults.set(value, forKey: "documentSidebarOutline"); refreshRecent() }
    @objc func toggleWrap(_ sender: Any?) { wrapping.toggle(); preferenceDefaults.set(wrapping, forKey: "wrapping"); wrapButton.title = wrapping ? "自动换行 ✓" : "自动换行"; updateWrap() }
    private func updateWrap() {
        editorScroll.hasHorizontalScroller = !wrapping && !reading
        editor.isHorizontallyResizable = !wrapping
        editor.autoresizingMask = wrapping ? [.width] : []
        editor.textContainer?.widthTracksTextView = wrapping
        editor.textContainer?.containerSize = NSSize(width: wrapping ? max(100, editorScroll.contentSize.width - 36) : 1_000_000, height: CGFloat.greatestFiniteMagnitude)
        if wrapping { editor.setFrameSize(NSSize(width: editorScroll.contentSize.width, height: max(editorScroll.contentSize.height, editor.frame.height))) }
        ruler.needsDisplay = true
    }
    private func changeFont(_ delta: CGFloat) {
        active?.sourceAnchor = currentSourceOffset()
        fontSize = min(30, max(10, fontSize + delta)); preferenceDefaults.set(Double(fontSize), forKey: "fontSize")
        editor.font = editorFont(); applyEditorTabLayout(); scheduleHighlight(); if reading || active?.splitPreview == true { renderReading() }
    }
    @objc func increaseFont(_ sender: Any?) { changeFont(1) }
    @objc func decreaseFont(_ sender: Any?) { changeFont(-1) }
    @objc func validateDocument(_ sender: Any?) {
        guard let tab = active else { return }
        let diagnostic = TextFeatures.diagnostic(tab.file.text, kind: tab.kind)
        let supported = tab.kind == .json || tab.kind == .jsonc
        updateStatus(diagnostic ?? (supported ? "检查通过" : tab.kind == .yaml ? "未发现缩进 Tab（仅基础检查）" : "此类型没有完整校验器"))
    }
    @objc func toggleLineNumbers(_ sender: Any?) {
        showLineNumbers.toggle(); preferenceDefaults.set(showLineNumbers, forKey: "lineNumbers"); updateModeControls()
    }
    @objc func changeReadingWidth(_ sender: NSMenuItem) {
        let anchor = currentSourceOffset(); readingWidth = CGFloat(sender.tag == 5000 ? 1_000_000 : sender.tag)
        preferenceDefaults.set(Double(readingWidth), forKey: "readingWidth"); updateReadingWidth(); scrollToSource(anchor)
    }
    @objc func closeOtherDocuments(_ sender: Any?) {
        guard let id = active?.file.id else { return }; let item = NSMenuItem(); item.representedObject = id; closeOtherTabs(item)
    }
    @objc func showDiagnostics(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "9"
        let details = ["Mac \(version) · 构建 \(build)", "原生 AppKit / TextKit", "打开文件上限 50 MiB，富预览上限 50 万 UTF-16 单元", "当前标签数：\(tabs.count)"] + restoreNotices + (active?.mediaNotices ?? [])
        _ = alert("打开与阅读诊断", details.joined(separator: "\n"), buttons: ["关闭"])
    }
    @objc func checkForUpdates(_ sender: Any?) {
        updateRequest?.cancel(); updateStatus("正在检查 Mac 更新…")
        let build = Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "8") ?? 8
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.6.4"
        updateRequest = QingyueUpdateService.checkMac(currentBuild: build, currentVersion: version) { [weak self] result in
            guard let self else { return }; self.updateRequest = nil
            switch result {
            case .success(let release?):
                let title = release.version.map { "发现 Mac \($0.stringValue)" } ?? "发现 Mac 构建 \(release.build ?? build)"
                if self.alert(title, "打开 GitHub 发布页下载 Mac 更新。", buttons: ["打开发布页", "稍后"]) == .alertFirstButtonReturn { NSWorkspace.shared.open(release.url) }
            case .success(nil): self.updateStatus("没有比当前版本更新的 Mac 发布包")
            case .failure(let error): self.updateStatus("更新检查未完成 · \(error.localizedDescription)")
            }
        }
    }
    private func selectedSourceRangeForAnnotation() -> NSRange? {
        guard let tab = active else { return nil }
        if !reading { return editor.selectedRange().length > 0 ? editor.selectedRange() : nil }
        guard let rendered = tab.rendered else { return nil }
        let selected = preview.selectedRange()
        guard selected.length > 0 else { return nil }
        let start = rendered.sourceRange(forDisplayOffset: selected.location)
        let end = rendered.sourceRange(forDisplayOffset: NSMaxRange(selected))
        let location = min(start.location, end.location)
        let finish = max(NSMaxRange(start), NSMaxRange(end))
        return finish > location ? NSRange(location: location, length: finish - location) : nil
    }
    @objc func addAnnotation(_ sender: Any?) {
        guard let tab = active, let range = selectedSourceRangeForAnnotation() else { updateStatus("先选择一段正文，再添加批注"); return }
        let source = tab.file.text as NSString
        guard range.location >= 0, range.length > 0, NSMaxRange(range) <= source.length else { return }
        let quote = source.substring(with: range)
        let beforeStart = max(0, range.location - 160)
        let before = source.substring(with: NSRange(location: beforeStart, length: range.location - beforeStart))
        let afterLength = min(160, source.length - NSMaxRange(range))
        let after = source.substring(with: NSRange(location: NSMaxRange(range), length: afterLength))
        let note = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 26)); note.placeholderString = "备注（可选）"
        let tags = NSTextField(frame: NSRect(x: 0, y: 0, width: 360, height: 26)); tags.placeholderString = "标签，用逗号分隔（可选）"
        let content = NSStackView(views: [note, tags]); content.orientation = .vertical; content.spacing = 8; content.frame = NSRect(x: 0, y: 0, width: 360, height: 62)
        let alert = NSAlert(); alert.messageText = "添加批注"; alert.informativeText = String(quote.prefix(400)); alert.accessoryView = content
        alert.addButton(withTitle: "保存批注"); alert.addButton(withTitle: "取消")
        guard runDocumentModal({ alert.runModal() }) == .alertFirstButtonReturn else { return }
        let draft = AnnotationDraft(documentID: tab.file.id, path: tab.file.url?.path, sourceStart: range.location, sourceEnd: NSMaxRange(range), quote: quote, contextBefore: before, contextAfter: after, note: note.stringValue, tags: tags.stringValue.split(separator: ",").map { String($0) })
        do { _ = try annotationStore.add(draft); let result = annotationStore.save(); updateStatus(result.errors.isEmpty ? "批注已保存到本机" : result.errors.joined(separator: "；")) }
        catch { updateStatus("批注保存失败 · \(error.localizedDescription)") }
    }
    @objc func showAnnotations(_ sender: Any?) {
        guard let tab = active else { return }
        repairAnnotations(tab)
        let controller = AnnotationPanelWindow(store: annotationStore, documentID: tab.file.id, path: tab.file.url?.path)
        controller.jump = { [weak self, weak tab] annotation in
            guard let self, let tab, let index = self.tabs.firstIndex(where: { $0 === tab }) else { return }
            if self.active !== tab { self.selectTab(index) }
            self.pushNavigation(); self.scrollToSource(annotation.sourceStart)
            self.updateStatus("已跳转到批注 · " + annotation.anchorState.label)
        }
        controller.onChange = { [weak self] in self?.paintAnnotationMatches(); self?.updateStatus("批注已更新") }
        retainResource(controller); controller.present(relativeTo: window)
    }
    @objc private func jumpAnnotation(_ item: NSMenuItem) {
        guard let id = item.representedObject as? UUID, let tab = active,
              let annotation = annotationStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path).first(where: { $0.id == id }) else { return }
        pushNavigation(); scrollToSource(annotation.sourceStart); updateStatus("已跳转到批注 · \(annotation.anchorState.label)")
    }
    @objc func exportReadingBriefMarkdown(_ sender: Any?) { exportReadingBrief(asHTML: false) }
    @objc func exportReadingBriefHTML(_ sender: Any?) { exportReadingBrief(asHTML: true) }
    private func exportReadingBrief(asHTML: Bool) {
        guard let tab = active else { return }
        repairAnnotations(tab)
        let rendered = tab.rendered ?? ReadingDocument.build(text: tab.file.text, kind: tab.kind, palette: theme.palette, fontSize: tab.kind == .plain ? fontSize : fontSize + 1, readingFontName: readingFontName, lineSpacing: readingLineSpacing, paragraphSpacing: readingParagraphSpacing)
        let headings = rendered.headings.map { ReadingBriefHeading(title: $0.title, sourceStart: $0.sourceRange.location) }
        let annotations = annotationStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path)
        let length = max(1, tab.file.text.utf16.count)
        let input = ReadingBriefInput(title: tab.file.title, sourcePath: tab.file.url?.path, sourceText: tab.file.text, progressPercent: min(100, max(0, Int((Double(currentSourceOffset()) / Double(length) * 100).rounded()))), generatedAt: Date(), headings: headings, annotations: annotations)
        do {
            let output = try asHTML ? ReadingBriefExporter.buildHTML(input) : ReadingBriefExporter.buildMarkdown(input)
            let panel = NSSavePanel(); panel.allowedContentTypes = asHTML ? [.html] : [.plainText]
            panel.nameFieldStringValue = (tab.file.title as NSString).deletingPathExtension + (asHTML ? "-阅读简报.html" : "-阅读简报.md")
            panel.canCreateDirectories = true; panel.prompt = "导出"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard !tabs.contains(where: { $0.file.url?.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL }) else { updateStatus("简报不能覆盖已打开的源文件"); return }
            try Data(output.utf8).write(to: url, options: .atomic); updateStatus("已导出阅读简报 · \(url.lastPathComponent)")
        } catch { updateStatus("阅读简报导出失败 · \(error.localizedDescription)") }
    }
    private func lineNumber(in text: String, offset: Int) -> Int {
        let source = text as NSString; let end = min(source.length, max(0, offset)); var line = 1
        for index in 0..<end where source.character(at: index) == 10 { line += 1 }
        return line
    }
    private var preferencesState: ReaderPreferencesState {
        let base = ReadingTypography.base(in: preferenceDefaults)
        return ReaderPreferencesState(themeID: themeID, dark: dark, followSystem: followSystemAppearance,
                               showLineNumbers: showLineNumbers, wrapping: wrapping, fontSize: fontSize,
                               readingFontName: base.fontName, readingLineSpacing: base.lineSpacing,
                               readingParagraphSpacing: base.paragraphSpacing, readingWidth: base.width,
                               iconTheme: AppIconTheme.parse(preferenceDefaults.string(forKey: "iconTheme")),
                               readingRhythm: ReadingRhythm.stored(in: preferenceDefaults))
    }

    private func applyPreferences(_ state: ReaderPreferencesState) {
        let anchor = active?.sourceAnchor ?? currentSourceOffset()
        themeID = state.themeID
        followSystemAppearance = state.followSystem
        dark = state.followSystem ? systemDark : state.dark
        showLineNumbers = state.showLineNumbers
        wrapping = state.wrapping
        fontSize = min(30, max(10, state.fontSize))
        readingFontName = ["PingFang SC", "Songti SC", "system"].contains(state.readingFontName) ? state.readingFontName : "PingFang SC"
        readingLineSpacing = min(40, max(0, state.readingLineSpacing))
        readingParagraphSpacing = min(40, max(0, state.readingParagraphSpacing))
        readingWidth = [520, 680, 840, 1_000_000].contains(where: { abs($0 - state.readingWidth) < 0.5 }) ? state.readingWidth : 680
        let defaults = preferenceDefaults
        defaults.set(themeID.rawValue, forKey: "readerThemeID")
        defaults.set(themeID == .coffee ? "WarmPaper" : dark ? "Dark" : "Light", forKey: "readerTheme")
        defaults.set(followSystemAppearance, forKey: "followSystemAppearance")
        defaults.set(dark, forKey: "dark")
        defaults.set(showLineNumbers, forKey: "lineNumbers")
        defaults.set(wrapping, forKey: "wrapping")
        defaults.set(Double(fontSize), forKey: "fontSize")
        defaults.set(readingFontName, forKey: "readingFont")
        defaults.set(Double(readingLineSpacing), forKey: "lineSpacing")
        defaults.set(Double(readingParagraphSpacing), forKey: "paragraphSpacing")
        defaults.set(Double(readingWidth), forKey: "readingWidth")
        state.readingRhythm.persist(in: defaults)
        let typography = ReadingRhythm.stored(in: defaults).typography(in: defaults)
        readingFontName = typography.fontName; readingLineSpacing = typography.lineSpacing
        readingParagraphSpacing = typography.paragraphSpacing; readingWidth = typography.width
        AppIconTheme.apply(state.iconTheme, defaults: preferenceDefaults)
        ruler.isHidden = reading || !showLineNumbers
        rulerWidth.constant = reading || !showLineNumbers ? 0 : 48
        wrapButton.title = wrapping ? "自动换行 ✓" : "自动换行"
        window?.contentView?.layoutSubtreeIfNeeded()
        editor.font = editorFont(); applyEditorTabLayout()
        updateWrap()
        applyTheme()
        if reading || active?.splitPreview == true {
            active?.sourceAnchor = anchor
            renderReading()
        }
        // Keep the file/line or reading-progress status visible while settings
        // are applied; the preferences window already reflects the change.
        updateStatus()
    }

    @objc func showPreferences(_ sender: Any?) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(state: preferencesState)
        }
        preferencesController?.onChange = { [weak self] state in self?.applyPreferences(state) }
        preferencesController?.update(state: preferencesState)
        onHomeStateChange?()
        preferencesController?.present(relativeTo: window)
    }
    @objc func toggleReading(_ sender: Any?) {
        guard let tab = active else { return }
        let anchor = currentSourceOffset()
        pendingFind = nil
        formattingGeneration += 1
        stashCurrent(); reading.toggle(); tab.isReading = reading; tab.sourceAnchor = anchor
        updateModeControls()
        if reading || active?.splitPreview == true {
            if reading { editor.clearTableVisuals() }
            renderReading()
        } else {
            tab.releasePresentation(); installedPresentation = nil; preview.textStorage?.setAttributedString(NSAttributedString(string: "")); editor.font = editorFont(); applyEditorTabLayout(); updateWrap(); scheduleHighlight(immediate: true)
        }
        scrollToSource(anchor); scheduleSearch(); scheduleSelectionHighlight()
        window?.makeFirstResponder(reading ? preview : editor); updateStatus()
    }
    private var displayedTextView: NSTextView { reading ? preview : editor }
    private func visibleOffset(in view: NSTextView) -> Int {
        guard let lm = view.layoutManager, let tc = view.textContainer, !view.string.isEmpty else { return 0 }
        let rect = view.visibleRect.offsetBy(dx: -view.textContainerOrigin.x, dy: -view.textContainerOrigin.y)
        let glyphs = lm.glyphRange(forBoundingRect: rect, in: tc)
        let visible = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let selected = view.selectedRange()
        if selected.location >= visible.location && selected.location <= NSMaxRange(visible) { return selected.location }
        let top = NSPoint(x: 2, y: max(0, rect.minY + 5))
        return min(lm.characterIndex(for: top, in: tc, fractionOfDistanceBetweenInsertionPoints: nil), view.string.utf16.count)
    }
    private func currentSourceOffset() -> Int {
        let offset = visibleOffset(in: displayedTextView)
        return reading ? (active?.rendered?.sourceRange(forDisplayOffset: offset).location ?? offset) : offset
    }
    private func scrollDocument(_ scroll: NSScrollView, to point: NSPoint) {
        let clip = scroll.contentView
        var proposed = clip.bounds
        proposed.origin = point
        // scroll(to:) accepts out-of-range origins. A short document must stay
        // at the top even when its caret/source anchor is on the final line.
        clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
        scroll.reflectScrolledClipView(clip)
    }
    private func scrollToSource(_ offset: Int) {
        guard let tab = active else { return }
        let view = displayedTextView
        let point = reading ? (tab.rendered?.displayRange(forSourceOffset: offset).location ?? offset) : offset
        let location = max(0, min(point, view.string.utf16.count))
        guard let lm = view.layoutManager else { return }
        restoringLocation = true
        defer { restoringLocation = false }
        lm.ensureLayout(forCharacterRange: NSRange(location: location, length: 0))
        view.setSelectedRange(NSRange(location: location, length: 0))
        let y: CGFloat
        if location == view.string.utf16.count {
            if !lm.extraLineFragmentRect.isEmpty { y = lm.extraLineFragmentRect.minY }
            else if location > 0 { y = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: location - 1), effectiveRange: nil).minY }
            else { y = 0 }
        }
        else {
            let glyph = lm.glyphIndexForCharacter(at: location)
            y = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        let scroll = reading ? previewScroll : editorScroll
        scrollDocument(scroll, to: NSPoint(x: 0, y: max(0, y + view.textContainerOrigin.y - 6)))
        tab.sourceAnchor = min(max(0, offset), tab.file.text.utf16.count)
    }
    private func updateReadingWidth() {
        guard reading || active?.splitPreview == true else { return }
        let available = max(100, previewScroll.contentSize.width)
        let literal = active?.kind == .plain
        let width = literal ? max(100, available - editor.textContainerInset.width * 2)
            : min(max(100, available - 48), readingWidth)
        let margin = literal ? editor.textContainerInset.width : max(24, (available - width) / 2)
        preview.textContainerInset = NSSize(width: margin, height: literal ? editor.textContainerInset.height : 26)
        preview.setFrameSize(NSSize(width: max(available, width + margin * 2), height: max(previewScroll.contentSize.height, preview.frame.height)))
        preview.textContainer?.widthTracksTextView = false
        preview.textContainer?.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
        if let storage = preview.textStorage {
            ReadingMediaLoader.resizeAttachments(in: storage, maxWidth: width)
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                if let attachment = value as? NSTextAttachment, !(attachment is ReadingImageAttachment), let image = attachment.image {
                    let scaled = min(width, image.size.width)
                    attachment.bounds = NSRect(x: 0, y: 0, width: scaled, height: image.size.height * scaled / max(1, image.size.width))
                }
            }
        }
    }
    func windowWillStartLiveResize(_ notification: Notification) { liveResizeAnchor = currentSourceOffset() }
    func windowDidEndLiveResize(_ notification: Notification) {
        if let anchor = liveResizeAnchor, reading { updateReadingWidth(); scrollToSource(anchor) }
        liveResizeAnchor = nil
    }
    func windowDidResize(_ notification: Notification) {
        saveIsolatedWindowFrame()
        if navigationWidth != nil {
            updateNavigationLayout()
        }
        if sidebarWidth != nil { sidebarWidth.constant = min(max(180, CGFloat(preferenceDefaults.object(forKey: "documentSidebarWidth") as? Double ?? 196)), min(340, max(180, root.bounds.width - navigationWidth.constant - 420))) }
        if toolsHeight != nil { updateContextToolbar() }
        layoutDocumentPanes()
        guard reading, let anchor = liveResizeAnchor ?? active?.sourceAnchor else { updateWrap(); editor.updateTableActionBar(); editor.needsDisplay = true; return }
        updateReadingWidth(); scrollToSource(anchor)
    }
    func windowDidMove(_ notification: Notification) { saveIsolatedWindowFrame() }
    private func saveIsolatedWindowFrame() {
        guard isolatesWindowPreferences, let window else { return }
        preferenceDefaults.set(window.frameDescriptor, forKey: ReaderDefaults.frameKey)
    }
    private func renderReading() {
        guard let tab = active else { return }
        presentationGeneration += 1
        let anchor = tab.sourceAnchor
        let key = "\(tab.kind.rawValue)|\(fontSize)|\(readingFontName)|\(readingLineSpacing)|\(readingParagraphSpacing)|\(themeID.rawValue)|\(dark)|\(tab.file.url?.path ?? "")"
        if tab.renderKey != key || tab.rendered == nil {
            tab.mediaGeneration += 1; tab.mediaTask?.cancel(); tab.mediaTask = nil; tab.mediaNotices = []
            tab.rendered = ReadingDocument.build(text: tab.file.text, kind: tab.kind, palette: theme.palette, fontSize: tab.kind == .plain ? fontSize : fontSize + 1, readingFontName: readingFontName, lineSpacing: readingLineSpacing, paragraphSpacing: readingParagraphSpacing)
            tab.renderKey = key
            if tab.kind == .markdown, let document = tab.rendered {
                let diagrams = addSequenceDiagrams(document.attributedText, source: tab.file.text)
                tab.rendered = document.replacingPresentation(diagrams)
            }
        }
        guard let document = tab.rendered else { return }
        let presentationChanged = installedPresentation !== document.attributedText
        if presentationChanged {
            let wasChanging = changing; changing = true
            preview.textStorage?.setAttributedString(document.attributedText); installedPresentation = document.attributedText
            updateReadingWidth()
            if reading { scrollToSource(anchor) }
            changing = wasChanging
        } else { updateReadingWidth() }
        if tab.kind == .markdown, tab.mediaTask == nil {
            tab.mediaGeneration += 1; let mediaGeneration = tab.mediaGeneration
            tab.mediaTask = ReadingMediaLoader.load(document: document.attributedText, baseURL: tab.file.url, maxWidth: min(readingWidth, max(100, previewScroll.contentSize.width - 48))) { [weak self, weak tab] text, notices in
                guard let self = self, let tab = tab, tab.renderKey == key, tab.mediaGeneration == mediaGeneration, self.tabs.contains(where: { $0 === tab }) else { return }
                tab.mediaNotices = Array(Set(tab.mediaNotices + notices)).sorted()
                tab.rendered = document.replacingPresentation(text)
                if self.active === tab, tab.renderKey == key {
                    let position = self.currentSourceOffset()
                    let wasChanging = self.changing; self.changing = true
                    self.preview.textStorage?.setAttributedString(text); self.updateReadingWidth()
                    self.installedPresentation = tab.rendered?.attributedText
                    if self.reading { self.scrollToSource(position) }
                    self.changing = wasChanging; self.scheduleSearch()
                    if !tab.mediaNotices.isEmpty { self.updateStatus(tab.mediaNotices.joined(separator: "；")) }
                }
            }
        }
        if outlineMode { refreshRecent() }
        if presentationChanged { scheduleSearch() }
    }
    private func refreshAutomaticKind(_ tab: ReaderTab) {
        tab.updateKindAfterPathChange()
        kindPopup.selectItem(at: tab.automaticKind ? 0 : (TextKind.allCases.firstIndex(of: tab.kind) ?? 0) + 1)
        tab.rendered = nil; tab.renderKey = nil; tab.mediaGeneration += 1; tab.mediaTask?.cancel(); tab.mediaTask = nil
        if reading || active?.splitPreview == true { renderReading() } else { scheduleHighlight() }
    }
    @objc private func kindChanged() {
        guard let tab = active else { return }
        formattingGeneration += 1
        lastFormattingSkips = []
        let index = kindPopup.indexOfSelectedItem
        tab.automaticKind = index == 0
        if index > 0 { tab.kind = TextKind.allCases[index - 1] }
        refreshAutomaticKind(tab); updateModeControls(); updateStatus()
    }
    @objc private func codecChanged() {
        guard let file = active?.file else { return }
        let chosen = TextCodec.allCases[codecPopup.indexOfSelectedItem]
        if chosen == file.codec { return }
        let result = alert("保存编码改为 \(chosen.label)？", "这会在下次保存时转换文件编码。若只是打开后发现乱码，请取消并从“文件”菜单选择按编码重新打开。", buttons: ["转换编码", "取消"])
        if result == .alertFirstButtonReturn { file.codec = chosen; refreshTabs(); scheduleRecovery(); updateStatus("编码已选择，下次保存生效") }
        else { codecPopup.selectItem(at: TextCodec.allCases.firstIndex(of: file.codec) ?? 0) }
    }
    @objc private func endingChanged() {
        guard let file = active?.file else { return }
        let chosen: [LineEnding] = [.lf, .crlf, .cr, .mixed]
        if endingPopup.indexOfSelectedItem == 3 && file.lineEnding != .mixed { endingPopup.selectItem(at: chosen.firstIndex(of: file.lineEnding) ?? 0); return }
        file.lineEnding = chosen[endingPopup.indexOfSelectedItem]; refreshTabs(); scheduleRecovery(); updateStatus("换行符已选择，下次保存生效")
    }
    @objc func reopenEncoding(_ sender: NSMenuItem) {
        guard let tab = active, let url = tab.file.url, TextCodec.allCases.indices.contains(sender.tag) else { return }
        if tab.file.isDirty && alert("按编码重新打开？", "当前未保存的内容将被替换。", buttons: ["取消", "重新打开"]) != .alertSecondButtonReturn { return }
        do { tabs[current] = ReaderTab(try TextFile.open(url, codec: TextCodec.allCases[sender.tag])); selectTab(current, stash: false); writeRecovery() } catch { showError(error) }
    }
    @objc func formatJSON(_ sender: Any?) {
        guard active?.kind == .json else { return }
        formatDocument(sender)
    }

    private var canEditTable: Bool {
        !reading && !restoringWorkspace && !shuttingDown && active?.kind == .markdown
    }
    @objc private func insertBlock(_ sender: NSMenuItem) {
        guard canEditTable, let tab = active, !editor.hasMarkedText() else { return }
        var value: String
        var firstCell = false
        switch sender.tag {
        case 0:
            let panel = TableSizePanel(theme: theme)
            guard runDocumentModal({ panel.run(relativeTo: window) }), tab === active, canEditTable else { return }
            value = panel.template; firstCell = true
        case 1:
            let indent = String(repeating: " ", count: ReaderFormattingSettings.load(from: preferenceDefaults).outlineWidth)
            value = tab.kind == .markdown ? "# 1  标题\n## 1.1  子标题" : "1  标题\n\(indent)1.1  子标题"
        case 2: value = "---"
        default: value = DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short)
        }
        let range = editor.selectedRange(), source = editor.string as NSString
        let prefix = sender.tag != 3 && range.location > 0 && source.character(at: range.location - 1) != 10 ? "\n" : ""
        let replacement = prefix + value + (sender.tag == 3 || value.hasSuffix("\n") ? "" : "\n")
        let cursor = range.location + (firstCell ? prefix.utf16.count + 2 : replacement.utf16.count)
        editor.applyExternalEdit(TextEditResult(range: range, replacement: replacement, selection: NSRange(location: cursor, length: firstCell ? 3 : 0)))
        scheduleHighlight(immediate: true)
        window?.makeFirstResponder(editor)
    }
    @objc private func openGridTableEditor(_ sender: Any?) {
        guard canEditTable, let tab = active else { return }
        let location = editor.selectedRange().location
        let source = editor.string
        let found: (range: NSRange, rows: [[String]], alignments: [NSTextAlignment])? = {
            guard let layout = editor.activeEditorTable(at: location) else { return nil }
            return (layout.range, layout.cellTexts, layout.alignments)
        }()
        guard let target = found else {
            updateStatus("请把光标放在表格内"); return
        }
        let expectedRange = target.range
        let expectedSnapshot = (source as NSString).substring(with: expectedRange)
        let mappedAlignments: [MarkdownTableAlignment] = target.alignments.map { align in
            switch align {
            case .center: return .center
            case .right: return .right
            default: return .left
            }
        }
        let lineEnding = expectedSnapshot.contains("\r\n") ? "\r\n" : "\n"
        let controller = GridTableEditorController(rows: target.rows, theme: theme) { [weak self, weak tab] rows in
            guard let self, let tab, self.active === tab, self.canEditTable else { return }
            let currentText = self.editor.string as NSString
            guard NSMaxRange(expectedRange) <= currentText.length,
                  currentText.substring(with: expectedRange) == expectedSnapshot else {
                self.updateStatus("表格内容已变化，请重新打开网格编辑"); return
            }
            let columnCount = max(1, rows.map(\.count).max() ?? 1)
            let finalAlignments = (0..<columnCount).map { $0 < mappedAlignments.count ? mappedAlignments[$0] : .left }
            let escapedRows = rows.map { row in
                row.map { cell -> String in
                    var out = ""
                    var prevBackslash = false
                    for ch in cell {
                        if ch == "|" && !prevBackslash { out.append("\\|") }
                        else { out.append(ch) }
                        prevBackslash = (ch == "\\") && !prevBackslash
                    }
                    return out
                }
            }
            let replacement = MarkdownTableEditing.alignedTableText(rows: escapedRows, alignments: finalAlignments, trailingNewline: false, lineEnding: lineEnding)
            self.editor.applyExternalEdit(TextEditResult(range: expectedRange, replacement: replacement, selection: NSRange(location: expectedRange.location + 2, length: 0)))
            self.scheduleSplitRender(); self.scheduleHighlight(immediate: true); self.updateStatus("已应用网格表格 · ⌘Z 撤销")
        }
        retainResource(controller)
        controller.showWindow(nil); controller.window?.makeKeyAndOrderFront(nil)
    }
    @objc private func normalizeCurrentTable(_ sender: Any?) {
        guard canEditTable, let edit = MarkdownTableEditing.normalize(text: editor.string, selection: editor.selectedRange()) else {
            updateStatus("请把光标放在表格内"); return
        }
        editor.applyExternalEdit(edit); scheduleSplitRender(); scheduleHighlight(immediate: true); updateStatus("已整理表格源码 · ⌘Z 撤销")
    }
    private func applyMarkdownTableAction(_ action: MarkdownTableAction) {
        guard canEditTable else { return }
        guard let edit = MarkdownTableEditing.edit(text: editor.string, selection: editor.selectedRange(), action: action) else {
            updateStatus("当前光标不在有效表格内"); return
        }
        editor.applyExternalEdit(edit); scheduleSplitRender(); scheduleHighlight(immediate: true); updateStatus("已更新表格 · ⌘Z 撤销")
    }
    @objc func insertMarkdownTableRow(_ sender: Any?) { applyMarkdownTableAction(.insertRow) }
    @objc func deleteMarkdownTableRow(_ sender: Any?) { applyMarkdownTableAction(.deleteRow) }
    @objc func insertMarkdownTableColumn(_ sender: Any?) { applyMarkdownTableAction(.insertColumn) }
    @objc func deleteMarkdownTableColumn(_ sender: Any?) { applyMarkdownTableAction(.deleteColumn) }
    @objc func alignMarkdownTableLeft(_ sender: Any?) { applyMarkdownTableAction(.align(.left)) }
    @objc func alignMarkdownTableCenter(_ sender: Any?) { applyMarkdownTableAction(.align(.center)) }
    @objc func alignMarkdownTableRight(_ sender: Any?) { applyMarkdownTableAction(.align(.right)) }
    @objc func toggleMarkdownTask(_ sender: Any?) {
        guard !reading, active?.kind == .markdown else { updateStatus("请先进入 Markdown 原文编辑"); return }
        guard let edit = MarkdownListEditing.edit(text: editor.string, selection: editor.selectedRange(), action: .toggleTask) else { updateStatus("当前光标不在任务列表内"); return }
        editor.applyExternalEdit(edit); scheduleSplitRender(); scheduleHighlight(); updateStatus("已切换任务状态 · ⌘Z 撤销")
    }
    @objc func pasteMarkdownTable(_ sender: Any?) {
        if !pasteTable(explicit: true) { updateStatus("剪贴板没有可转换的 TSV 表格") }
    }
    private func pasteTable(explicit: Bool) -> Bool {
        guard canEditTable, !editor.hasMarkedText() else { return false }
        let board = NSPasteboard.general
        let tsv = NSPasteboard.PasteboardType("public.utf8-tab-separated-values-text")
        let range = editor.selectedRange(), text = editor.string as NSString
        if !explicit {
            guard range.length == 0, text.lineRange(for: range).length <= 1,
                  board.types?.contains(tsv) == true || board.string(forType: .html)?.localizedCaseInsensitiveContains("<table") == true else { return false }
        }
        guard let value = board.string(forType: tsv) ?? board.string(forType: .string), explicit || value.contains("\t"),
              let rendered = MarkdownTableEditing.markdownTable(fromTSV: value) else { return false }
        let prefix = range.location > 0 && text.character(at: range.location - 1) != 10 ? "\n" : ""
        let replacement = prefix + rendered
        let edit = TextEditResult(range: range, replacement: replacement, selection: NSRange(location: range.location + replacement.utf16.count, length: 0))
        guard editor.applyExternalEdit(edit) else { return false }
        scheduleSplitRender(); scheduleHighlight(immediate: true); updateStatus("已粘贴表格 · ⌘Z 撤销")
        return true
    }
    @objc func insertMarkdownImage(_ sender: Any?) {
        guard !reading, active?.kind == .markdown else { updateStatus("请先进入 Markdown 原文编辑"); return }
        guard active?.file.url != nil else { updateStatus("请先保存 Markdown 文档，再插入图片"); return }
        let panel = NSOpenPanel(); panel.allowedContentTypes = [.png, .jpeg, .tiff, .gif, .bmp, .heic]; panel.allowsMultipleSelection = true; panel.canChooseDirectories = false; panel.prompt = "插入图片"
        guard runDocumentModal({ panel.runModal() }) == .OK else { return }
        _ = insertMarkdownImages(panel.urls)
    }
    private func insertMarkdownImages(_ urls: [URL]) -> Bool {
        guard !reading, active?.kind == .markdown, let documentURL = active?.file.url else { return false }
        guard !urls.isEmpty else { return false }
        var links: [String] = []; var created: [URL] = []
        do {
            for url in urls.prefix(8) {
                let result = try MarkdownAssetWriter.write(sourceURL: url, documentURL: documentURL); links.append(result.markdownLink); created.append(result.fileURL)
            }
        } catch {
            for file in created { try? FileManager.default.removeItem(at: file) }
            updateStatus("图片插入失败 · \(error.localizedDescription)"); return false
        }
        let insertion = links.joined(separator: "\n")
        let range = editor.selectedRange(); let edit = TextEditResult(range: range, replacement: insertion, selection: NSRange(location: range.location + insertion.utf16.count, length: 0))
        guard editor.applyExternalEdit(edit) else { for file in created { try? FileManager.default.removeItem(at: file) }; return true }
        scheduleSplitRender(); scheduleHighlight(); updateStatus("已插入 \(links.count) 张图片 · 图片写入文档旁 .assets")
        return true
    }
    private func pasteMarkdownImage() -> Bool {
        guard !reading, active?.kind == .markdown, let documentURL = active?.file.url else { return false }
        guard NSPasteboard.general.string(forType: .string) == nil,
              NSPasteboard.general.availableType(from: [.png, .tiff]) != nil,
              let image = NSImage(pasteboard: NSPasteboard.general) else { return false }
        do {
            let result = try MarkdownAssetWriter.write(image: image, suggestedName: "pasted-image", documentURL: documentURL)
            let range = editor.selectedRange(); let edit = TextEditResult(range: range, replacement: result.markdownLink, selection: NSRange(location: range.location + result.markdownLink.utf16.count, length: 0))
            guard editor.applyExternalEdit(edit) else { try? FileManager.default.removeItem(at: result.fileURL); return true }
            scheduleSplitRender(); scheduleHighlight(); updateStatus("已粘贴图片 · 图片写入文档旁 .assets"); return true
        } catch {
            updateStatus("图片粘贴失败 · \(error.localizedDescription)"); return true
        }
    }

    @objc func showFind(_ sender: Any?) {
        if !searchVisible { searchReturnOffset = currentSourceOffset() }
        replacementVisible = false; showSearchPanel()
    }
    @objc func showReplace(_ sender: Any?) {
        if !searchVisible { searchReturnOffset = currentSourceOffset() }
        replacementVisible = true; showSearchPanel()
    }
    private func showSearchPanel() {
        searchVisible = true; searchContainer.isHidden = false; searchBar.isHidden = false; searchOptionsRow.isHidden = false
        replaceBar.isHidden = !replacementVisible; searchHeight.constant = replacementVisible ? 110 : 76
        if displayedTextView.selectedRange().length > 0 { searchField.stringValue = (displayedTextView.string as NSString).substring(with: displayedTextView.selectedRange()) }
        scheduleSearch(); window?.makeFirstResponder(searchField)
    }
    private func hideFind() {
        searchVisible = false; replacementVisible = false; searchContainer.isHidden = true; searchBar.isHidden = true; searchOptionsRow.isHidden = true; replaceBar.isHidden = true; searchHeight.constant = 0
        searchVersion += 1; searchTask?.cancel(); searchMatches = []; searchReady = false; pendingFind = nil
        searchCancellation?.cancel(); searchCancellation = nil
        paintSearchMatches(); if let offset = searchReturnOffset { scrollToSource(offset) }; searchReturnOffset = nil
        window?.makeFirstResponder(displayedTextView)
    }
    @objc private func searchOptionsChanged() { scheduleSearch() }
    func controlTextDidChange(_ obj: Notification) { scheduleSearch() }
    private func scheduleSearch() {
        searchTask?.cancel(); searchCancellation?.cancel(); searchCancellation = nil
        searchVersion += 1; searchReady = false; searchMatches = []; searchIndex = -1
        paintSearchMatches()
        guard searchVisible, let tab = active else { return }
        let query = searchField.stringValue
        if query.isEmpty { findCounter.stringValue = "输入查找内容"; return }
        let version = searchVersion, id = tab.file.id, mode = reading, source = displayedTextView.string, replacement = reading ? "" : replaceField.stringValue
        var options = SearchOptions(); options.caseSensitive = caseCheck.state == .on; options.regularExpression = regexCheck.state == .on; options.wholeWord = wordCheck.state == .on
        findCounter.stringValue = "正在查找…"; findCounter.textColor = theme.muted
        let cancellation = TextSearchCancellation()
        searchCancellation = cancellation
        let task = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.searchQueue.async { [weak self] in
                let result = Result {
                    try TextSearch.matches(in: source, query: query, replacement: replacement, options: options,
                                          progress: { [weak self] progress in
                                              guard let self = self else { return }
                                              DispatchQueue.main.async {
                                                  guard self.searchVersion == version, self.active?.file.id == id,
                                                        self.reading == mode, self.searchVisible else { return }
                                                  let percent = Int((progress.fraction * 100).rounded())
                                                  self.findCounter.stringValue = "正在查找… \(percent)%"
                                              }
                                          }, cancellation: cancellation)
                }
                DispatchQueue.main.async {
                    guard let self = self, self.searchVersion == version, self.active?.file.id == id, self.reading == mode, self.searchVisible else { return }
                    switch result {
                    case .success(let matches):
                        self.searchMatches = matches; self.searchReady = true; self.findCounter.stringValue = "共 \(matches.count) 处"
                        self.paintSearchMatches()
                        if self.pendingFind == nil && !matches.isEmpty { self.find(backward: false) }
                        if let backward = self.pendingFind { self.pendingFind = nil; self.find(backward: backward) }
                    case .failure(let error): self.findCounter.stringValue = error.localizedDescription; self.findCounter.textColor = .systemRed; self.pendingFind = nil
                    }
                    if self.searchCancellation === cancellation { self.searchCancellation = nil }
                }
            }
        }
        searchTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: task)
    }
    private func paintSearchMatches() {
        paintAnnotationMatches()
        if let oldView = paintedBackgroundView {
            let length = oldView.string.utf16.count
            for range in paintedBackgroundRanges where range.length > 0 && NSMaxRange(range) <= length {
                oldView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
            }
            // When the find bar is closed there is no other background layer
            // to preserve. Clear the complete old view as a defensive cleanup
            // for overlapping ranges coalesced by NSLayoutManager.
            if !searchVisible {
                oldView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
            }
        }
        paintedBackgroundView = nil; paintedBackgroundRanges = []
        guard let lm = displayedTextView.layoutManager else { return }
        let length = displayedTextView.string.utf16.count
        var ranges: [NSRange] = []
        for match in selectionHighlightMatches.prefix(3000) where match.range.length > 0 && NSMaxRange(match.range) <= length {
            lm.addTemporaryAttribute(.backgroundColor, value: theme.accent.withAlphaComponent(0.22), forCharacterRange: match.range)
            ranges.append(match.range)
        }
        if searchVisible {
            for match in searchMatches.prefix(3000) where match.range.length > 0 && NSMaxRange(match.range) <= length {
                lm.addTemporaryAttribute(.backgroundColor, value: theme.accent.withAlphaComponent(0.18), forCharacterRange: match.range)
                ranges.append(match.range)
            }
        }
        paintedBackgroundView = displayedTextView; paintedBackgroundRanges = ranges
    }

    private func scheduleSelectionHighlight() {
        selectionHighlightTask?.cancel(); selectionHighlightCancellation?.cancel()
        selectionHighlightTask = nil; selectionHighlightCancellation = nil
        selectionHighlightVersion += 1; selectionHighlightMatches = []; paintSearchMatches()
        guard let tab = active else { return }
        let view = displayedTextView
        let selected = view.selectedRange()
        guard selected.length > 0, selected.location >= 0,
              NSMaxRange(selected) <= view.string.utf16.count else { return }
        let version = selectionHighlightVersion, id = tab.file.id, mode = reading
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard self.selectionHighlightVersion == version,
                  self.active?.file.id == id, self.reading == mode,
                  self.displayedTextView.selectedRange() == selected else { return }
            // Copy the source only after the debounce has elapsed. Typing or
            // moving the selection repeatedly therefore never allocates a
            // second copy of a large document for an obsolete request.
            let source = self.displayedTextView.string
            guard NSMaxRange(selected) <= source.utf16.count else { return }
            let query = (source as NSString).substring(with: selected)
            guard !query.isEmpty, query.utf16.count <= 256,
                  !query.contains("\n"), !query.contains("\r"),
                  query.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return }
            var options = SearchOptions(caseSensitive: true)
            options.maximumMatches = 3000
            let cancellation = TextSearchCancellation(); self.selectionHighlightCancellation = cancellation
            self.searchQueue.async {
                let result = Result { try TextSearch.matches(in: source, query: query,
                                                              options: options,
                                                              cancellation: cancellation) }
                DispatchQueue.main.async {
                    guard self.selectionHighlightVersion == version,
                          self.active?.file.id == id, self.reading == mode,
                          self.displayedTextView.string == source,
                          self.displayedTextView.selectedRange() == selected else { return }
                    if case .success(let matches) = result {
                        self.selectionHighlightMatches = matches.filter { $0.range != selected }
                    }
                    self.paintSearchMatches()
                    if self.selectionHighlightCancellation === cancellation { self.selectionHighlightCancellation = nil }
                }
            }
        }
        selectionHighlightTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: task)
    }
    private func paintAnnotationMatches() {
        for view in [editor, preview] {
            let all = NSRange(location: 0, length: view.string.utf16.count)
            view.layoutManager?.removeTemporaryAttribute(.underlineStyle, forCharacterRange: all)
            view.layoutManager?.removeTemporaryAttribute(.underlineColor, forCharacterRange: all)
        }
        guard let tab = active, tab.file.text.utf16.count <= 500_000 else { return }
        for annotation in annotationStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path).prefix(500) {
            let anchor = AnnotationAnchorResolver.repair(annotation, in: tab.file.text)
            guard anchor.anchorState != .missing else { continue }
            let sourceRange = NSRange(location: anchor.sourceStart, length: max(0, anchor.sourceEnd - anchor.sourceStart))
            let color: NSColor
            switch annotation.color { case .amber: color = .systemOrange; case .blue: color = .systemBlue; case .green: color = .systemGreen; case .rose: color = .systemPink; case .violet: color = .systemPurple }
            if NSMaxRange(sourceRange) <= editor.string.utf16.count {
                editor.layoutManager?.addTemporaryAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: color], forCharacterRange: sourceRange)
            }
            if let rendered = tab.rendered {
                let block = rendered.displayRange(forSourceOffset: anchor.sourceStart)
                guard NSMaxRange(block) <= preview.string.utf16.count else { continue }
                let quote = (preview.string as NSString).range(of: annotation.quote, range: block)
                let target = quote.location == NSNotFound ? block : quote
                preview.layoutManager?.addTemporaryAttributes([.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: color], forCharacterRange: target)
            }
        }
    }
    @objc func findNext(_ sender: Any?) { find(backward: false) }
    @objc func findPrevious(_ sender: Any?) { find(backward: true) }
    private func find(backward: Bool) {
        if !searchVisible { showFind(nil) }
        guard !searchField.stringValue.isEmpty else { return }
        guard searchReady else { pendingFind = backward; return }
        guard !searchMatches.isEmpty else { updateStatus("没有找到匹配内容"); return }
        let selected = displayedTextView.selectedRange()
        if searchMatches.indices.contains(searchIndex), searchMatches[searchIndex].range == selected {
            searchIndex = (searchIndex + (backward ? searchMatches.count - 1 : 1)) % searchMatches.count
        } else if backward {
            searchIndex = searchMatches.lastIndex(where: { $0.range.location < selected.location }) ?? searchMatches.count - 1
        } else {
            searchIndex = searchMatches.firstIndex(where: { $0.range.location >= NSMaxRange(selected) }) ?? 0
        }
        let match = searchMatches[searchIndex].range
        displayedTextView.setSelectedRange(match); displayedTextView.scrollRangeToVisible(match)
        findCounter.stringValue = "\(searchIndex + 1) / \(searchMatches.count) 处"
    }
    @objc func replaceOne(_ sender: Any?) {
        if reading { toggleReading(nil); pendingFind = false; return }
        guard searchReady else { return }
        let selected = editor.selectedRange()
        let match = searchMatches.first(where: { $0.range == selected })
        guard let match = match else { find(backward: false); return }
        if match.range.length == 0 && match.replacement.isEmpty { find(backward: false); return }
        editor.breakUndoCoalescing()
        if editor.shouldChangeText(in: match.range, replacementString: match.replacement) {
            editor.replaceCharacters(in: match.range, with: match.replacement); editor.didChangeText()
            editor.setSelectedRange(NSRange(location: match.range.location + match.replacement.utf16.count, length: 0))
            pendingFind = false
        }
    }
    @objc func replaceAll(_ sender: Any?) {
        if reading { toggleReading(nil); pendingFind = false; return }
        guard searchReady, !searchMatches.isEmpty else { return }
        let count = searchMatches.count
        if count > 1000 && alert("替换全部 \(count) 处？", "这会修改当前文件，保存前仍可按 ⌘Z 撤销。", buttons: ["替换", "取消"]) != .alertFirstButtonReturn { return }
        let original = editor.string
        let result = TextSearch.replacingAll(in: original, matches: searchMatches)
        if result.utf8.elementsEqual(original.utf8) { updateStatus("替换前后内容相同"); return }
        let range = NSRange(location: 0, length: (original as NSString).length)
        editor.breakUndoCoalescing()
        if editor.shouldChangeText(in: range, replacementString: result) {
            editor.replaceCharacters(in: range, with: result); editor.didChangeText(); editor.breakUndoCoalescing()
            updateStatus("已替换 \(count) 处 · ⌘Z 撤销")
        }
    }
    @objc func goToLine(_ sender: Any?) {
        if reading { toggleReading(nil) }
        let a = NSAlert(); a.messageText = "跳转到行"; a.addButton(withTitle: "跳转"); a.addButton(withTitle: "取消")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 26)); input.placeholderString = "行号，如 42"; a.accessoryView = input
        guard runDocumentModal({ a.runModal() }) == .alertFirstButtonReturn, let number = Int(input.stringValue), number > 0 else { return }
        let starts = ruler.starts; let index = min(number - 1, starts.count - 1)
        editor.setSelectedRange(NSRange(location: starts[index], length: 0)); editor.scrollRangeToVisible(editor.selectedRange()); window?.makeFirstResponder(editor)
    }
    @objc func showOutline(_ sender: Any?) {
        guard let tab = active else { return }
        if tab.rendered == nil { tab.rendered = ReadingDocument.build(text: tab.file.text, kind: tab.kind, palette: theme.palette, fontSize: tab.kind == .plain ? fontSize : fontSize + 1, readingFontName: readingFontName, lineSpacing: readingLineSpacing, paragraphSpacing: readingParagraphSpacing) }
        let headings = tab.rendered?.headings ?? []
        guard !headings.isEmpty else { updateStatus("当前文档没有可识别的目录标题"); return }
        let menu = NSMenu()
        for heading in headings.prefix(500) {
            let item = NSMenuItem(title: heading.title, action: #selector(jumpHeading(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = heading.sourceRange.location; menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 20, y: 0), in: focused ? header : tools)
    }
    @objc private func jumpHeading(_ item: NSMenuItem) {
        guard let location = item.representedObject as? Int else { return }
        pushNavigation(); scrollToSource(location); window?.makeFirstResponder(displayedTextView); updateStatus()
    }
    @objc func showGuide(_ sender: Any?) {
        if let url = Bundle.main.url(forResource: "使用说明", withExtension: "md"), let text = try? String(contentsOf: url, encoding: .utf8) {
            let alert = NSAlert(); alert.messageText = "轻阅 · 使用说明"; alert.addButton(withTitle: "关闭")
            let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 620, height: 420))
            scroll.hasVerticalScroller = true
            let textView = NSTextView(frame: scroll.bounds); textView.isEditable = false
            textView.isVerticallyResizable = true; textView.autoresizingMask = [.width]
            textView.textContainer?.widthTracksTextView = true; textView.textContainerInset = NSSize(width: 12, height: 12)
            textView.backgroundColor = theme.editor
            textView.textStorage?.setAttributedString(TextFeatures.markdownPreview(text, palette: theme.palette, fontSize: 13))
            scroll.documentView = textView; alert.accessoryView = scroll; runDocumentModal({ alert.runModal() })
        }
    }
    private func scheduleRecovery() {
        guard !restoringWorkspace && !shuttingDown else { return }
        recoveryTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.writeRecovery() }; recoveryTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: task)
    }

    private func startAutomaticSaveTimer() {
        automaticSaveTimer?.invalidate()
        automaticSaveTimer = Timer.scheduledTimer(withTimeInterval: Self.automaticSaveInterval, repeats: true) { [weak self] _ in
            self?.automaticSaveUntitledDocuments()
        }
    }

    private func automaticSaveUntitledDocuments() {
        guard recoveryEnabled, !restoringWorkspace, !shuttingDown else { return }
        stashCurrent()
        let drafts = tabs.filter { tab in
            tab.file.url == nil && tab.recoverDraft && tab.file.isDirty
                && (!tab.file.text.isEmpty || (tab.file.suggestedName != nil && !tab.automaticallyNamed))
        }.map { $0.file.recoverySnapshot() }
        guard !drafts.isEmpty else { return }
        persistenceGeneration += 1
        let generation = persistenceGeneration
        workspace.saveDraftsOnly(drafts) { [weak self] result in
            guard let self, generation == self.persistenceGeneration, !self.shuttingDown else { return }
            if result.errors.isEmpty {
                self.lastDraftSave = result.savedAt
                self.updateStatus("临时草稿已自动保存")
                self.statusLeft.toolTip = "最近自动保存：" + DateFormatter.localizedString(from: result.savedAt, dateStyle: .none, timeStyle: .medium)
            }
            else {
                self.updateStatus("自动保存草稿失败 · 请手动保存")
                self.statusLeft.toolTip = result.errors.joined(separator: "\n")
            }
        }
    }

    /// Exercises the timer path in tests without waiting five minutes.
    func automaticSaveUntitledDocumentsForTests() { automaticSaveUntitledDocuments() }
    private func workspaceSnapshot(discarding ids: Set<UUID> = []) -> (WorkspaceSession, [TextFile.RecoverySnapshot]) {
        let visible = tabs.filter { !ids.contains($0.file.id) || $0.file.url != nil }
        let entries = visible.map { tab in
            WorkspaceEntry(id: tab.file.id, path: tab.file.url?.path, isReading: tab.isReading, sourceAnchor: tab.sourceAnchor,
                           selectionLocation: tab.selection.location, selectionLength: tab.selection.length,
                           automaticKind: tab.automaticKind, kindRaw: tab.kind.rawValue, recoverDraft: tab.recoverDraft)
        }
        let drafts = recoveryEnabled ? visible.filter { !ids.contains($0.file.id) && $0.recoverDraft && $0.file.isDirty && (!$0.file.text.isEmpty || $0.file.url != nil || $0.file.suggestedName != nil && !$0.automaticallyNamed) }.map { $0.file.recoverySnapshot() } : []
        let draftIDs = Set(drafts.map { $0.id })
        let storedEntries = restoreSessionEnabled ? entries : entries.filter { draftIDs.contains($0.id) }
        return (WorkspaceSession(version: 1, entries: storedEntries, activeID: storedEntries.contains(where: { $0.id == active?.file.id }) ? active?.file.id : nil), drafts)
    }
    private func writeRecovery() {
        guard !shuttingDown && !restoringWorkspace else { return }
        stashCurrent()
        let value = workspaceSnapshot()
        persistenceGeneration += 1; let generation = persistenceGeneration
        workspace.save(session: value.0, drafts: value.1) { [weak self] result in
            guard let self = self, generation == self.persistenceGeneration, !self.shuttingDown else { return }
            if result.errors.isEmpty { self.lastDraftSave = result.savedAt }
            else { self.updateStatus("本机会话/草稿部分保存失败 · 请保存原文件"); self.statusLeft.toolTip = result.errors.joined(separator: "\n") }
        }
    }

    /// Explicit saves must finish the session reconciliation before returning:
    /// the user's chosen file is then the only authoritative copy and the old
    /// UUID draft is removed in the same serialized store operation.
    private func writeRecoveryAndWait() {
        guard !shuttingDown && !restoringWorkspace else { return }
        let result = persistRecoveryAndWait()
        if !result.errors.isEmpty {
            updateStatus("原文件已保存，但临时草稿清理失败")
            statusLeft.toolTip = result.errors.joined(separator: "\n")
        }
    }
    private func persistRecoveryAndWait() -> WorkspaceSaveResult {
        recoveryTask?.cancel()
        stashCurrent()
        let value = workspaceSnapshot()
        persistenceGeneration += 1
        let result = workspace.saveAndWait(session: value.0, drafts: value.1)
        if result.errors.isEmpty { lastDraftSave = result.savedAt }
        return result
    }
    private func restoreWorkspace() {
        restoringWorkspace = true; editor.isEditable = false; updateStatus("正在恢复上次会话…")
        workspace.load(invalidatedPaths: readingListStore.invalidatedPaths) { [weak self] result in
            guard let self = self else { return }
            let loaded = result.entries.filter { self.restoreSessionEnabled || $0.file.isDirty }
            if !loaded.isEmpty {
                self.tabs = loaded.map { loaded in
                    let tab = ReaderTab(loaded.file), entry = loaded.entry
                    if let path = tab.file.url?.path { _ = try? self.readingListStore.reconcileIdentity(path: path) }
                    tab.isReading = entry.isReading; tab.sourceAnchor = max(0, min(entry.sourceAnchor, tab.file.text.utf16.count)); tab.hasWorkspacePosition = true
                    tab.selection = NSRange(location: max(0, entry.selectionLocation), length: max(0, entry.selectionLength))
                    // The list is committed before the session at lifecycle
                    // boundaries. In particular, a persisted replacement reset
                    // must survive an interrupted/failed later Session write.
                    if let path = tab.file.url?.path, let item = self.readingListStore.item(for: path) {
                        tab.sourceAnchor = min(max(0, item.sourceAnchor), tab.file.text.utf16.count)
                        if tab.selection.location != tab.sourceAnchor { tab.selection = NSRange(location: tab.sourceAnchor, length: 0) }
                    }
                    if let path = tab.file.url?.path, self.readingListStore.invalidatedPaths.contains(path) {
                        tab.sourceAnchor = 0; tab.selection = NSRange(location: 0, length: 0)
                    }
                    tab.automaticKind = entry.automaticKind
                    if !entry.automaticKind { tab.kind = TextKind(rawValue: entry.kindRaw) ?? tab.kind }
                    tab.recoverDraft = entry.recoverDraft && !(tab.file.url.map { self.excludedDraftPaths.contains($0.path) } ?? false)
                    return tab
                }
                if let index = loaded.firstIndex(where: { $0.entry.id == result.activeID }) { self.current = index }
                else {
                    let recent = self.readingListStore.items.sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
                    self.current = recent.compactMap { item in self.tabs.firstIndex { $0.file.url?.path == item.path } }.first ?? 0
                }
            }
            self.restoringWorkspace = false; self.editor.isEditable = true
            if self.tabs.isEmpty {
                if self.createsInitialDocument { self.newDocument(nil) }
            } else { self.selectTab(min(self.current, self.tabs.count - 1), stash: false) }
            self.restoreNotices.append(contentsOf: result.warnings)
            if self.restoreSessionEnabled, result.activeWasInvalidated, self.deferredOpenURLs.isEmpty {
                for item in self.readingListStore.items.sorted(by: { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }) {
                    guard FileManager.default.isReadableFile(atPath: item.path) else { continue }
                    if let index = self.tabs.firstIndex(where: { $0.file.url?.path == item.path }) {
                        self.selectTab(index, stash: false); break
                    }
                    do {
                        let file = try TextFile.open(URL(fileURLWithPath: item.path))
                        let tab = ReaderTab(file); self.restorePosition(tab); self.tabs.append(tab)
                        self.selectTab(self.tabs.count - 1, stash: false); break
                    } catch {
                        self.unavailableReadingPaths.insert(item.path)
                        self.restoreNotices.append("未能重新打开 \(URL(fileURLWithPath: item.path).lastPathComponent)：\(error.localizedDescription)")
                    }
                }
            }
            do { try self.homeRecordCurrentReading() }
            catch { self.restoreNotices.append("阅读清单保存失败：\(error.localizedDescription)") }
            // Every restored tab now owns a reset or validated source position.
            // Reject queued legacy jumps before releasing its invalidation token.
            var positions = self.preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
            for tab in self.tabs {
                guard let path = tab.file.url?.path, self.readingListStore.invalidatedPaths.contains(path) else { continue }
                positions.removeValue(forKey: path)
                if self.pendingFileOffsets[path] != nil { self.pendingFileOffsets[path] = 0 }
                self.readingListStore.acknowledgeInvalidation(path: path)
            }
            self.preferenceDefaults.set(positions, forKey: "positions")
            if !result.warnings.isEmpty { self.updateStatus("部分会话未能恢复 · 文件菜单可查看详情") }
            else if !loaded.isEmpty { self.updateStatus("已恢复 \(loaded.count) 个标签") }
            let urls = self.deferredOpenURLs; self.deferredOpenURLs = []
            if !urls.isEmpty { self.openURLs(urls, fromHome: false) }
            if self.pendingNewDocument { self.pendingNewDocument = false; self.newDocument(nil) }
            self.onHomeStateChange?()
        }
    }
    private func showPersistenceErrors(_ messages: [String]) {
        _ = alert("本机状态未完整保存", messages.joined(separator: "\n"), buttons: ["知道了"])
    }
    private func layoutDocumentPanes() {
        guard !layingOutPanes else { return }
        layingOutPanes = true
        defer { layingOutPanes = false }
        let size = documentSplit.bounds.size
        guard size.width > 0 else { return }
        let both = !reading && active?.splitPreview == true
        if both {
            let width = max(100, (size.width - documentSplit.dividerThickness) * splitFraction)
            editorScroll.frame = NSRect(x: 0, y: 0, width: width, height: size.height)
            previewScroll.frame = NSRect(x: width + documentSplit.dividerThickness, y: 0, width: max(100, size.width - width - documentSplit.dividerThickness), height: size.height)
        } else {
            editorScroll.frame = NSRect(origin: .zero, size: size)
            previewScroll.frame = NSRect(origin: .zero, size: size)
        }
        if both { documentSplit.setPosition(max(100, size.width * splitFraction), ofDividerAt: 0) }
        updateWrap(); updateReadingWidth()
    }
    func splitViewDidResizeSubviews(_ notification: Notification) {
        if !layingOutPanes && !reading && active?.splitPreview == true && documentSplit.bounds.width > 0 {
            splitFraction = min(0.8, max(0.2, editorScroll.frame.width / documentSplit.bounds.width))
        }
        updateWrap(); updateReadingWidth()
    }
    @objc func toggleSplitPreview(_ sender: Any?) {
        guard let tab = active, tab.kind == .markdown else { return }
        if reading { toggleReading(nil) }
        tab.splitPreview.toggle(); updateModeControls()
        if tab.splitPreview { renderReading() }
        splitButton.title = tab.splitPreview ? "关闭分屏" : "分屏编辑"
    }
    private func scheduleSplitRender() {
        splitTask?.cancel(); active?.mediaGeneration += 1; active?.mediaTask?.cancel(); active?.mediaTask = nil
        guard active?.splitPreview == true else { return }
        let task = DispatchWorkItem { [weak self] in guard let self = self, !self.editor.hasMarkedText() else { return }; self.renderReading() }
        splitTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
    }
    private func pushNavigation() {
        guard let tab = active else { return }
        tab.navigation.append(currentSourceOffset()); if tab.navigation.count > 64 { tab.navigation.removeFirst() }; returnPositionButton.isEnabled = true
    }
    @objc func returnReadingPosition(_ sender: Any?) {
        guard let offset = active?.navigation.popLast() else { return }
        scrollToSource(offset); returnPositionButton.isEnabled = active?.navigation.isEmpty == false; updateStatus("已返回跳转前位置")
    }
    @objc private func sidebarModeChanged() { setSidebarOutline(sidebarMode.selectedSegment == 0) }
    private func refreshOutlineSidebar() {
        updateSidebarTabs()
        let headings = active?.rendered?.headings ?? []
        if headings.isEmpty { recentStack.addArrangedSubview(label("暂无可识别的章节")); return }
        for heading in headings.prefix(500) {
            let button = ActionButton(heading.title) { [weak self] in
                self?.pushNavigation(); self?.scrollToSource(heading.sourceRange.location); self?.highlightOutline()
            }
            button.toolTip = heading.title; button.font = .systemFont(ofSize: 11)
            button.fill = theme.panel; button.ink = theme.text
            recentStack.addArrangedSubview(button); button.widthAnchor.constraint(equalTo: recentStack.widthAnchor).isActive = true
            outlineButtons.append((heading.sourceRange.location, button))
        }
        highlightOutline()
    }
    private func highlightOutline() {
        guard outlineMode else { return }
        let offset = currentSourceOffset()
        let index = outlineButtons.lastIndex(where: { $0.0 <= offset }) ?? 0
        for (i, item) in outlineButtons.enumerated() { let color = i == index ? theme.selection : theme.panel; if item.1.fill != color { item.1.fill = color } }
    }
    @objc private func tabBlankDoubleClick(_ gesture: NSClickGestureRecognizer) {
        let point = gesture.location(in: tabsStack)
        if !tabsStack.arrangedSubviews.contains(where: { $0.frame.contains(point) }) { newDocument(nil) }
    }
    private func updateChangeMarks() {
        guard let tab = active else { return }
        let id = tab.file.id, text = tab.file.text, saved = tab.savedText, original = tab.openedText
        fileOpenQueue.async { [weak self] in
            let marks = LineChanges.marks(original: original, saved: saved, current: text)
            DispatchQueue.main.async {
                guard let self = self, self.active?.file.id == id, self.active?.file.text == text else { return }
                self.ruler.lineMarks = Dictionary(marks.map { ($0.line, $0.saved) }, uniquingKeysWith: { _, last in last }); self.ruler.needsDisplay = true
            }
        }
    }
    @objc func showJSONStructure(_ sender: Any?) {
        guard let tab = active, tab.kind == .json || tab.kind == .jsonc else { return }
        do { let controller = try JSONStructureController(text: tab.file.text, allowComments: tab.kind == .jsonc); retainResource(controller); controller.present(relativeTo: window) }
        catch { showError(error) }
    }
    private func updateFormattingControl() {
        guard formatToolbarGroup != nil else { return }
        let kind = active?.kind.rawValue ?? "plain"
        let supported = ["markdown", "json", "jsonc", "xml"].contains(kind)
        formatToolbarGroup.compact = canvas.bounds.width < 700
        formatButton.title = kind == "plain" ? "整理 TXT" : supported ? (formatToolbarGroup.compact ? "格式化" : "格式化文档") : "整理空白"
        formatButton.toolTip = (supported ? "整理当前文档；可一次撤销" : kind == "plain" ? "按所选规则整理 TXT；文章重排先预览" : "当前类型仅清理行尾空格与 Tab") + " · ⌘⌥F"
        formatButton.setAccessibilityLabel(formatButton.title)
        formatToolbarGroup.apply(theme: theme)
    }
    @objc func showFormattingOptions(_ sender: Any?) {
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        let controller = FormattingOptionsController(kind: tab.kind.rawValue, options: ReaderFormattingSettings.load(from: preferenceDefaults), theme: theme)
        if runDocumentModal({ controller.run(relativeTo: window) }) {
            ReaderFormattingSettings.save(controller.options, to: preferenceDefaults)
            updateStatus("格式化选项已保存；下次整理时使用")
        }
    }
    @objc func showFormattingSkips(_ sender: Any?) {
        guard !lastFormattingSkips.isEmpty else { return }
        let alert = NSAlert(); alert.messageText = "保留的区块"; alert.informativeText = lastFormattingSkips.joined(separator: "\n")
        alert.addButton(withTitle: "知道了"); runDocumentModal { alert.runModal() }
    }
    @objc func previewFormatting(_ sender: Any?) { beginFormatting(previewChanges: true) }
    @objc func formatDocument(_ sender: Any?) { beginFormatting(previewChanges: false) }
    private func beginFormatting(previewChanges: Bool) {
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再整理文本"); return }
        stashCurrent()
        formattingGeneration += 1
        let token = formattingGeneration
        let source = tab.file.text, kind = tab.kind.rawValue, id = tab.file.id
        guard source.utf16.count <= TextFormatting.maximumLength else { updateStatus("超过当前全文处理上限（50万文本单元）"); return }
        let options = ReaderFormattingSettings.load(from: preferenceDefaults)
        let needsPreview = previewChanges || !["plain", "markdown", "json", "jsonc", "xml"].contains(kind) || (kind == "plain" && (options.indentParagraphs || options.joinWrappedLines || options.renumber))
        operation?.cancelOperation()
        let cancellation = FormattingCancellation()
        let progress = ReaderOperation(title: "格式化 / 整理文本", parent: window); operation = progress
        progress.onCancel = { [weak self] in
            cancellation.cancel()
            if self?.formattingGeneration == token { self?.updateStatus("已取消格式化") }
        }
        progress.stage("正在分析排版…")
        fileOpenQueue.async { [weak self] in
            let result = Result { try TextFormatting.analyze(source, kind: kind, options: options, cancelled: { cancellation.cancelled }) }
            DispatchQueue.main.async {
                guard let self else { progress.finish(); return }
                progress.finish()
                guard !cancellation.cancelled else { return }
                guard self.canApplyFormatting(id: id, source: source, kind: kind, token: token) else {
                    if self.formattingGeneration == token && self.active?.file.id == id { self.updateStatus("内容已变化，本次结果未应用") }
                    return
                }
                switch result {
                case .failure(let error):
                    if error is CancellationError { self.updateStatus("已取消格式化") } else { self.showError(error) }
                case .success(let analysis):
                    self.lastFormattingSkips = analysis.skipped.map { $0.reason }
                    guard !analysis.text.utf8.elementsEqual(source.utf8) else {
                        self.updateStatus(!analysis.skipped.isEmpty ? "可识别内容已符合规则，保留 \(analysis.skipped.count) 处复杂区块 · 格式化菜单可查看原因" : ["plain", "markdown", "json", "jsonc", "xml"].contains(kind) ? "当前内容已符合所选排版规则" : "当前仅支持清理行尾空白，未发现需清理的内容")
                        return
                    }
                    if needsPreview {
                        let preview = FormattingPreviewController(source: source, result: analysis, theme: self.theme)
                        guard self.runDocumentModal({ preview.run(relativeTo: self.window) }) else { self.updateStatus("已取消格式化"); return }
                    }
                    guard self.canApplyFormatting(id: id, source: source, kind: kind, token: token) else { self.updateStatus("内容已变化，本次结果未应用"); return }
                    self.applyFormatting(analysis, source: source)
                }
            }
        }
    }
    private func applyFormatting(_ result: TextFormatting.Analysis, source: String) {
        guard let first = result.edits.first, let last = result.edits.last else { return }
        let selection = editor.selectedRange(), anchor = currentSourceOffset()
        let oldLength = source.utf16.count, newLength = result.text.utf16.count
        let range = NSRange(location: first.range.location, length: NSMaxRange(last.range) - first.range.location)
        let replacement = (result.text as NSString).substring(with: NSRange(location: range.location, length: range.length + newLength - oldLength))
        editor.breakUndoCoalescing()
        if editor.shouldChangeText(in: range, replacementString: replacement) {
            editor.replaceCharacters(in: range, with: replacement); editor.didChangeText(); editor.breakUndoCoalescing()
            let start = FormattingPositionMapper.map(selection.location, source: source, result: result)
            let end = FormattingPositionMapper.map(NSMaxRange(selection), source: source, result: result, upstream: selection.length > 0)
            editor.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
            scrollToSource(FormattingPositionMapper.map(anchor, source: source, result: result))
            editor.setSelectedRange(NSRange(location: start, length: max(0, end - start)))
            active?.undo.setActionName("格式化")
            lastFormattingSkips = result.skipped.map { $0.reason }
            updateStatus("已整理 \(result.changedCount) 处 · 可撤销" + (result.skipped.isEmpty ? "" : " · 保留 \(result.skipped.count) 处复杂区块（格式化菜单可查看原因）"))
        }
    }
    private func canApplyFormatting(id: UUID, source: String, kind: String, token: Int) -> Bool {
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0,
              formattingGeneration == token, let tab = active, tab.file.id == id, tab.kind.rawValue == kind,
              !editor.hasMarkedText(), tab.file.text.utf8.elementsEqual(source.utf8),
              editor.string.utf8.elementsEqual(source.utf8) else { return false }
        return true
    }
    private func checkExternalFile(_ tab: ReaderTab) {
        guard !externalCheckRunning, !restoringWorkspace, modalDepth == 0, let url = tab.file.url else { return }
        externalCheckRunning = true
        let id = tab.file.id, snapshot = tab.file.recoverySnapshot(), wasDirty = tab.file.isDirty, oldText = tab.file.text
        fileOpenQueue.async { [weak self] in
            let result = Result { () -> TextFile? in
                let captured = try TextFile.restore(snapshot: snapshot)
                guard try captured.diskChanged() else { return nil }
                if wasDirty { return captured }
                return try TextFile.open(url)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }; self.externalCheckRunning = false
                self.performDocumentMutation {
                    guard self.active?.file.id == id, tab.file.text == oldText,
                          tab.file.url?.standardizedFileURL == url.standardizedFileURL else { return }
                    switch result {
                    case .success(nil): break
                    case .success(let updated?):
                        if wasDirty || tab.file.isDirty {
                            self.externalConflictID = tab.file.id
                            for control in [self.keepExternalButton!, self.acceptExternalButton!, self.recheckExternalButton!] { control.isHidden = false }
                            self.updateContextToolbar(); self.updateStatus("磁盘文件已变化 · 当前修改已保留，保存时需处理冲突"); return
                        }
                        self.stashCurrent()
                        let replacement = ReaderTab(updated); replacement.isReading = tab.isReading; replacement.splitPreview = tab.splitPreview
                        let identityChanged = (try? self.readingListStore.reconcileIdentity(path: url.path)) ?? false
                        replacement.sourceAnchor = identityChanged ? 0 : TextAnchorMapper.map(oldText: oldText, newText: updated.text, oldAnchor: tab.sourceAnchor)
                        let selectionStart = TextAnchorMapper.map(oldText: oldText, newText: updated.text, oldAnchor: tab.selection.location)
                        let selectionEnd = TextAnchorMapper.map(oldText: oldText, newText: updated.text,
                                                                 oldAnchor: tab.selection.location + tab.selection.length)
                        replacement.selection = identityChanged ? NSRange(location: 0, length: 0) : NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart))
                        replacement.hasWorkspacePosition = true; replacement.recoverDraft = tab.recoverDraft
                        replacement.automaticKind = tab.automaticKind; if !tab.automaticKind { replacement.kind = tab.kind }
                        self.tabs[self.current] = replacement; self.selectTab(self.current, stash: false)
                        self.readingListStore.acknowledgeInvalidation(path: url.path)
                        self.updateReadingListProgress(); self.updateStatus("已读取磁盘最新内容")
                    case .failure: self.updateStatus("磁盘文件暂不可读 · 窗口正文已保留，可重试")
                    }
                }
            }
        }
    }
    private func addSequenceDiagrams(_ text: NSAttributedString, source: String) -> NSAttributedString {
        guard source.utf16.count <= 500_000 else { return text }
        let output = NSMutableAttributedString(attributedString: text)
        guard let regex = try? NSRegularExpression(pattern: #"(?m)^ {0,3}(`{3,}|~{3,})mermaid[^\r\n]*\r?\n([\s\S]*?)^ {0,3}\1[ \t]*(?:\r?\n|$)"#) else { return text }
        let ns = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: ns.length))
        var additions: [(Int, NSAttributedString)] = [], total = 0, events = 0
        for match in matches.prefix(12) {
            let body = ns.substring(with: match.range(at: 2)); total += body.utf16.count
            if total > 64_000 { break }
            do {
                let image: NSImage
                if body.trimmingCharacters(in: .whitespacesAndNewlines).range(of: #"^(flowchart|graph)\b"#, options: .regularExpression) != nil {
                    let diagram = try MermaidFlowchart.parse(body); events += diagram.edges.count
                    if events > 400 { break }
                    image = try MermaidFlowchart.render(body, fontSize: fontSize + 1, dark: dark)
                } else {
                    let diagram = try MermaidSequence.parse(body); events += diagram.events.count
                    if events > 400 { break }
                    image = try MermaidSequence.render(body, fontSize: fontSize + 1, dark: dark)
                }
                let attachment = NSTextAttachment(); attachment.image = image
                let width = min(680, image.size.width); attachment.bounds = NSRect(x: 0, y: 0, width: width, height: image.size.height * width / max(1, image.size.width))
                let label = NSMutableAttributedString(attachment: attachment)
                label.addAttributes([NSAttributedString.Key("qingyue.sourceRange"): NSValue(range: NSRange(location: match.range.location, length: 0)), NSAttributedString.Key("qingyue.blockKind"): "diagram", NSAttributedString.Key("qingyue.mermaidSource"): body], range: NSRange(location: 0, length: label.length))
                label.append(NSAttributedString(string: "\n"))
                var position: Int?
                text.enumerateAttribute(ReadingDocument.sourceRangeAttribute, in: NSRange(location: 0, length: text.length)) { value, range, stop in
                    if let sourceRange = (value as? NSValue)?.rangeValue, NSIntersectionRange(sourceRange, match.range(at: 2)).length > 0 { position = range.location; stop.pointee = true }
                }
                if let position = position { additions.append((position, label)) }
            } catch {
                let reason = "时序图保留源码：" + error.localizedDescription
                active?.mediaNotices.append(reason)
                var position: Int?
                text.enumerateAttribute(ReadingDocument.sourceRangeAttribute, in: NSRange(location: 0, length: text.length)) { value, range, stop in
                    if let sr = (value as? NSValue)?.rangeValue, NSIntersectionRange(sr, match.range(at: 2)).length > 0 { position = range.location; stop.pointee = true }
                }
                if let position = position { additions.append((position, NSAttributedString(string: reason + "\n", attributes: [.foregroundColor: theme.muted, .font: NSFont.systemFont(ofSize: fontSize), ReadingDocument.sourceRangeAttribute: NSValue(range: NSRange(location: match.range.location, length: 0))]))) }
            }
        }
        for addition in additions.reversed() { output.insert(addition.1, at: addition.0) }
        return output
    }
    private func retainResource(_ controller: NSWindowController) {
        resourceWindows.removeAll { $0.window?.isVisible == false }
        resourceWindows.append(controller); if resourceWindows.count > 8 { resourceWindows.removeFirst().close() }
    }
    private func showAttachment(_ attachment: NSTextAttachment) {
        guard let image = attachment.image else { return }
        let controller = ReaderResourceWindow(image: image, title: "图片 / 图表 · Ctrl+滚轮缩放")
        retainResource(controller); controller.showWindow(nil)
    }
    private func readingContextMenu(offset: Int) -> NSMenu {
        contextualOffset = offset
        let menu = NSMenu()
        for (title, action) in [("复制选中图文", #selector(copyReadingSelection(_:))), ("复制全文（含图片）", #selector(copyReadingFull(_:))), ("复制全文纯文本", #selector(copyReadingPlain(_:))), ("复制 Markdown 源文", #selector(copyMarkdownSource(_:))), ("复制当前代码块", #selector(copyCodeBlock(_:))), ("复制当前表格", #selector(copyTableBlock(_:))), ("展开表格（横向滚动）", #selector(expandTable(_:))), ("查看图片 / 图表", #selector(openContextAttachment(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item)
        }
        return menu
    }
    @objc private func openContextAttachment(_ sender: Any?) {
        guard let text = preview.textStorage, text.length > 0 else { return }
        let index = min(contextualOffset, text.length - 1)
        if let attachment = text.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment { showAttachment(attachment) }
    }
    private func readingBlock(_ kind: String) -> NSRange? {
        guard let text = preview.textStorage, text.length > 0 else { return nil }
        let index = min(max(0, contextualOffset), text.length - 1)
        var range = NSRange()
        guard text.attribute(NSAttributedString.Key("qingyue.blockKind"), at: index, longestEffectiveRange: &range, in: NSRange(location: 0, length: text.length)) as? String == kind else { return nil }
        return range
    }
    @objc func copyCodeBlock(_ sender: Any?) { if let range = readingBlock("code") { copyReadingRange(range) } else { updateStatus("请先在代码块内右键操作") } }
    @objc func copyTableBlock(_ sender: Any?) { if let range = readingBlock("table") { copyReadingRange(range) } else { updateStatus("请先在表格内右键操作") } }
    @objc func expandTable(_ sender: Any?) {
        guard let range = readingBlock("table"), let text = preview.textStorage else { updateStatus("请先在表格内右键操作"); return }
        let controller = ReaderResourceWindow(text: text.attributedSubstring(from: range), title: "展开表格 · 横向滚动")
        retainResource(controller); controller.showWindow(nil)
    }
    @objc func copyReadingSelection(_ sender: Any?) { copyReadingRange(preview.selectedRange()) }
    private func copyReadingRange(_ range: NSRange) {
        guard let text = preview.textStorage, range.length > 0, range.location <= text.length, range.length <= text.length - range.location else { updateStatus("请先选择阅读内容"); return }
        do {
            let data = try ReadingShare.clipboard(text.attributedSubstring(from: range))
            NSPasteboard.general.declareTypes(Array(data.keys), owner: nil)
            for (kind, value) in data { NSPasteboard.general.setData(value, forType: kind) }
            updateStatus("已复制选中图文，接收应用支持程度可能不同")
        } catch { showError(error) }
    }
    private func preparedReading(_ action: @escaping (NSAttributedString) -> Void) {
        guard let tab = active else { return }
        let oldSelection = preview.selectedRange(), oldOrigin = previewScroll.contentView.bounds.origin
        let oldPresentation = tab.rendered?.attributedText
        stashCurrent(); renderReading()
        if oldPresentation === tab.rendered?.attributedText {
            preview.setSelectedRange(oldSelection); scrollDocument(previewScroll, to: oldOrigin)
        }
        let id = tab.file.id, text = tab.file.text
        let wait = ReaderOperation(title: "准备图片与图文", parent: window); wait.stage("正在等待图片，最多5秒…")
        let deadline = Date(timeIntervalSinceNow: 5)
        func poll() {
            guard !wait.cancelled, self.active?.file.id == id, self.active?.file.text == text else { wait.finish(); return }
            if tab.mediaTask?.isFinished == true || tab.kind != .markdown || Date() >= deadline {
                wait.finish()
                if Date() >= deadline || !tab.mediaNotices.isEmpty {
                    guard self.alert("部分图片未准备完成", "可继续复制当前内容，或取消后重试。\n" + tab.mediaNotices.joined(separator: "\n"), buttons: ["继续", "取消"]) == .alertFirstButtonReturn else { return }
                }
                if let attributed = tab.rendered?.attributedText { action(attributed) }
            } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() } }
        }
        poll()
    }
    @objc func copyReadingFull(_ sender: Any?) {
        preparedReading { text in
            do { let values = try ReadingShare.clipboard(text); NSPasteboard.general.declareTypes(Array(values.keys), owner: nil); for (type, data) in values { NSPasteboard.general.setData(data, forType: type) }; self.updateStatus("已复制全文图文") }
            catch { self.showError(error) }
        }
    }
    @objc func copyReadingPlain(_ sender: Any?) { preparedReading { text in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ReadingShare.plainText(text), forType: .string); self.updateStatus("已复制全文纯文本") } }
    @objc func copyMarkdownSource(_ sender: Any?) { if let source = active?.file.text { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(source, forType: .string); updateStatus("已复制源文") } }
    @objc func exportReadingHTML(_ sender: Any?) {
        preparedReading { text in
            let identity = self.active?.file.id
            let source = self.active?.file.text
            let title = self.active?.file.title ?? "轻阅文档"
            let panel = NSSavePanel(); panel.nameFieldStringValue = (self.active?.file.title ?? "文档") + ".html"
            guard self.runDocumentModal({ panel.runModal() }) == .OK, let url = panel.url else { return }
            guard self.active?.file.id == identity, self.active?.file.text == source else { self.updateStatus("文档已变化，请重新导出"); return }
            guard !self.tabs.contains(where: { $0.file.url?.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL }) else { self.updateStatus("导出不能覆盖正在打开的源文件，请使用新的.html文件名"); return }
            do { try ReadingShare.exportHTML(text, title: title).write(to: url, options: .atomic); self.updateStatus("已导出自包含HTML") } catch { self.showError(error) }
        }
    }
    private func performDocumentMutation(_ action: @escaping () -> Void) {
        if modalDepth > 0 { deferredDocumentMutations.append(action) } else { action() }
    }
    @discardableResult private func runDocumentModal<T>(_ action: () -> T) -> T {
        modalDepth += 1
        defer {
            modalDepth -= 1
            if modalDepth == 0 {
                DispatchQueue.main.async { [weak self] in
                    guard let self = self, self.modalDepth == 0, !self.shuttingDown else { return }
                    let actions = self.deferredDocumentMutations; self.deferredDocumentMutations = []
                    for action in actions { self.performDocumentMutation(action) }
                }
            }
        }
        return action()
    }
    private func alert(_ title: String, _ detail: String, buttons: [String]) -> NSApplication.ModalResponse {
        let a = NSAlert(); a.messageText = title; a.informativeText = detail; a.alertStyle = .warning
        buttons.forEach { a.addButton(withTitle: $0) }; return runDocumentModal({ a.runModal() })
    }
    private func showError(_ error: Error) {
        let a = NSAlert(); a.messageText = "未能完成操作"; a.informativeText = error.localizedDescription; a.alertStyle = .warning; a.addButton(withTitle: "知道了"); runDocumentModal({ a.runModal() })
        updateStatus("操作未完成，编辑内容已保留")
    }
}

// Home uses the reader's existing stores and settings. Auxiliary panels can be
// presented relative to Home without showing or creating a document window.
extension ReaderWindow {
    var homeCurrentTitle: String? { active?.file.title }
    func homeSetWorkspaceRoot(_ root: URL) {
        let canonical = root.standardizedFileURL
        workspaceRoot = canonical
        preferenceDefaults.set(canonical.path, forKey: "workspaceRoot")
    }
    func homeSetPinned(_ item: ReadingListItem, pinned: Bool) throws {
        try readingListStore.upsert(path: item.path, pinned: pinned)
        try readingListStore.save(); onHomeStateChange?()
    }
    var homeTheme: ReaderTheme { theme }
    var homeReadings: [ReadingListItem] { readingListStore.items }
    var homeUnavailablePaths: Set<String> { unavailableReadingPaths }
    var homeHasPendingMetadata: Bool { readingListStore.hasUnsavedChanges || annotationStore.hasUnsavedChanges || relocationNeedsSave }
    var homeAnnotations: [DocumentAnnotation] { annotationStore.items }
    var homeOpenDocumentText: [String: String] {
        Dictionary(tabs.compactMap { tab in tab.file.url.map { ($0.standardizedFileURL.path, tab.file.text) } },
                   uniquingKeysWith: { first, _ in first })
    }
    var homeWarnings: [String] {
        Array(Set(restoreNotices + [readingListStore.lastWarning, annotationStore.lastWarning].compactMap { $0 })).sorted()
    }
    var homeQuickItems: [QuickOpenItem] {
        tabs.map { QuickOpenItem(id: "tab:" + $0.file.id.uuidString, title: $0.file.title, subtitle: $0.file.url?.path ?? "未保存文档", isOpen: true) }
            + recent.map { QuickOpenItem(id: "path:" + $0, title: URL(fileURLWithPath: $0).lastPathComponent, subtitle: $0, isOpen: false) }
    }
    func homeOpenLocation(path: String, sourceAnchor: Int) {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        pendingFileOffsets[url.path] = max(0, sourceAnchor)
        pendingHomePaths.insert(url.path)
        openURLs([url])
    }
    func homeActivateQuickItem(_ id: String) {
        if id.hasPrefix("tab:"), let index = tabs.firstIndex(where: { $0.file.id.uuidString == String(id.dropFirst(4)) }) {
            if isHomePresented?() == true, tabs[index].file.url != nil {
                stashCurrent(); prepareHomeOpening(tabs[index])
                selectTab(index, stash: false, userInitiated: true)
            } else { selectTab(index, userInitiated: true) }
            onDocumentActivated?()
        } else if id.hasPrefix("path:") { openURLs([URL(fileURLWithPath: String(id.dropFirst(5)))]) }
    }
    private func prepareHomeOpening(_ tab: ReaderTab) {
        if let path = tab.file.url?.standardizedFileURL.path, pendingFileOffsets[path] == nil {
            pendingFileOffsets[path] = tab.sourceAnchor
        }
        tab.isReading = tab.opensForReadingFromHome
    }
    func homeRecordCurrentReading() throws {
        guard !restoringWorkspace else { return }
        stashCurrent()
        try recordReadingPosition()
        readingListSaveTask?.cancel()
        try readingListStore.save()
    }
    func homeRemoveReading(_ item: ReadingListItem) throws {
        suppressedReadingPaths.insert(item.path)
        _ = readingListStore.remove(path: item.path)
        try readingListStore.save()
    }
    func homeRelocateReading(_ item: ReadingListItem, to url: URL) throws {
        let old = URL(fileURLWithPath: item.path).standardizedFileURL.path
        let new = url.standardizedFileURL.path
        guard old != new else { return }
        func invalid(_ message: String) -> NSError {
            NSError(domain: "Qingyue.Home", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { throw invalid("请等待当前操作完成后重新定位。") }
        guard url.isFileURL, new.hasPrefix("/"), !new.contains("\0"), new.utf8.count <= 4096,
              readingListStore.item(for: old)?.id == item.id else { throw invalid("这条阅读记录已变化或目标路径无效，请刷新后重试。") }
        let oldResolved = TextFile.locationIdentity(URL(fileURLWithPath: old))
        let destination = TextFile.locationIdentity(url)
        guard !FileManager.default.fileExists(atPath: old) || oldResolved == destination else {
            throw invalid("原位置仍有文件，或链接目标已改变。请先检查原位置，避免迁移其他文件的阅读记录。")
        }
        let sourceTabs = tabs.filter { tab in
            guard let location = tab.file.url else { return false }
            return location.standardizedFileURL.path == old || TextFile.locationIdentity(location) == oldResolved
                || tab.file.loadedFileURLForIdentity == oldResolved
        }
        guard sourceTabs.count <= 1 else { throw invalid("原位置存在多份缓冲区，请先分别保存后重试。") }
        guard !readingListStore.items.contains(where: {
            $0.id != item.id && TextFile.locationIdentity(URL(fileURLWithPath: $0.path)) == oldResolved
        }) else { throw invalid("原文件存在多条别名阅读记录，请先保留一条记录再重新定位；正文和批注仍保留。") }
        guard !tabs.contains(where: { tab in
            !sourceTabs.contains(where: { $0 === tab }) && (tab.file.url.map(TextFile.locationIdentity) == destination
                || tab.file.loadedFileURLForIdentity == destination)
        }), !readingListStore.items.contains(where: {
            $0.id != item.id && TextFile.locationIdentity(URL(fileURLWithPath: $0.path)) == destination
        }) else { throw invalid("目标文件已有标签或阅读记录，请先处理该文档，避免覆盖其他编辑内容或阅读进度。") }
        guard !openingPaths.contains(where: {
            let identity = TextFile.locationIdentity(URL(fileURLWithPath: $0))
            return identity == oldResolved || identity == destination
        }) else { throw invalid("文件正在打开，请完成后再重新定位。") }
        try sourceTabs.first?.file.validateRelocation(to: url)
        if sourceTabs.isEmpty { _ = try TextFile.open(url) }
        let sourcePath = sourceTabs.first?.file.url?.standardizedFileURL.path
        let knownPaths = recent + Array((preferenceDefaults.dictionary(forKey: "positions") ?? [:]).keys)
            + Array(excludedDraftPaths) + Array(pendingFileOffsets.keys) + Array(pendingHomePaths)
            + annotationStore.items.compactMap(\.path) + bookmarkStore.items.compactMap(\.path)
        let oldPaths = Set([old] + sourceTabs.compactMap { $0.file.url?.standardizedFileURL.path }
            + knownPaths.filter { TextFile.locationIdentity(URL(fileURLWithPath: $0)) == oldResolved })

        // Preflight is complete. Keep the same buffer and undo manager; never
        // adopt the destination's text as an unsaved buffer's new baseline.
        stashCurrent()
        try sourceTabs.first?.file.relocate(to: url)
        try readingListStore.relocate(path: old, to: new)
        for tab in sourceTabs { tab.sourceAnchor = 0; tab.selection = NSRange(location: 0, length: 0); tab.scroll = .zero; tab.readingScroll = .zero; tab.hasWorkspacePosition = true }
        let documentID = sourceTabs.first?.file.id
            ?? annotationStore.items.first(where: { $0.path == old })?.documentID
            ?? bookmarkStore.items.first(where: { $0.path == old })?.documentID ?? UUID()
        for path in oldPaths {
            _ = annotationStore.migratePath(documentID: documentID, oldPath: path, newPath: new)
            _ = bookmarkStore.migratePath(documentID: documentID, oldPath: path, newPath: new)
        }
        recent = Array(NSOrderedSet(array: recent.map { oldPaths.contains($0) ? new : $0 })) as? [String] ?? recent
        var positions = preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
        let position = sourcePath.flatMap { positions[$0] } ?? positions[old]
        for path in oldPaths { positions.removeValue(forKey: path) }
        if position != nil { positions[new] = [0, 0, 0, 0, 0, 1, 0] }
        preferenceDefaults.set(positions, forKey: "positions")
        var excluded = excludedDraftPaths
        if !excluded.isDisjoint(with: oldPaths) { excluded.subtract(oldPaths); excluded.insert(new) }; excludedDraftPaths = excluded
        for path in oldPaths {
            if pendingFileOffsets.removeValue(forKey: path) != nil { pendingFileOffsets[new] = 0 }
            if pendingHomePaths.remove(path) != nil { pendingHomePaths.insert(new) }
        }
        let invalidatedPaths = Set(oldPaths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path })
            .union([oldResolved.path, destination.path])
        for path in invalidatedPaths { openPathRevisions[path, default: 0] += 1 }
        readingListSaveTask?.cancel()
        for tab in sourceTabs { tab.releasePresentation(); tab.updateKindAfterPathChange() }
        if sourceTabs.contains(where: { $0 === active }) {
            installedPresentation = nil
            selectTab(current, stash: false)
        }
        readingListStore.acknowledgeInvalidation(path: new)
        refreshTabs(); refreshRecent(); refreshRecentMenu()
        relocationNeedsSave = true
        try homeRetrySave()
    }
    func homeRetrySave() throws {
        var errors: [String] = []
        errors += annotationStore.save().errors
        let wasRelocating = relocationNeedsSave
        if wasRelocating {
            do { try bookmarkStore.save() } catch { errors.append(error.localizedDescription) }
            // Capturing the workspace stashes the current position. Commit the
            // list only after that capture, so a successful retry leaves no
            // newly dirtied reading metadata behind.
            errors += persistRecoveryAndWait().errors
        }
        readingListSaveTask?.cancel()
        do { try readingListStore.save() } catch { errors.append(error.localizedDescription) }
        if wasRelocating { relocationNeedsSave = !errors.isEmpty }
        if !errors.isEmpty { throw NSError(domain: "Qingyue.Home", code: 3, userInfo: [NSLocalizedDescriptionKey: errors.joined(separator: "；")]) }
    }
    func homePresentPreferences(relativeTo parent: NSWindow?) {
        if preferencesController == nil { preferencesController = PreferencesWindowController(state: preferencesState) }
        preferencesController?.onChange = { [weak self] state in self?.applyPreferences(state) }
        preferencesController?.update(state: preferencesState)
        preferencesController?.present(relativeTo: parent)
    }
    func homePresentReadingList(relativeTo parent: NSWindow?) {
        let controller = ReadingListWindow(store: readingListStore)
        controller.sourceLengthProvider = { [weak self] item in self?.homeOpenDocumentText[item.path]?.utf16.count }
        controller.onChange = { [weak self] in self?.onHomeStateChange?() }
        controller.openItem = { [weak self] item in self?.homeOpenLocation(path: item.path, sourceAnchor: item.sourceAnchor) }
        retainResource(controller); controller.present(relativeTo: parent)
    }
    func homePresentAnnotations(relativeTo parent: NSWindow?) {
        let controller = AnnotationPanelWindow(store: annotationStore, documentID: nil, path: nil)
        controller.jump = { [weak self] annotation in
            guard let self else { return }
            if let path = annotation.path { self.homeOpenLocation(path: path, sourceAnchor: annotation.sourceStart) }
            else if let index = self.tabs.firstIndex(where: { $0.file.id == annotation.documentID }) {
                self.selectTab(index, userInitiated: true); self.scrollToSource(annotation.sourceStart); self.onDocumentActivated?()
            }
        }
        controller.onChange = { [weak self] in self?.onHomeStateChange?() }
        retainResource(controller); controller.present(relativeTo: parent)
    }
    func homePresentWorkspace(root: URL, relativeTo parent: NSWindow?) {
        workspaceRoot = root.standardizedFileURL
        preferenceDefaults.set(workspaceRoot?.path, forKey: "workspaceRoot")
        let controller = WorkspaceBrowserWindow(rootURL: root, defaults: preferenceDefaults)
        controller.openFile = { [weak self] url in self?.openURLs([url]) }
        controller.rootChanged = { [weak self] root in
            self?.workspaceRoot = root
            self?.preferenceDefaults.set(root.path, forKey: "workspaceRoot")
        }
        controller.window?.appearance = parent?.appearance
        retainResource(controller); controller.showWindow(nil)
    }
    func homePrepareForReturn() { stashCurrent() }
    func homeApplyRhythm(_ rhythm: String) {
        guard let mode = ReadingRhythm(rawValue: rhythm) else { return }
        let anchor = active?.sourceAnchor ?? 0
        mode.persist(in: preferenceDefaults)
        let typography = mode.typography(in: preferenceDefaults)
        readingFontName = typography.fontName
        readingLineSpacing = CGFloat(typography.lineSpacing)
        readingParagraphSpacing = CGFloat(typography.paragraphSpacing)
        readingWidth = CGFloat(typography.width)
        for tab in tabs { tab.releasePresentation() }
        if reading || active?.splitPreview == true { renderReading(); scrollToSource(anchor) }
    }
}


/// Native drag target for the optional document context sidebar.
final class ReaderSidebarDivider: NSView {
    var onResize: ((CGFloat) -> Void)?
    private var lastX: CGFloat?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        identifier = NSUserInterfaceItemIdentifier("ReaderSidebarDivider")
        setAccessibilityIdentifier("ReaderSidebarDivider")
        setAccessibilityRole(.splitter)
        setAccessibilityLabel("调整文档侧栏宽度")
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }
    override func mouseDown(with event: NSEvent) { lastX = event.locationInWindow.x }
    override func mouseDragged(with event: NSEvent) {
        guard let previous = lastX else { return }
        lastX = event.locationInWindow.x
        onResize?(event.locationInWindow.x - previous)
    }
    override func mouseUp(with event: NSEvent) { lastX = nil }
}
