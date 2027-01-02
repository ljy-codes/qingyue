import AppKit
import UniformTypeIdentifiers

struct DocumentWordStats {
    let words: Int
    let estimatedMinutes: Int
    let approxLarge: Bool
}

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
    var contentRevision: Int = 0
    var lastTrackedWordCount: Int?
    private var statsCacheLength = -1
    private var statsCacheHead: UInt16 = 0
    private var statsCacheTail: UInt16 = 0
    private var cachedStats = DocumentWordStats(words: 0, estimatedMinutes: 0, approxLarge: false)

    init(_ file: TextFile) {
        self.file = file
        openedText = file.text; savedText = file.text
        kind = TextKind.detect(url: file.url, text: file.text)
        isReading = kind == .markdown || kind == .csv || file.isReadOnlyTail
        lastTrackedWordCount = file.text.utf16.count <= 300_000 ? WritingStatsCalculator.wordCount(of: file.text) : nil
        if file.isReadOnlyTail { recoverDraft = false }
        undo.levelsOfUndo = 100
    }
    var opensForReadingFromHome: Bool { kind == .plain || kind == .markdown || kind == .csv || file.isReadOnlyTail }
    func updateKindAfterPathChange() {
        if automaticKind { kind = TextKind.detect(url: file.url ?? file.suggestedName.map { URL(fileURLWithPath: $0) }, text: file.text) }
    }
    func releasePresentation() {
        mediaGeneration += 1; mediaTask?.cancel(); mediaTask = nil
        rendered = nil; renderKey = nil; mediaNotices = []
    }
    func wordStats(for text: String) -> DocumentWordStats {
        let ns = text as NSString
        let length = ns.length
        if length == 0 { return DocumentWordStats(words: 0, estimatedMinutes: 0, approxLarge: false) }
        if length > 500_000 {
            let approx = max(1, length / 2)
            return DocumentWordStats(words: approx, estimatedMinutes: max(1, (approx + 379) / 380), approxLarge: true)
        }
        let head = ns.character(at: 0)
        let tail = ns.character(at: length - 1)
        if length == statsCacheLength && head == statsCacheHead && tail == statsCacheTail {
            return cachedStats
        }
        var words = 0
        var inLatinWord = false
        for u in text.utf16 {
            let isCJK = (0x4E00...0x9FFF).contains(u) || (0x3400...0x4DBF).contains(u)
                || (0x3040...0x30FF).contains(u) || (0xAC00...0xD7AF).contains(u)
            if isCJK {
                words += 1
                inLatinWord = false
            } else {
                let isWord = (48...57).contains(u) || (65...90).contains(u) || (97...122).contains(u)
                    || (0x00C0...0x024F).contains(u) || u == 95 || u == 39
                if isWord {
                    if !inLatinWord { words += 1; inLatinWord = true }
                } else {
                    inLatinWord = false
                }
            }
        }
        let mins = words == 0 ? 0 : max(1, (words + 379) / 380)
        let computed = DocumentWordStats(words: words, estimatedMinutes: mins, approxLarge: false)
        statsCacheLength = length; statsCacheHead = head; statsCacheTail = tail; cachedStats = computed
        return computed
    }
    func invalidateWordStats() { statsCacheLength = -1 }
}

final class ReaderWindow: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSSearchFieldDelegate, NSMenuItemValidation, NSSplitViewDelegate, NSMenuDelegate {
    var onDocumentActivated: (() -> Void)?
    var onReadingSelection: (() -> Void)?
    var onDocumentOpenFailure: ((Error) -> Bool)?
    var onHomeStateChange: (() -> Void)?
    var onReturnHome: (() -> Void)?
    var onOpenFiles: (() -> Void)?
    var isHomePresented: (() -> Bool)?
    var onOpenEPUB: (([URL]) -> Void)?
    var isEPUBPresented: (() -> Bool)?
    var onCloseEPUB: (() -> Void)?
    var onSaveEPUB: (() -> Void)?
    var onEPUBOpenPanel: (() -> Void)?
    var onEPUBQuickOpen: (() -> Void)?
    var onEPUBPreferences: (() -> Void)?
    var onEPUBReadingList: (() -> Void)?
    var onEPUBAdjustFont: ((Double) -> Void)?
    var onEPUBToggleTheme: (() -> Void)?
    var onEPUBSetWidth: ((Double) -> Void)?
    var onEPUBFileURL: (() -> URL?)?
    var onClearEPUBRecent: (() -> Void)?
    var documentCountForTests: Int { tabs.count }
    var isRestoringForTests: Bool { restoringWorkspace }
    var sourceAnchorForTests: Int { active?.sourceAnchor ?? 0 }
    static var automaticSaveIntervalForTests: TimeInterval { automaticSaveInterval }
    var sidebarToggleForTests: NSButton { sidebarToggleButton }
    var retainedPresentationCountForTests: Int { tabs.filter { $0.rendered != nil }.count }

    var tabs: [ReaderTab] = []
    var current = 0
    var changing = false
    var lineIndexUpdated = false
    let preferenceDefaults: UserDefaults
    var dark: Bool
    var themeID: ReaderThemeID
    var preferencesController: PreferencesWindowController?
    var systemDark: Bool { NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
    var theme: ReaderTheme { ReaderTheme(id: themeID, dark: dark) }
    var fontSize: CGFloat
    var wrapping: Bool
    var reading = false
    var focused = false
    var restoringLocation = false
    var syncingSplitScroll = false
    var liveResizeAnchor: Int?
    var followSystemAppearance: Bool
    var readingWidth: CGFloat
    var showingSidebar = true
    var showingNavigation: Bool { ReaderDefaults.navigationVisible(in: preferenceDefaults) }
    var searchVisible = false
    var recent: [String] { get { preferenceDefaults.stringArray(forKey: "recent") ?? [] } set { preferenceDefaults.set(newValue, forKey: "recent") } }
    var active: ReaderTab? { tabs.indices.contains(current) ? tabs[current] : nil }
    var isActiveReadOnly: Bool { active?.file.isReadOnlyTail == true }
    let root = ColorView()
    let navigation = ReaderNavigationRail()
    var navigationWidth: NSLayoutConstraint!
    var saveButton: ActionButton!
    var sidebarSelector: WindowsPopupButton!
    let sidebar = ColorView()
    let sidebarDivider = ReaderSidebarDivider()
    let canvas = ColorView()
    let header = NSView()
    let menuRow = ColorView()
    let windowMenuBar = WindowMenuBar()
    var menuRowHeight: NSLayoutConstraint!
    var menuBarWidth: NSLayoutConstraint!
    var headerMenuLeading: NSLayoutConstraint!
    var headerFullLeading: NSLayoutConstraint!
    var sidebarToggleButton: ActionButton!
    var navigationToggleButton: ActionButton!
    var sidebarCloseButton: ActionButton!
    var branding: NSStackView!
    var focusHiddenActions: [NSView] = []
    let titleLabel = NSTextField(labelWithString: "轻阅")
    let subtitle = NSTextField(labelWithString: "本机文本 · 阅读与编辑")
    let sideTitle = NSTextField(labelWithString: "最近打开")
    let sideNote = NSTextField(wrappingLabelWithString: "⌘O  打开文件\n⌘S  保存修改\n⌘F  查找文本")
    let recentStack = FlippedStackView()
    let tabsStack = TabStripView()
    var tabViewIDs: [UUID] = []
    var tabTitleButtons: [ActionButton] = []
    let tabScroll = NSScrollView()
    let editorScroll = NSScrollView()
    let editor = EditorTextView(frame: .zero)
    let preview = ReadingTextView(frame: .zero)
    let previewScroll = NSScrollView()
    let documentSplit = NSSplitView()
    var layingOutPanes = false
    var splitFraction: CGFloat = 0.5
    var presentationGeneration = 0
    var formattingGeneration = 0
    var splitTask: DispatchWorkItem?
    var searchReturnOffset: Int?
    var contextualOffset = 0
    var resourceWindows: [NSWindowController] = []
    var externalCheckRunning = false
    var operation: ReaderOperation?
    var installedPresentation: NSAttributedString?
    var outlineMode = false
    let sidebarMode = NSSegmentedControl(labels: ["目录", "最近"], trackingMode: .selectOne, target: nil, action: nil)
    var outlineButtons: [(Int, ActionButton)] = []
    var ruler: LineNumberRuler!
    let tools = WindowsFlowToolbar()
    let toolsContainer = ColorView()
    let tabRow = ColorView()
    let workspaceBody = NSView()
    let footer = ColorView()
    var clearRecentButton: ActionButton!
    var sidebarRecentButton: ActionButton!
    var sidebarOutlineButton: ActionButton!
    var toolbarCopyButton: ActionButton!
    var toolbarOptions: WindowsPopupButton!
    var markdownEditOptions: WindowsPopupButton!
    var returnPositionButton: ActionButton!
    let presentationHint = NSTextField(labelWithString: "")
    let markdownStateBadge = NSTextField(labelWithString: "")
    let markdownWritingHint = NSTextField(labelWithString: "- + 空格 → 圆点 · Tab / Shift+Tab 调整层级")
    let searchBar = NSStackView()
    let replaceBar = NSStackView()
    var replacementVisible = false
    let searchContainer = NSView()
    let searchOptionsRow = NSStackView()
    let caseCheck = NSButton(checkboxWithTitle: "区分大小写", target: nil, action: nil)
    let regexCheck = NSButton(checkboxWithTitle: "正则", target: nil, action: nil)
    let wordCheck = NSButton(checkboxWithTitle: "全词", target: nil, action: nil)
    let replaceInSelectionCheck = NSButton(checkboxWithTitle: "仅在选区内", target: nil, action: nil)
    let findCounter = NSTextField(labelWithString: "")
    var cancelSearchButton: ActionButton!
    var replacementScopeRange: NSRange?
    var replacementScopeInvalidated = false
    var replacementScopeTabID: UUID?
    var isReplacingWithinScope = false
    let searchQueue = DispatchQueue(label: "qingyue.search", qos: .userInitiated)
    var searchTask: DispatchWorkItem?
    var searchCancellation: TextSearchCancellation?
    var selectionHighlightTask: DispatchWorkItem?
    var selectionHighlightCancellation: TextSearchCancellation?
    var selectionHighlightVersion = 0
    var selectionHighlightMatches: [SearchMatch] = []
    weak var paintedBackgroundView: NSTextView?
    var paintedBackgroundRanges: [NSRange] = []
    var paintedAnnotationRanges: [(view: NSTextView, range: NSRange)] = []
    var lastAnnotationColorIndex = 0
    var searchVersion = 0
    var searchReady = false
    var searchMatches: [SearchMatch] = []
    var searchIndex = -1
    var pendingFind: Bool?
    var openingPaths = Set<String>()
    var openPathRevisions: [String: Int] = [:]
    var openingGeneration = 0
    let fileOpenQueue = DispatchQueue(label: "qingyue.file-open", qos: .userInitiated)
    var showLineNumbers: Bool
    var showInvisibles: Bool
    var readingFontName: String
    var readingLineSpacing: CGFloat
    var readingParagraphSpacing: CGFloat
    var txtFontName: String
    var writingWidth: CGFloat
    var highlightCurrentLine: Bool
    var focusDimInactiveParagraphs: Bool
    var typewriterScrolling: Bool
    var autoHeadingStyling: Bool
    var showInsertionCursor: Bool
    var webSearchConfig: WebSearchConfig
    var lastMarkdownTextColorHex: String?
    var paintedFocusDimRanges: [NSRange] = []
    var largeVisibleHighlightTask: DispatchWorkItem?
    let renderQueue = DispatchQueue(label: "qingyue.reading-render", qos: .userInitiated)
    var userToggledSidebarExplicitly = false
    var writingStatsStore: WritingStatsStore!
    var writingStatsController: WritingStatsWindowController?
    var localHistoryStore: LocalHistoryStore!
    var localHistoryController: LocalHistoryWindowController?
    let searchField = NSSearchField()
    let replaceField = NSTextField()
    let statusLeft = NSTextField(labelWithString: "就绪")
    let statusRight = NSTextField(labelWithString: "行 1，列 1")
    let kindPopup = WindowsPopupButton()
    let codecPopup = WindowsPopupButton()
    let endingPopup = WindowsPopupButton()
    var sidebarWidth: NSLayoutConstraint!
    var rulerWidth: NSLayoutConstraint!
    var searchHeight: NSLayoutConstraint!
    var buttons: [ActionButton] = []
    var themeButton: ActionButton!
    var readButton: ActionButton!
    var duplicateCopyButton: ActionButton!
    var wrapButton: ActionButton!
    var formatButton: ActionButton!
    var formatOptionsMenu: WindowsPopupButton!
    var formatToolbarGroup: FormattingToolbarGroup!
    var lastFormattingSkips: [String] = []
    var splitButton: ActionButton!
    var structureButton: ActionButton!
    var focusButton: ActionButton!
    var replacementButtons: [ActionButton] = []
    var tabsHeight: NSLayoutConstraint!
    var toolsHeight: NSLayoutConstraint!
    var headerHeight: NSLayoutConstraint!
    var canvasInsetLeading: NSLayoutConstraint!
    var canvasFullLeading: NSLayoutConstraint!
    var statusNormalTrailing: NSLayoutConstraint!
    var statusReadingTrailing: NSLayoutConstraint!
    var highlightTask: DispatchWorkItem?
    var recoveryTask: DispatchWorkItem?
    var automaticSaveTimer: Timer?
    static let automaticSaveInterval: TimeInterval = 5 * 60
    var generation = 0
    var shuttingDown = false
    lazy var workspace = WorkspaceStore(root: dataDirectory)
    var annotationStore: AnnotationStore!
    var readingListStore: ReadingListStore!
    var bookmarkStore: BookmarkStore!
    var readingListSaveTask: DispatchWorkItem?
    var relocationNeedsSave = false
    var suppressedReadingPaths = Set<String>()
    var unavailableReadingPaths = Set<String>()
    var workspaceRoot: URL?
    var pendingFileOffsets: [String: Int] = [:]
    var pendingHomePaths = Set<String>()
    var updateRequest: URLSessionDataTask?
    var externalConflictID: UUID?
    var keepExternalButton: ActionButton!
    var acceptExternalButton: ActionButton!
    var recheckExternalButton: ActionButton!
    var restoringWorkspace = false
    var deferredOpenURLs: [URL] = []
    var pendingNewDocument = false
    var recoveryEnabled: Bool
    var restoreSessionEnabled: Bool
    var restoreNotices: [String] = []
    var excludedDraftPaths: Set<String> { get { Set(preferenceDefaults.stringArray(forKey: "excludedDraftPaths") ?? []) } set { preferenceDefaults.set(Array(newValue).sorted(), forKey: "excludedDraftPaths") } }
    var persistenceGeneration = 0
    var lastDraftSave: Date?
    var quickOpenController: QuickOpenController?
    var recentMenu: NSMenu?
    var modalDepth = 0
    var deferredDocumentMutations: [() -> Void] = []
    var savingAll = false
    var closeBatch = false
    let supportOverride: URL?
    let createsInitialDocument: Bool
    let isolatesWindowPreferences: Bool
    var dataDirectory: URL {
        if let path = supportOverride { return path }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LightReader", isDirectory: true)
    }
    var recoveryURL: URL { dataDirectory.appendingPathComponent("Recovery.json") }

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
        showInvisibles = preferenceDefaults.object(forKey: "showInvisibles") as? Bool ?? false
        readingFontName = typography.fontName
        readingLineSpacing = CGFloat(typography.lineSpacing)
        readingParagraphSpacing = CGFloat(typography.paragraphSpacing)
        txtFontName = preferenceDefaults.string(forKey: "txtFontName") ?? "PingFang SC"
        let savedWritingWidth = preferenceDefaults.double(forKey: "writingWidth")
        writingWidth = savedWritingWidth > 0 ? CGFloat(savedWritingWidth) : 720
        highlightCurrentLine = preferenceDefaults.object(forKey: "highlightCurrentLine") as? Bool ?? true
        focusDimInactiveParagraphs = preferenceDefaults.object(forKey: "focusDimInactiveParagraphs") as? Bool ?? true
        typewriterScrolling = preferenceDefaults.object(forKey: "typewriterScrolling") as? Bool ?? false
        autoHeadingStyling = preferenceDefaults.object(forKey: "autoHeadingStyling") as? Bool ?? true
        showInsertionCursor = preferenceDefaults.object(forKey: "showInsertionCursor") as? Bool ?? true
        webSearchConfig = WebSearchSettings.load(from: preferenceDefaults)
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
        writingStatsStore = WritingStatsStore(defaults: preferenceDefaults)
        localHistoryStore = LocalHistoryStore(supportDirectory: dataDirectory)
        if let path = preferenceDefaults.string(forKey: "workspaceRoot") { workspaceRoot = URL(fileURLWithPath: path) }
        let defaults = preferenceDefaults
        if defaults.string(forKey: "readerThemeID") == nil, defaults.string(forKey: "readerTheme") == "WarmPaper" {
            if defaults.object(forKey: "followSystemAppearance") as? Bool ?? true {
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
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: editorScroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled(_:)), name: NSView.boundsDidChangeNotification, object: previewScroll.contentView)
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(navigationVisibilityChanged), name: ReaderDefaults.navigationVisibilityDidChange, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(systemAppearanceChanged), name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }

    func label(_ text: String, _ size: CGFloat = 12, bold: Bool = false) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.font = .systemFont(ofSize: size, weight: bold ? .semibold : .regular)
        field.textColor = theme.muted
        return field
    }
    func button(_ title: String, symbol: String? = nil, primary: Bool = false, _ action: @escaping () -> Void) -> ActionButton {
        let b = ActionButton(title, symbol: symbol, action: action)
        b.controlHeight = 26; b.horizontalPadding = 10
        b.isEmphasized = primary; buttons.append(b)
        return b
    }
    func fixed(_ view: NSView, height: CGFloat) {
        view.translatesAutoresizingMaskIntoConstraints = false
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
    }
    func add(_ child: NSView, to parent: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(child)
    }
    func stack(_ views: [NSView], spacing: CGFloat = 8) -> NSStackView {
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
        sidebarToggleButton.setAccessibilityLabel("显示或隐藏目录与侧栏"); sidebarToggleButton.toolTip = "显示 / 隐藏目录与侧栏 · ⌘B"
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
        duplicateCopyButton = button("复制为可编辑副本", primary: true) { [weak self] in self?.duplicateReadOnlyAsEditableCopy(nil) }
        duplicateCopyButton.setAccessibilityIdentifier("ReaderDuplicateEditableCopy")
        duplicateCopyButton.isHidden = true
        focusButton = button("专注") { [weak self] in self?.toggleFocus(nil) }
        let settingsButton = button("设置", symbol: "gearshape") { [weak self] in self?.showPreferences(nil) }
        settingsButton.setAccessibilityLabel("阅读外观与编辑设置")
        let homeButton = button("", symbol: "house") { [weak self] in self?.onReturnHome?() }
        homeButton.setAccessibilityIdentifier("ReaderReturnHome"); homeButton.setAccessibilityLabel("返回书房")
        add(homeButton, to: tabRow)
        let headerActions = stack([open, saveButton, readButton, duplicateCopyButton, focusButton], spacing: 8); add(headerActions, to: header)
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
        replaceInSelectionCheck.font = .systemFont(ofSize: 12)
        replaceInSelectionCheck.target = self
        replaceInSelectionCheck.action = #selector(toggleReplaceInSelection(_:))
        replaceInSelectionCheck.setAccessibilityIdentifier("ReplaceInSelectionCheck")
        findCounter.font = .systemFont(ofSize: 11); findCounter.lineBreakMode = .byTruncatingTail
        findCounter.setContentHuggingPriority(.defaultLow, for: .horizontal)
        cancelSearchButton = button("取消查找") { [weak self] in self?.hideFind() }
        cancelSearchButton.setAccessibilityLabel("取消查找")
        [caseCheck, regexCheck, wordCheck, replaceInSelectionCheck, findCounter, cancelSearchButton].forEach { searchOptionsRow.addArrangedSubview($0) }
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
        formattingMenu.delegate = self
        refreshFormattingOptionsMenu(formattingMenu)
        formatOptionsMenu.menu = formattingMenu
        formatToolbarGroup = FormattingToolbarGroup(command: formatButton, menu: formatOptionsMenu)
        structureButton = button("JSON 结构") { [weak self] in self?.showJSONStructure(nil) }
        splitButton = button("分屏编辑") { [weak self] in self?.toggleSplitPreview(nil) }
        toolbarCopyButton = button("复制全文（含图片）") { [weak self] in self?.copyReadingFull(nil) }
        toolbarOptions = WindowsPopupButton(frame: .zero, pullsDown: true); toolbarOptions.font = .systemFont(ofSize: 12); toolbarOptions.setAccessibilityLabel("更多阅读操作"); toolbarOptions.setAccessibilityIdentifier("ReaderMore")
        let options = NSMenu(); options.autoenablesItems = true
        options.addItem(NSMenuItem(title: "更多 ▾", action: nil, keyEquivalent: ""))
        for (title, action) in [("专注阅读", #selector(toggleFocus(_:))), ("返回跳转前位置", #selector(returnReadingPosition(_:))), ("添加 / 移除书签", #selector(toggleBookmark(_:))), ("查看批注…", #selector(showAnnotations(_:))), ("写作统计与章节字数…", #selector(showWritingStats(_:))), ("本地历史版本…", #selector(showLocalHistory(_:))), ("复制全文（含图片）", #selector(copyReadingFull(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; options.addItem(item)
        }
        options.addItem(.separator())
        for (title, action) in [("复制全文纯文本", #selector(copyReadingPlain(_:))), ("复制 Markdown 源文", #selector(copyMarkdownSource(_:))), ("复制当前代码 / 图表源码", #selector(copyCodeBlock(_:))), ("复制当前表格", #selector(copyTableBlock(_:))), ("导出 HTML（含图片）…", #selector(exportReadingHTML(_:))), ("导出 PDF…", #selector(exportReadingPDF(_:))), ("打印…", #selector(printCurrentDocument(_:)))] { let i = NSMenuItem(title: title, action: action, keyEquivalent: ""); i.target = self; options.addItem(i) }
        toolbarOptions.menu = options
        markdownEditOptions = WindowsPopupButton(frame: .zero, pullsDown: true)
        markdownEditOptions.font = .systemFont(ofSize: 12); markdownEditOptions.setAccessibilityLabel("Markdown 编辑")
        let markdownMenu = NSMenu()
        markdownMenu.addItem(NSMenuItem(title: "Markdown 编辑 ▾", action: nil, keyEquivalent: ""))
        for (title, action) in [("加粗选中文字", #selector(toggleMarkdownBold(_:))), ("修改字体颜色…", #selector(chooseMarkdownTextColor(_:)))] {
            let item = markdownMenu.addItem(withTitle: title, action: action, keyEquivalent: "")
            item.target = self
        }
        markdownMenu.addItem(.separator())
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
        let find = button("查找", symbol: "magnifyingglass") { [weak self] in self?.showFind(nil) }
        find.setAccessibilityIdentifier("ReaderFind")
        settingsButton.title = "Aa"; settingsButton.image = nil; settingsButton.setAccessibilityIdentifier("ReaderTypography")
        [find, settingsButton, toolbarOptions!, formatToolbarGroup!, structureButton!, splitButton!, markdownEditOptions!, markdownStateBadge].forEach { tools.addArrangedSubview($0) }
        keepExternalButton = button("保留当前编辑") { [weak self] in self?.keepExternalEdits(nil) }
        acceptExternalButton = button("接纳磁盘版本") { [weak self] in self?.acceptExternalVersion(nil) }
        recheckExternalButton = button("重新检查") { [weak self] in self?.recheckExternalVersion(nil) }
        for control in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { control.isHidden = true; tools.addArrangedSubview(control) }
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
        editor.selectionFormatMenu = { [weak self] in self?.plainSelectionContextMenu() }
        editor.markdownStyleMenu = { [weak self] in self?.markdownSelectionStyleMenu() ?? [] }
        editor.webSearchMenu = { [weak self] in
            guard let self else { return [] }
            return self.webSearchMenuItems(for: self.editor)
        }
        editor.showsInsertionCursor = showInsertionCursor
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
            guard let self, !self.reading, !self.isActiveReadOnly, !self.restoringWorkspace, !self.shuttingDown else { return nil }
            if self.active?.kind == .plain {
                let options = ReaderFormattingSettings.load(from: self.preferenceDefaults)
                return options.continueNumbers
                    ? TextFormatting.headingEdit(self.editor.string, selection: selection, action: action,
                                                 width: options.outlineWidth, explicitOutlineMode: options.outlineWritingMode)
                    : nil
            }
            guard self.canEditTable else { return nil }
            return MarkdownListEditing.edit(text: self.editor.string, selection: selection, action: action)
        }
        editor.showsInvisibleCharacters = showInvisibles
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
        preview.copyCodeSource = { [weak self] code in
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(code, forType: .string)
            self?.updateStatus("已复制代码块源码")
        }
        preview.isEditable = false; preview.isSelectable = true; preview.isRichText = true; preview.textContainerInset = NSSize(width: 32, height: 26); preview.autoresizingMask = [.width]; preview.isVerticallyResizable = true; preview.setAccessibilityLabel("阅读区"); preview.delegate = self; preview.textContainer?.widthTracksTextView = true
        sidebarWidth = sidebar.widthAnchor.constraint(equalToConstant: min(340, max(180, preferenceDefaults.object(forKey: "documentSidebarWidth") as? Double ?? 196))); rulerWidth = ruler.widthAnchor.constraint(equalToConstant: showLineNumbers ? 48 : 0)
        searchHeight = searchContainer.heightAnchor.constraint(equalToConstant: 0); tabsHeight = tabRow.heightAnchor.constraint(equalToConstant: 34); toolsHeight = toolsContainer.heightAnchor.constraint(equalToConstant: 42); headerHeight = header.heightAnchor.constraint(equalToConstant: 40); menuRowHeight = menuRow.heightAnchor.constraint(equalToConstant: 40)
        menuBarWidth = windowMenuBar.widthAnchor.constraint(equalToConstant: 310)
        headerMenuLeading = header.leadingAnchor.constraint(equalTo: menuRow.leadingAnchor)
        headerFullLeading = header.leadingAnchor.constraint(equalTo: menuRow.leadingAnchor)
        canvasInsetLeading = canvas.leadingAnchor.constraint(equalTo: sidebar.trailingAnchor); canvasFullLeading = canvas.leadingAnchor.constraint(equalTo: workspaceBody.leadingAnchor)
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

    func editorFont() -> NSFont {
        if reading { return NSFont(name: readingFontName, size: fontSize + 1) ?? .systemFont(ofSize: fontSize + 1) }
        if active?.kind == .plain { return resolvedTXTFont(size: fontSize) }
        return .monospacedSystemFont(ofSize: fontSize, weight: .regular)
    }
    func applyEditorTabLayout() {
        guard !editor.hasMarkedText() else { return }
        let wasChanging = changing; changing = true
        defer { changing = wasChanging }
        let font = editorFont()
        let style = editorParagraphStyle(for: font)
        editor.defaultParagraphStyle = style
        if let storage = editor.textStorage, storage.length > 0 {
            if storage.length <= 200_000 {
                storage.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: storage.length))
            } else {
                let target = NSRange(location: 0, length: min(storage.length, 30_000))
                storage.addAttribute(.paragraphStyle, value: style, range: target)
            }
        }
        var attributes = editor.typingAttributes
        attributes[.paragraphStyle] = style
        editor.typingAttributes = attributes
    }
    func applyTheme() {
        if followSystemAppearance { dark = NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
        window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        AppIconTheme.apply(AppIconTheme.parse(preferenceDefaults.string(forKey: "iconTheme")), defaults: preferenceDefaults)
        root.color = theme.window; sidebar.color = theme.panel; canvas.color = theme.editor
        menuRow.color = theme.panel; tabRow.color = theme.main; footer.color = theme.panel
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
        editor.invisibleCharacterColor = theme.muted.withAlphaComponent(dark ? 0.50 : 0.46)
        editor.selectedTextAttributes = [.backgroundColor: theme.selection, .foregroundColor: theme.text]
        previewScroll.backgroundColor = theme.editor
        editorScroll.backgroundColor = theme.editor; preview.backgroundColor = theme.editor; preview.textColor = theme.text
        preview.codeBlockSurfaceColor = theme.muted.withAlphaComponent(dark ? 0.14 : 0.08)
        preview.codeBlockBadgeColor = theme.panel
        preview.codeBlockBorderColor = theme.border.withAlphaComponent(0.55)
        preview.codeBlockMutedTextColor = theme.muted
        preview.codeBlockAccentColor = theme.accentText
        preview.diagramCardSurfaceColor = theme.panel
        applyCurrentLineStyle()
        applyFocusParagraphDimming()
        ruler.ink = theme.muted; ruler.background = theme.panel; ruler.savedInk = theme.saved; ruler.unsavedInk = theme.unsaved; ruler.needsDisplay = true
        for b in buttons { style(b) }
        themeButton.title = followSystemAppearance ? "随系统" : (dark ? "明亮" : "深色")
        refreshTabs(); refreshRecent(); scheduleHighlight(immediate: true)
        if reading || active?.splitPreview == true { renderReading() }
        else if outlineMode { refreshRecent() }
        updateFormattingControl()
        preferencesController?.update(state: preferencesState)
        onHomeStateChange?()
    }
    func style(_ b: ActionButton) {
        b.fill = b.isEmphasized ? theme.accent : theme.button; b.hoverFill = b.isEmphasized ? theme.accent : theme.hover; b.borderColor = theme.border
        b.ink = b.isEmphasized ? theme.accentForeground : theme.text
    }
    func refreshTabs() {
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
            let tailBadge = tab.file.isReadOnlyTail ? " [尾部只读]" : ""
            let title = (tab.file.isDirty ? "● " : "") + tab.file.title + tailBadge
            if b.title != title { b.title = title }
            b.fill = index == current ? theme.tabSelected : theme.window; b.ink = index == current ? theme.text : theme.muted
            b.bottomAccent = index == current ? theme.accent : .clear; b.borderColor = .clear; b.hoverFill = theme.hover
            if let cell = b.superview { cell.wantsLayer = true; cell.layer?.backgroundColor = b.fill.cgColor; cell.layer?.borderWidth = 0
                if let close = cell.subviews.compactMap({ $0 as? ActionButton }).first(where: { $0 !== b }) { close.ink = theme.muted; close.fill = b.fill; close.hoverFill = theme.hover }
            }
            b.toolTip = tab.file.url?.path ?? "尚未保存的文档"
            b.constraints.first(where: { $0.firstAttribute == .width && $0.relation == .equal })?.constant = min(220, max(116, CGFloat(title.count * 8 + 36)))
        }
        window?.title = "\(active?.file.title ?? "轻阅") — 轻阅旗舰版"
        window?.isDocumentEdited = active?.file.isDirty ?? false
        window?.representedURL = active?.file.url
    }
    func refreshRecent() {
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
    func remember(_ url: URL) {
        var items = recent.filter { $0 != url.path }; items.insert(url.path, at: 0); recent = Array(items.prefix(15)); refreshRecent(); refreshRecentMenu()
    }
    @objc func clearRecent(_ sender: Any?) {
        recent = []; preferenceDefaults.removeObject(forKey: "positions"); refreshRecent(); refreshRecentMenu()
        onClearEPUBRecent?()
    }
    func configureWindowMenus(_ groups: [WindowMenuGroup]) { windowMenuBar.setGroups(groups) }
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === formatOptionsMenu?.menu {
            refreshFormattingOptionsMenu(menu)
        }
    }
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard let action = item.action else { return true }
        let presentingEPUB = isEPUBPresented?() == true
        if action == #selector(saveDocument(_:)) { item.title = presentingEPUB ? "保存阅读位置" : "保存" }
        if action == #selector(closeCurrent(_:)) { item.title = presentingEPUB ? "关闭 EPUB" : "关闭当前标签" }
        // The global menu targets this controller even while its text tabs are
        // hidden behind the EPUB window. Never edit or export a hidden buffer.
        if presentingEPUB {
            guard modalDepth == 0 else { return false }
            let publicationCommands: Set<Selector> = [
                #selector(newDocument(_:)), #selector(openDocument(_:)),
                #selector(openRecentItem(_:)), #selector(clearRecent(_:)),
                #selector(quickOpen(_:)), #selector(showPreferences(_:)),
                #selector(showReadingList(_:)), #selector(checkForUpdates(_:)),
                #selector(showGuide(_:)), #selector(showRestoreNotices(_:)),
                #selector(saveDocument(_:)), #selector(closeCurrent(_:)),
                #selector(increaseFont(_:)), #selector(decreaseFont(_:)),
                #selector(toggleTheme(_:)), #selector(changeReadingWidth(_:)),
                #selector(copyCurrentPath(_:)), #selector(revealCurrentFile(_:))
            ]
            return publicationCommands.contains(action)
        }
        if action == #selector(toggleSidebar(_:)) { item.state = showingSidebar ? .on : .off }
        if action == #selector(toggleNavigation(_:)) { item.state = showingNavigation ? .on : .off }
        if action == #selector(toggleReading(_:)) { item.state = reading ? .on : .off }
        if action == #selector(toggleFocus(_:)) { item.state = focused ? .on : .off }
        if action == #selector(toggleWrap(_:)) { item.state = wrapping ? .on : .off }
        if action == #selector(toggleLineNumbers(_:)) { item.state = showLineNumbers ? .on : .off }
        if action == #selector(toggleInvisibles(_:)) { item.state = showInvisibles ? .on : .off }
        if action == #selector(toggleInsertionCursor(_:)) { item.state = showInsertionCursor ? .on : .off }
        if action == #selector(toggleAutoHeadingStyling(_:)) { item.state = autoHeadingStyling ? .on : .off }
        if action == #selector(toggleCurrentLineHighlight(_:)) { item.state = highlightCurrentLine ? .on : .off }
        if action == #selector(toggleFocusDimParagraphs(_:)) { item.state = focusDimInactiveParagraphs ? .on : .off }
        if action == #selector(toggleTypewriterScrolling(_:)) { item.state = typewriterScrolling ? .on : .off }
        if action == #selector(toggleCurrentDraftRecovery(_:)) { item.state = active?.recoverDraft == true ? .on : .off }
        if modalDepth > 0 { return false }
        if action == #selector(toggleNavigation(_:)) { return !focused || isHomePresented?() == true }
        if action == #selector(clearRecent(_:)) || action == #selector(showGuide(_:)) || action == #selector(showRestoreNotices(_:)) { return true }
        if restoringWorkspace { return false }
        let documentIndependent: Set<Selector> = [
            #selector(newDocument(_:)), #selector(openDocument(_:)), #selector(openOversizedTailDocument(_:)),
            #selector(openWorkspace(_:)), #selector(globalSearch(_:)), #selector(quickOpen(_:)),
            #selector(showReadingList(_:)), #selector(showPreferences(_:)), #selector(openWebSearchPreferences(_:)),
            #selector(toggleTheme(_:)), #selector(checkForUpdates(_:)),
            #selector(toggleInsertionCursor(_:)), #selector(toggleAutoHeadingStyling(_:))
        ]
        if documentIndependent.contains(action) { return true }
        if action == #selector(duplicateReadOnlyAsEditableCopy(_:)) { return isActiveReadOnly && !shuttingDown && !restoringWorkspace }
        if isActiveReadOnly {
            let readOnlyBlocked: Set<Selector> = [
                #selector(toggleReading(_:)), #selector(toggleSplitPreview(_:)),
                #selector(showReplace(_:)), #selector(replaceOne(_:)), #selector(replaceAll(_:)),
                #selector(saveDocument(_:)), #selector(renameCurrentDocument(_:)),
                #selector(toggleCurrentDraftRecovery(_:)), #selector(reopenEncoding(_:)),
                #selector(formatDocument(_:)), #selector(formatSelection(_:)),
                #selector(previewFormatting(_:)), #selector(showFormattingOptions(_:)),
                #selector(formatJSON(_:)), #selector(insertBlock(_:)),
                #selector(openGridTableEditor(_:)), #selector(normalizeCurrentTable(_:)),
                #selector(insertMarkdownTableRow(_:)), #selector(deleteMarkdownTableRow(_:)),
                #selector(insertMarkdownTableColumn(_:)), #selector(deleteMarkdownTableColumn(_:)),
                #selector(alignMarkdownTableLeft(_:)), #selector(alignMarkdownTableCenter(_:)),
                #selector(alignMarkdownTableRight(_:)), #selector(toggleMarkdownTask(_:)),
                #selector(pasteMarkdownTable(_:)), #selector(insertMarkdownImage(_:)),
                #selector(toggleMarkdownBold(_:)), #selector(chooseMarkdownTextColor(_:)),
                #selector(moveLinesUp(_:)), #selector(moveLinesDown(_:)),
                #selector(duplicateLines(_:)), #selector(deleteLines(_:)),
                #selector(quickFormatPlain(_:))
            ]
            if readOnlyBlocked.contains(action) { return false }
        }
        if action == #selector(undoEdit(_:)) || action == #selector(redoEdit(_:)) {
            let fieldUndo = (window?.firstResponder as? NSTextView).flatMap { $0.isFieldEditor ? $0.undoManager : nil }
            if (reading || isActiveReadOnly) && fieldUndo == nil { return false }
            let manager = fieldUndo ?? active?.undo
            return action == #selector(undoEdit(_:)) ? manager?.canUndo == true : manager?.canRedo == true
        }
        if action == #selector(moveLinesUp(_:)) || action == #selector(moveLinesDown(_:)) || action == #selector(duplicateLines(_:)) || action == #selector(deleteLines(_:)) {
            return active != nil && !reading && !isActiveReadOnly && !shuttingDown && !restoringWorkspace
        }
        if action == #selector(quickFormatPlain(_:)) {
            return active?.kind == .plain && !reading && !isActiveReadOnly && !shuttingDown && !restoringWorkspace
        }
        if action == #selector(formatSelection(_:)) {
            return active != nil && !reading && !isActiveReadOnly && !shuttingDown && !restoringWorkspace && editor.selectedRange().length > 0
        }
        if action == #selector(formatDocument(_:)) || action == #selector(previewFormatting(_:)) || action == #selector(showFormattingOptions(_:)) { return active != nil && !reading && !isActiveReadOnly && !shuttingDown && !restoringWorkspace }
        if action == #selector(showFormattingSkips(_:)) { return !lastFormattingSkips.isEmpty && !shuttingDown }
        if action == #selector(formatJSON(_:)) { return active?.kind == .json && !reading }
        let markdownEdits: Set<Selector> = [
            #selector(insertMarkdownTableRow(_:)), #selector(deleteMarkdownTableRow(_:)),
            #selector(insertMarkdownTableColumn(_:)), #selector(deleteMarkdownTableColumn(_:)),
            #selector(alignMarkdownTableLeft(_:)), #selector(alignMarkdownTableCenter(_:)), #selector(alignMarkdownTableRight(_:)),
            #selector(insertBlock(_:)), #selector(pasteMarkdownTable(_:))
        ]
        if markdownEdits.contains(action) { return canEditTable }
        if action == #selector(toggleMarkdownTask(_:)) || action == #selector(insertMarkdownImage(_:))
            || action == #selector(toggleMarkdownBold(_:)) || action == #selector(chooseMarkdownTextColor(_:)) {
            return active?.kind == .markdown && !reading && !isActiveReadOnly
        }
        if action == #selector(performWebSearch(_:)) {
            if let payload = item.representedObject as? WebSearchMenuPayload {
                return !payload.rawQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return selectedTextForWebSearch() != nil
        }
        if action == #selector(copyCurrentPath(_:)) || action == #selector(revealCurrentFile(_:)) || action == #selector(reloadDocument(_:)) || action == #selector(reopenEncoding(_:)) || action == #selector(showLocalHistory(_:)) { return active?.file.url != nil }
        if action == #selector(selectNumberedTab(_:)) { return !tabs.isEmpty && (item.tag == 8 || item.tag < tabs.count) }
        if action == #selector(moveCurrentTabLeft(_:)) { return current > 0 }
        if action == #selector(moveCurrentTabRight(_:)) { return current + 1 < tabs.count }
        return active != nil
    }
    @objc func renameCurrentDocument(_ sender: Any?) { if let id = active?.file.id { renameDocument(id: id) } }
    @objc func renameContextTab(_ item: NSMenuItem) { if let id = item.representedObject as? UUID { renameDocument(id: id) } }
    func renameDocument(id: UUID) {
        guard !restoringWorkspace, modalDepth == 0, let i = tabs.firstIndex(where: { $0.file.id == id }) else { return }
        guard !tabs[i].file.isReadOnlyTail else { updateStatus("只读尾部片段不能直接重命名原文件"); return }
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
    func refreshRecentMenu() {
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
    @objc func openRecentItem(_ item: NSMenuItem) { if let path = item.representedObject as? String { openURLs([URL(fileURLWithPath: path)]) } }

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
        if isEPUBPresented?() == true { onEPUBOpenPanel?(); return }
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false
        p.message = "打开本机文本文件 · TXT / JSON / YAML / MD / CSV / 配置文件"
        if runDocumentModal({ p.runModal() }) == .OK { openURLs(p.urls) }
    }
    @objc func openOversizedTailDocument(_ sender: Any?) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = false; p.canChooseDirectories = false
        p.message = "只读打开超大日志或文本文件尾部（最后 8 MB，不会截断原文件）"
        if runDocumentModal({ p.runModal() }) == .OK, let url = p.url {
            openTailURL(url)
        }
    }
    func openTailURL(_ url: URL, maxBytes: Int = TextFile.tailPreviewBytes) {
        if modalDepth > 0 { deferredDocumentMutations.append { [weak self] in self?.openTailURL(url, maxBytes: maxBytes) }; return }
        do {
            let file = try TextFile.openTail(url, maxBytes: maxBytes)
            stashCurrent()
            if tabs.count == 1, let initial = tabs.first, initial.file.url == nil, initial.file.text.isEmpty, initial.file.suggestedName == nil || initial.automaticallyNamed {
                tabs.removeAll()
            }
            let tab = ReaderTab(file)
            tabs.append(tab)
            selectTab(tabs.count - 1, stash: false, userInitiated: true)
            onDocumentActivated?()
            if window?.isVisible == false { showWindow(nil) }
            if file.isReadOnlyTail {
                let mb = String(format: "%.1f", Double(file.skippedPrefixBytes) / (1024 * 1024))
                updateStatus("已只读打开文件尾部片段（已跳过前 \(mb) MB · 如需修改请“复制为可编辑副本”，导出请用另存为）")
            }
        } catch {
            if onDocumentOpenFailure?(error) != true { showError(error) }
        }
    }
    @objc func duplicateReadOnlyAsEditableCopy(_ sender: Any?) {
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active, tab.file.isReadOnlyTail else { return }
        let anchor = currentSourceOffset()
        let sourceText = tab.file.text
        let baseTitle = tab.file.url?.lastPathComponent ?? tab.file.title
        let nsBase = baseTitle as NSString
        let ext = nsBase.pathExtension
        let stem = ext.isEmpty ? baseTitle : nsBase.deletingPathExtension
        let suffix = ext.isEmpty ? "" : "." + ext
        var candidate = "\(stem)-尾部副本\(suffix)"
        var seq = 2
        while tabs.contains(where: { $0.file.title == candidate }) {
            candidate = "\(stem)-尾部副本\(seq)\(suffix)"
            seq += 1
        }
        let copyFile = TextFile()
        copyFile.suggestedName = candidate
        copyFile.codec = tab.file.codec
        if tab.file.lineEnding != .mixed { copyFile.lineEnding = tab.file.lineEnding }
        copyFile.text = sourceText
        let copyTab = ReaderTab(copyFile)
        copyTab.automaticKind = tab.automaticKind
        copyTab.kind = tab.kind
        copyTab.automaticallyNamed = false
        copyTab.recoverDraft = true
        copyTab.isReading = false
        let clampedAnchor = min(max(0, anchor), sourceText.utf16.count)
        copyTab.sourceAnchor = clampedAnchor
        copyTab.selection = NSRange(location: clampedAnchor, length: 0)
        copyTab.hasWorkspacePosition = true
        stashCurrent()
        tabs.append(copyTab)
        selectTab(tabs.count - 1, stash: false, userInitiated: true)
        writeRecovery()
        updateStatus("已创建可编辑副本“\(candidate)” · 原文件保持不变")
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
        if isEPUBPresented?() == true { onEPUBReadingList?(); return }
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
    func openURLs(_ urls: [URL]) {
        let epubURLs = urls.filter { $0.pathExtension.lowercased() == "epub" }
        let textURLs = urls.filter { $0.pathExtension.lowercased() != "epub" }
        if !epubURLs.isEmpty { onOpenEPUB?(epubURLs) }
        guard !textURLs.isEmpty else { return }
        openURLs(textURLs, fromHome: isHomePresented?() ?? false)
    }
    func openURLs(_ urls: [URL], fromHome: Bool) {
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
                            if self.onDocumentOpenFailure?(error) != true {
                                if case TextFileError.tooLarge = error {
                                    let choice = self.alert("文件超过 50 MB 编辑上限", "“\(url.lastPathComponent)”体积较大。是否以只读保护模式打开文件尾部（最后 8 MB）进行查看？", buttons: ["只读打开尾部 8 MB", "取消"])
                                    if choice == .alertFirstButtonReturn { self.openTailURL(url) }
                                } else {
                                    self.showError(error)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    func stashCurrent() {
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
    func selectTab(_ index: Int, stash: Bool = true, userInitiated: Bool = false) {
        lastFormattingSkips = []
        guard modalDepth == 0 else { return }
        guard tabs.indices.contains(index) else { return }
        formattingGeneration += 1
        clearReplacementScope()
        if stash { stashCurrent() }
        changing = true
        for button in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { button.isHidden = true }
        for (i, tab) in tabs.enumerated() where i != index { tab.releasePresentation() }
        installedPresentation = nil
        preview.textStorage?.setAttributedString(NSAttributedString(string: ""))
        pendingFind = nil
        changing = true; current = index
        guard let tab = active else { changing = false; return }
        if tab.file.isReadOnlyTail { tab.isReading = true; tab.splitPreview = false }
        reading = tab.isReading
        editor.isEditable = !restoringWorkspace && !tab.file.isReadOnlyTail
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
        else if outlineMode { refreshRecent() }
        window?.contentView?.layoutSubtreeIfNeeded()
        if reading || needsDeferredRestore { scrollToSource(anchor); tab.hasWorkspacePosition = false }
        else {
            restoringLocation = true
            scrollDocument(editorScroll, to: tab.scroll)
            restoringLocation = false
        }
        if needsDeferredRestore {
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
    @objc func saveDocument(_ sender: Any?) {
        if isEPUBPresented?() == true { onSaveEPUB?(); return }
        _ = saveCurrent()
    }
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
    @discardableResult func saveCurrent(saveAs: Bool = false, overwrite: Bool = false, chosenDestination: URL? = nil) -> Bool {
        guard let tab = active else { return true }
        stashCurrent()
        var destination: URL? = chosenDestination
        let forcedSaveAs = tab.file.isReadOnlyTail
        if chosenDestination == nil && (saveAs || forcedSaveAs || tab.file.url == nil) {
            let panel = NSSavePanel(); panel.nameFieldStringValue = forcedSaveAs ? ("尾部片段-" + (tab.file.url?.lastPathComponent ?? "日志.log")) : (tab.file.url?.lastPathComponent ?? "未命名.txt")
            panel.canCreateDirectories = true; panel.message = forcedSaveAs ? "导出超大文件尾部片段到新位置（保护原文件不被截断）" : "保存到本机，保留所选编码与换行符"
            if tab.file.url == nil, let name = tab.file.suggestedName { panel.nameFieldStringValue = name }
            if let dir = tab.file.url?.deletingLastPathComponent() { panel.directoryURL = dir }
            guard runDocumentModal({ panel.runModal() }) == .OK, let url = panel.url else { return false }
            destination = url
        }
        do {
            let oldPath = tab.file.url?.path
            try tab.file.save(to: destination, allowOverwrite: overwrite)
            try finalizeSuccessfulSave(tab: tab, oldPath: oldPath)
            return true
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
            do {
                let oldPath = tab.file.url?.path
                try tab.file.save(to: destination, allowOverwrite: overwrite)
                try finalizeSuccessfulSave(tab: tab, oldPath: oldPath)
                return true
            } catch { showError(error); return false }
        } catch { showError(error); return false }
    }
    private func finalizeSuccessfulSave(tab: ReaderTab, oldPath: String?) throws {
        migrateReadingMetadata(tab, oldPath: oldPath)
        if let path = tab.file.url?.path { try readingListStore.refreshIdentityAfterSave(path: path) }
        try recordReadingPosition(explicitSelection: oldPath == nil)
        refreshAutomaticKind(tab)
        if !tab.recoverDraft, let path = tab.file.url?.path { var excluded = excludedDraftPaths; excluded.insert(path); excludedDraftPaths = excluded }
        if let url = tab.file.url { remember(url) }
        tab.savedText = tab.file.text; updateChangeMarks()
        recordLocalHistorySnapshot(for: tab, trigger: "manual")
        refreshTabs(); updateStatus("已保存"); writeRecoveryAndWait()
    }
    @objc func closeCurrent(_ sender: Any?) {
        if isEPUBPresented?() == true { onCloseEPUB?(); return }
        closeTab(current)
    }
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
    func reorderTab(id: UUID, insertion: Int) {
        guard let from = tabs.firstIndex(where: { $0.file.id == id }) else { return }
        stashCurrent(); let selected = active?.file.id
        let tab = tabs.remove(at: from)
        tabs.insert(tab, at: min(tabs.count, max(0, insertion > from ? insertion - 1 : insertion)))
        current = tabs.firstIndex(where: { $0.file.id == selected }) ?? 0
        refreshTabs(); writeRecovery()
    }
    @objc func moveCurrentTabLeft(_ sender: Any?) { if let id = active?.file.id, current > 0 { reorderTab(id: id, insertion: current - 1) } }
    @objc func moveCurrentTabRight(_ sender: Any?) { if let id = active?.file.id, current + 1 < tabs.count { reorderTab(id: id, insertion: current + 2) } }
    @objc func moveContextLeft(_ item: NSMenuItem) { if let i = contextIndex(item), i > 0 { reorderTab(id: tabs[i].file.id, insertion: i - 1) } }
    @objc func moveContextRight(_ item: NSMenuItem) { if let i = contextIndex(item), i + 1 < tabs.count { reorderTab(id: tabs[i].file.id, insertion: i + 2) } }
    @objc func toggleContextRecovery(_ item: NSMenuItem) { if let i = contextIndex(item) { selectTab(i); toggleCurrentDraftRecovery(nil) } }
    @discardableResult func closeTab(_ index: Int) -> Bool {
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { return false }
        guard tabs.indices.contains(index) else { return true }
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
    override func showWindow(_ sender: Any?) {
        if tabs.isEmpty && createsInitialDocument { newDocument(nil) }
        super.showWindow(sender)
    }
    @objc func nextTab(_ sender: Any?) { if !tabs.isEmpty { selectTab((current + 1) % tabs.count, userInitiated: true) } }
    @objc func previousTab(_ sender: Any?) { if !tabs.isEmpty { selectTab((current + tabs.count - 1) % tabs.count, userInitiated: true) } }
    @objc func selectNumberedTab(_ sender: NSMenuItem) {
        if !tabs.isEmpty { selectTab(sender.tag == 8 ? tabs.count - 1 : min(sender.tag, tabs.count - 1), userInitiated: true) }
    }
    func contextIndex(_ item: NSMenuItem) -> Int? { guard let id = item.representedObject as? UUID else { return nil }; return tabs.firstIndex { $0.file.id == id } }
    @objc func closeContextTab(_ item: NSMenuItem) { if let i = contextIndex(item) { closeTab(i) } }
    @objc func closeOtherTabs(_ item: NSMenuItem) {
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { return }
        guard let keep = item.representedObject as? UUID else { return }
        let ids = tabs.map { $0.file.id }.filter { $0 != keep }
        for id in ids.reversed() { if let i = tabs.firstIndex(where: { $0.file.id == id }), !closeTab(i) { return } }
        if let i = tabs.firstIndex(where: { $0.file.id == keep }) { selectTab(i) }
    }
    @objc func closeOtherDocuments(_ sender: Any?) {
        guard let id = active?.file.id else { return }; let item = NSMenuItem(); item.representedObject = id; closeOtherTabs(item)
    }
    @objc func copyContextPath(_ item: NSMenuItem) {
        guard let i = contextIndex(item), let url = tabs[i].file.url else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path, forType: .string)
    }
    @objc func revealContextFile(_ item: NSMenuItem) { if let i = contextIndex(item), let url = tabs[i].file.url { NSWorkspace.shared.activateFileViewerSelecting([url]) } }
    @objc func copyCurrentPath(_ sender: Any?) {
        guard let url = isEPUBPresented?() == true ? onEPUBFileURL?() : active?.file.url else { return }
        NSPasteboard.general.clearContents(); NSPasteboard.general.setString(url.path, forType: .string)
    }
    @objc func revealCurrentFile(_ sender: Any?) {
        if let url = isEPUBPresented?() == true ? onEPUBFileURL?() : active?.file.url { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
    @objc func becameActive() {
        guard !shuttingDown, let tab = active, tab.file.url != nil else { return }
        checkExternalFile(tab)
    }
    @objc func reloadDocument(_ sender: Any?) {
        guard let tab = active, let url = tab.file.url else { return }
        if tab.file.isDirty && alert("重新载入磁盘文件？", "当前尚未保存的修改将被放弃。", buttons: ["取消", "重新载入"]) != .alertSecondButtonReturn { return }
        do {
            let file = tab.file.isReadOnlyTail ? try TextFile.openTail(url) : try TextFile.open(url)
            tabs[current] = ReaderTab(file); selectTab(current, stash: false); writeRecovery()
        } catch { showError(error) }
    }
    func textDidChange(_ notification: Notification) {
        guard !changing, !reading, let tab = active else { return }
        lastFormattingSkips = []
        tab.file.text = editor.string
        tab.contentRevision += 1
        presentationGeneration += 1
        tab.invalidateWordStats()
        if editor.string.utf16.count <= 300_000 {
            let newCount = tab.wordStats(for: editor.string).words
            if let baseline = tab.lastTrackedWordCount, newCount > baseline {
                writingStatsStore.recordWrittenDelta(newCount - baseline)
            }
            tab.lastTrackedWordCount = newCount
        } else {
            tab.lastTrackedWordCount = nil
        }
        applyEditorTabLayout()
        tab.releasePresentation()
        if !tab.splitPreview { installedPresentation = nil; preview.clearCodeBlockOverlays(); preview.textStorage?.setAttributedString(NSAttributedString(string: "")) }
        scheduleSplitRender()
        updateChangeMarks()
        applyFocusParagraphDimming()
        applyTypewriterScrollingIfNeeded()
        if !lineIndexUpdated { ruler.updateLines(editor.string) }
        lineIndexUpdated = false; ruler.needsDisplay = true
        refreshTabs(); updateStatus(); scheduleHighlight(delay: isCursorInPipeLine() ? 0.05 : 0.3); scheduleRecovery(); scheduleSearch(); scheduleSelectionHighlight()
    }
    func textView(_ textView: NSTextView, shouldChangeTextIn affectedCharRange: NSRange, replacementString: String?) -> Bool {
        guard textView === editor else { return false }
        if isActiveReadOnly { return false }
        if !changing, !reading, let replacement = replacementString {
            adjustReplacementScope(forEditIn: affectedCharRange, replacementLength: (replacement as NSString).length)
            ruler.applyEdit(range: affectedCharRange, replacement: replacement)
            lineIndexUpdated = true
        }
        return true
    }
    func textViewDidChangeSelection(_ notification: Notification) {
        guard !changing else { return }
        updateStatus(); scheduleSelectionHighlight()
        applyFocusParagraphDimming()
        applyTypewriterScrollingIfNeeded()
        if writingStatsController?.window?.isVisible == true { refreshWritingStatsPanel() }
        guard !restoringLocation, !restoringWorkspace, notification.object as? NSTextView === displayedTextView,
              let tab = active else { return }
        let offset = min(displayedTextView.selectedRange().location, displayedTextView.string.utf16.count)
        tab.sourceAnchor = reading ? (tab.rendered?.sourceRange(forDisplayOffset: offset).location ?? offset) : offset
        updateReadingListProgress()
        scheduleRecovery()
    }
    @objc func scrolled(_ notification: Notification) {
        ruler.needsDisplay = true
        if reading || active?.splitPreview == true { preview.updateCodeBlockOverlays() }
        if !reading { scheduleVisibleHighlightForLargeDocument() }
        guard !changing, !restoringLocation, !restoringWorkspace, liveResizeAnchor == nil else { return }
        if !reading, active?.splitPreview == true, !syncingSplitScroll {
            syncSplitScroll(originClip: notification.object as? NSView)
            preview.updateCodeBlockOverlays()
        }
        active?.sourceAnchor = currentSourceOffset()
        if reading { updateStatus(); highlightOutline() }
        else if outlineMode { highlightOutline() }
        updateReadingListProgress(); scheduleRecovery()
    }
    private func syncSplitScroll(originClip: NSView?) {
        guard let tab = active, let rendered = tab.rendered else { return }
        syncingSplitScroll = true
        defer { syncingSplitScroll = false }
        if originClip === editorScroll.contentView {
            let sourceOffset = visibleOffset(in: editor)
            let displayOffset = min(rendered.displayRange(forSourceOffset: sourceOffset).location, preview.string.utf16.count)
            scrollPaneWithoutSelection(preview, scroll: previewScroll, toCharacterOffset: displayOffset)
        } else if originClip === previewScroll.contentView {
            let displayOffset = visibleOffset(in: preview)
            let sourceOffset = min(rendered.sourceRange(forDisplayOffset: displayOffset).location, editor.string.utf16.count)
            scrollPaneWithoutSelection(editor, scroll: editorScroll, toCharacterOffset: sourceOffset)
        }
    }
    private func scrollPaneWithoutSelection(_ view: NSTextView, scroll: NSScrollView, toCharacterOffset location: Int) {
        guard let lm = view.layoutManager, !view.string.isEmpty else { return }
        let clamped = max(0, min(location, view.string.utf16.count))
        lm.ensureLayout(forCharacterRange: NSRange(location: clamped, length: 0))
        let y: CGFloat
        if clamped == view.string.utf16.count {
            if !lm.extraLineFragmentRect.isEmpty { y = lm.extraLineFragmentRect.minY }
            else if clamped > 0 { y = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: clamped - 1), effectiveRange: nil).minY }
            else { y = 0 }
        } else {
            let glyph = lm.glyphIndexForCharacter(at: clamped)
            y = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        scrollDocument(scroll, to: NSPoint(x: 0, y: max(0, y + view.textContainerOrigin.y - 6)))
    }
    func sourceLine(at offset: Int) -> Int {
        var low = 0, high = ruler.starts.count
        while low < high {
            let middle = (low + high) / 2
            if ruler.starts[middle] <= offset { low = middle + 1 } else { high = middle }
        }
        return max(1, low)
    }
    func cancelFind() { if searchVisible { hideFind() } else if focused { toggleFocus(nil) } }
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)), !textView.hasMarkedText() { cancelFind(); return true }
        return false
    }
    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.cancelOperation(_:)), !textView.hasMarkedText() { cancelFind(); return true }
        return false
    }
    func updateStatus(_ message: String? = nil) {
        updateMarkdownWritingState()
        guard let tab = active else { return }
        let file = tab.file
        let rawText = reading ? file.text : editor.string
        let text = editor.string as NSString
        let selected = editor.selectedRange()
        let location = min(selected.location, text.length)
        var low = 0, high = ruler.starts.count
        while low < high { let mid = (low + high) / 2; if ruler.starts[mid] <= location { low = mid + 1 } else { high = mid } }
        let line = max(1, low)
        let column = location - ruler.starts[max(0, min(line - 1, ruler.starts.count - 1))] + 1
        let stats = tab.wordStats(for: rawText)
        let wordsLabel = stats.approxLarge ? "约 \(stats.words / 1000)k 字" : "\(stats.words) 字"
        if reading {
            let view = preview
            let maximum = max(1, view.bounds.height - previewScroll.contentSize.height)
            let progress = min(100, max(0, Int(previewScroll.contentView.bounds.origin.y / maximum * 100)))
            let timePart = stats.words > 0 ? " · 约 \(stats.estimatedMinutes) 分钟" : ""
            statusRight.stringValue = "阅读 · \(progress)% · \(wordsLabel)\(timePart)"
        } else {
            let selPart: String
            if selected.length > 0 && NSMaxRange(selected) <= text.length {
                let selWords = WritingStatsCalculator.wordCount(of: text.substring(with: selected))
                selPart = selWords > 0 ? "已选 \(selWords) 字 · " : "已选 \(selected.length) · "
            } else {
                selPart = ""
            }
            let todayPart = tab.kind == .plain ? " · 今日 \(writingStatsStore.todayWords())/\(writingStatsStore.dailyGoal)" : ""
            statusRight.stringValue = "\(selPart)行 \(line)，列 \(column) · \(wordsLabel)\(todayPart)"
        }
        let statePrefix = file.isReadOnlyTail ? "只读尾部" : (file.isDirty ? "未保存" : "已保存")
        statusLeft.stringValue = message ?? "\(statePrefix) · \(formattedStatusPath(for: file.url))"
        statusLeft.toolTip = file.url?.path ?? "新建本机文本"
        formatButton.isEnabled = active != nil && !restoringWorkspace && !reading
    }
    func isCursorInPipeLine() -> Bool {
        guard canEditTable, editor.string.contains("|") else { return false }
        let ns = editor.string as NSString
        let loc = min(editor.selectedRange().location, ns.length)
        let line = ns.substring(with: ns.lineRange(for: NSRange(location: loc, length: 0)))
        return line.contains("|") || editor.activeEditorTable(at: loc) != nil
    }
    func applyHighlightNow() {
        guard !reading, let tab = active, let storage = editor.textStorage, !editor.hasMarkedText() else { return }
        changing = true
        if storage.length <= 200_000 {
            let font = editorFont()
            TextFeatures.highlight(storage, kind: tab.kind, palette: theme.palette, font: font, autoHeadingStyling: autoHeadingStyling)
            if tab.kind == .markdown {
                let tables = TextFeatures.applyEditorTables(to: storage, kind: tab.kind, palette: theme.palette, font: font)
                editor.updateTableVisuals(tables, theme: theme)
            } else {
                editor.clearTableVisuals()
            }
            if let diagnostic = TextFeatures.diagnostic(tab.file.text, kind: tab.kind) { updateStatus(diagnostic) }
            editor.typingAttributes = [.font: font, .foregroundColor: theme.text]
            applyEditorTabLayout()
        } else {
            editor.clearTableVisuals()
            changing = false
            applyLargeDocumentVisibleHighlight()
            changing = true
        }
        changing = false
        paintSearchMatches()
        applyFocusParagraphDimming()
        editor.updateTableActionBar()
    }
    func scheduleHighlight(delay: TimeInterval = 0.3, immediate: Bool = false) {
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
        if isEPUBPresented?() == true { onEPUBToggleTheme?(); return }
        followSystemAppearance = false; dark.toggle()
        preferenceDefaults.set(false, forKey: "followSystemAppearance"); preferenceDefaults.set(dark, forKey: "dark"); applyTheme()
    }
    func switchReaderTheme(_ id: ReaderThemeID) {
        themeID = id
        preferenceDefaults.set(id.rawValue, forKey: "readerThemeID")
        preferenceDefaults.set(id == .coffee ? "WarmPaper" : dark ? "Dark" : "Light", forKey: "readerTheme")
        applyTheme()
        updateStatus("已切换至主题：\(id.label)")
    }
    @objc func toggleSidebar(_ sender: Any?) {
        userToggledSidebarExplicitly = true
        setSidebarVisible(!showingSidebar)
    }
    func setSidebarVisible(_ visible: Bool) {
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
    func setNavigationVisible(_ visible: Bool) {
        if !visible { returnFocusFromHiddenRegion(navigation) }
        ReaderDefaults.setNavigationVisible(visible, in: preferenceDefaults)
    }
    @objc func navigationVisibilityChanged() {
        let anchor = currentSourceOffset()
        if !showingNavigation { returnFocusFromHiddenRegion(navigation) }
        updateModeControls()
        if reading { updateReadingWidth(); scrollToSource(anchor) } else { updateWrap() }
    }
    func returnFocusFromHiddenRegion(_ region: NSView) {
        guard let responder = window?.firstResponder as? NSView, responder.isDescendant(of: region) else { return }
        window?.makeFirstResponder(displayedTextView)
    }
    func updateNavigationLayout() {
        let visible = !focused && showingNavigation
        navigation.isHidden = !visible
        // In the document reader/editor window, keep navigation as a slim icon rail
        // so reading and writing preserve maximum horizontal canvas width.
        navigationWidth.constant = visible ? 60 : 0
        navigation.update(currentTitle: active?.file.title, selected: "document", compact: true)
        navigationToggleButton.isEnabled = !focused
        navigationToggleButton.setAccessibilityLabel(showingNavigation ? "收起页面导航" : "显示页面导航")
        navigationToggleButton.toolTip = focused ? "退出专注后可显示页面导航" : (showingNavigation ? "收起页面导航" : "显示页面导航")
    }
    @objc func toggleFocus(_ sender: Any?) {
        let anchor = currentSourceOffset()
        focused.toggle()
        updateModeControls()
        applyFocusParagraphDimming()
        updateReadingWidth()
        scrollToSource(anchor)
    }
    func updateModeControls() {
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
        let readOnlyTail = isActiveReadOnly
        if readOnlyTail {
            reading = true
            active?.isReading = true
            active?.splitPreview = false
            replacementVisible = false
        }
        editor.isEditable = !restoringWorkspace && !readOnlyTail
        focusButton.isHidden = !focused; saveButton.isHidden = reading || readOnlyTail
        readButton.isHidden = readOnlyTail; readButton.isEnabled = !readOnlyTail
        duplicateCopyButton.isHidden = !readOnlyTail
        saveButton.isEmphasized = !reading
        // De-emphasize the "编辑原文" button in Markdown reading mode so the
        // read-only reading experience stays calm and uncluttered.
        let isMarkdownReading = reading && active?.kind == .markdown
        readButton.isEmphasized = reading && !isMarkdownReading
        duplicateCopyButton.isEmphasized = true; formatButton.isEmphasized = false
        [saveButton!, readButton!, duplicateCopyButton!, formatButton!].forEach { style($0) }
        titleLabel.stringValue = active?.file.title ?? "轻阅"
        titleLabel.lineBreakMode = .byTruncatingMiddle
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        subtitle.stringValue = readOnlyTail ? "只读尾部片段" : (reading ? "正在阅读" : "编辑原文")
        focusButton.title = focused ? "退出专注" : "专注"
        toolbarOptions.menu?.items.first(where: { $0.action == #selector(toggleFocus(_:)) })?.title = focused ? "退出专注" : "专注阅读"
        readButton.title = reading ? "编辑原文" : "返回预览"
        let kind = active?.kind
        let md = kind == .markdown, json = kind == .json || kind == .jsonc
        splitButton.isHidden = !md || reading; splitButton.title = active?.splitPreview == true ? "关闭分屏" : "分屏编辑"
        structureButton.isHidden = !json
        toolbarCopyButton.isHidden = true
        toolbarOptions.isHidden = false
        markdownEditOptions.isHidden = !md || reading
        markdownEditOptions.menu?.items.first?.title = "Markdown 编辑 ▾"
        markdownEditOptions.setAccessibilityLabel("Markdown 编辑")
        markdownEditOptions.menu?.items.last?.isHidden = !md
        presentationHint.isHidden = true
        markdownStateBadge.isHidden = !md || reading; markdownWritingHint.isHidden = true
        updateMarkdownWritingState()
        returnPositionButton.isEnabled = active?.navigation.isEmpty == false
        navigation.update(currentTitle: active?.file.title, selected: "document", compact: true)
        formatButton.isHidden = reading
        formatToolbarGroup.isHidden = reading
        formatButton.isEnabled = active != nil && !restoringWorkspace && !reading
        formatOptionsMenu.isEnabled = formatButton.isEnabled
        updateFormattingControl()
        presentationHint.stringValue = md ? (reading ? "Markdown 预览 · 需要修改时点击编辑原文" : active?.splitPreview == true ? "左侧编辑 · 右侧预览" : "Markdown 原文 · 可开启分屏编辑") : ""
        kindPopup.isHidden = reading; codecPopup.isHidden = reading; endingPopup.isHidden = reading; statusLeft.isHidden = false
        replaceBar.isHidden = !replacementVisible
        replaceInSelectionCheck.isHidden = reading || readOnlyTail
        editorScroll.isHidden = reading; previewScroll.isHidden = !reading && active?.splitPreview != true
        ruler.isHidden = reading || !showLineNumbers; rulerWidth.constant = reading || !showLineNumbers ? 0 : 48
        window?.contentView?.layoutSubtreeIfNeeded(); updateContextToolbar()
        layoutDocumentPanes(); updateSidebarTabs()
    }
    func updateMarkdownWritingState() {
        guard active?.kind == .markdown, !reading else { return }
        let selected = editor.selectedRange()
        if let item = MarkdownListEditing.item(in: editor.string, at: selected.location) {
            markdownStateBadge.stringValue = "  \(item.task ? "任务列表" : item.ordered ? "有序列表" : "无序列表") · 第 \(item.level + 1) 层 · 选区 \(selected.length)  "
        } else {
            markdownStateBadge.stringValue = "  Markdown 正文 · 选区 \(selected.length)  "
        }
    }
    func updateContextToolbar() {
        let width = max(100, canvas.bounds.width - 24)
        updateFormattingControl()
        let height = tools.arrange(width: width)
        if abs(toolsHeight.constant - (height + 16)) > 0.5 { toolsHeight.constant = height + 16 }
    }
    func updateSidebarTabs() {
        sidebarSelector.selectItem(at: outlineMode ? 0 : 1)
        clearRecentButton.isHidden = outlineMode
        for (button, selected) in [(sidebarRecentButton, !outlineMode), (sidebarOutlineButton, outlineMode)] {
            guard let button = button else { continue }; button.fill = selected ? theme.panel : theme.window; button.ink = selected ? theme.text : theme.muted
            button.borderColor = .clear; button.bottomAccent = selected ? theme.accent : .clear; button.hoverFill = theme.hover
        }
    }
    @objc func sidebarSelectionChanged(_ sender: NSPopUpButton) { setSidebarOutline(sender.indexOfSelectedItem == 0) }
    func setSidebarOutline(_ value: Bool) { outlineMode = value; preferenceDefaults.set(value, forKey: "documentSidebarOutline"); refreshRecent() }
    @objc func toggleWrap(_ sender: Any?) { wrapping.toggle(); preferenceDefaults.set(wrapping, forKey: "wrapping"); wrapButton.title = wrapping ? "自动换行 ✓" : "自动换行"; updateWrap() }
    func updateWrap() {
        updateEditorWritingLayout()
        let sideInset = editor.textContainerInset.width * 2
        editorScroll.hasHorizontalScroller = !wrapping && !reading
        editor.isHorizontallyResizable = !wrapping
        editor.autoresizingMask = wrapping ? [.width] : []
        editor.textContainer?.widthTracksTextView = wrapping
        editor.textContainer?.containerSize = NSSize(width: wrapping ? max(100, editorScroll.contentSize.width - sideInset) : 1_000_000, height: CGFloat.greatestFiniteMagnitude)
        if wrapping { editor.setFrameSize(NSSize(width: editorScroll.contentSize.width, height: max(editorScroll.contentSize.height, editor.frame.height))) }
        ruler.needsDisplay = true
    }
    func changeFont(_ delta: CGFloat) {
        if isEPUBPresented?() == true { onEPUBAdjustFont?(Double(delta)); return }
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
    @objc func toggleInvisibles(_ sender: Any?) {
        showInvisibles.toggle()
        preferenceDefaults.set(showInvisibles, forKey: "showInvisibles")
        editor.showsInvisibleCharacters = showInvisibles
        updateStatus(showInvisibles ? "已显示编辑态空白符（空格· / 全角□ / Tab→ / 硬换行↵）" : "已隐藏空白符")
    }
    private func applyLineEdit(_ edit: TextEditResult?, actionName: String) {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, !editor.hasMarkedText() else { return }
        guard let edit else { return }
        if editor.applyExternalEdit(edit) {
            active?.undo.setActionName(actionName)
            editor.scrollRangeToVisible(edit.selection)
            scheduleSplitRender(); scheduleHighlight()
        }
    }
    @objc func moveLinesUp(_ sender: Any?) {
        applyLineEdit(TextEditing.moveLines(text: editor.string, selection: editor.selectedRange(), direction: .up), actionName: "上移行")
    }
    @objc func moveLinesDown(_ sender: Any?) {
        applyLineEdit(TextEditing.moveLines(text: editor.string, selection: editor.selectedRange(), direction: .down), actionName: "下移行")
    }
    @objc func duplicateLines(_ sender: Any?) {
        applyLineEdit(TextEditing.duplicateLines(text: editor.string, selection: editor.selectedRange()), actionName: "复制行")
    }
    @objc func deleteLines(_ sender: Any?) {
        applyLineEdit(TextEditing.deleteLines(text: editor.string, selection: editor.selectedRange()), actionName: "删除行")
    }
    @objc func changeReadingWidth(_ sender: NSMenuItem) {
        if isEPUBPresented?() == true { onEPUBSetWidth?(Double(sender.tag == 5000 ? 1_000_000 : sender.tag)); return }
        let anchor = currentSourceOffset(); readingWidth = CGFloat(sender.tag == 5000 ? 1_000_000 : sender.tag)
        preferenceDefaults.set(Double(readingWidth), forKey: "readingWidth"); updateReadingWidth(); scrollToSource(anchor)
    }

    var preferencesState: ReaderPreferencesState {
        let base = ReadingTypography.base(in: preferenceDefaults)
        return ReaderPreferencesState(themeID: themeID, dark: dark, followSystem: followSystemAppearance,
                               showLineNumbers: showLineNumbers, wrapping: wrapping, fontSize: fontSize,
                               readingFontName: base.fontName, readingLineSpacing: base.lineSpacing,
                               readingParagraphSpacing: base.paragraphSpacing, readingWidth: base.width,
                               iconTheme: AppIconTheme.parse(preferenceDefaults.string(forKey: "iconTheme")),
                               readingRhythm: ReadingRhythm.stored(in: preferenceDefaults),
                               txtFontName: txtFontName, writingWidth: writingWidth,
                               highlightCurrentLine: highlightCurrentLine,
                               focusDimInactiveParagraphs: focusDimInactiveParagraphs,
                               typewriterScrolling: typewriterScrolling,
                               autoHeadingStyling: autoHeadingStyling,
                               showInsertionCursor: showInsertionCursor,
                               webSearchConfig: webSearchConfig)
    }

    func applyPreferences(_ state: ReaderPreferencesState) {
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
        txtFontName = ["PingFang SC", "Songti SC", "LXGW WenKai", "monospaced"].contains(state.txtFontName) ? state.txtFontName : "PingFang SC"
        writingWidth = [600, 720, 860, 1_000_000].contains(where: { abs($0 - state.writingWidth) < 0.5 }) ? state.writingWidth : 720
        highlightCurrentLine = state.highlightCurrentLine
        focusDimInactiveParagraphs = state.focusDimInactiveParagraphs
        typewriterScrolling = state.typewriterScrolling
        autoHeadingStyling = state.autoHeadingStyling
        showInsertionCursor = state.showInsertionCursor
        webSearchConfig = state.webSearchConfig.normalized()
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
        defaults.set(txtFontName, forKey: "txtFontName")
        defaults.set(Double(writingWidth), forKey: "writingWidth")
        defaults.set(highlightCurrentLine, forKey: "highlightCurrentLine")
        defaults.set(focusDimInactiveParagraphs, forKey: "focusDimInactiveParagraphs")
        defaults.set(typewriterScrolling, forKey: "typewriterScrolling")
        defaults.set(autoHeadingStyling, forKey: "autoHeadingStyling")
        defaults.set(showInsertionCursor, forKey: "showInsertionCursor")
        WebSearchSettings.save(webSearchConfig, to: defaults)
        editor.showsInsertionCursor = showInsertionCursor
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
        updateStatus()
    }

    @objc func showPreferences(_ sender: Any?) {
        if isEPUBPresented?() == true { onEPUBPreferences?(); return }
        showPreferences(section: nil)
    }

    func showPreferences(section: Int?) {
        if preferencesController == nil {
            preferencesController = PreferencesWindowController(state: preferencesState)
        }
        preferencesController?.onChange = { [weak self] state in self?.applyPreferences(state) }
        preferencesController?.update(state: preferencesState)
        if let section { preferencesController?.selectSection(section) }
        onHomeStateChange?()
        preferencesController?.present(relativeTo: window)
    }
    @objc func toggleReading(_ sender: Any?) {
        guard let tab = active else { return }
        guard !tab.file.isReadOnlyTail else {
            updateStatus("只读尾部片段不支持直接编辑 · 请使用“复制为可编辑副本”或另存为导出")
            return
        }
        let sourceView = displayedTextView
        let sourceScroll = reading ? previewScroll : editorScroll
        let sourceSelection = sourceView.selectedRange()
        let anchor = currentSourceOffset()
        let plainIdentical: Bool = {
            guard tab.kind == .plain else { return false }
            if reading {
                return (tab.rendered?.identityMapping ?? true) && preview.string.utf8.elementsEqual(tab.file.text.utf8)
            }
            return true
        }()
        let viewportAnchor = plainIdentical ? viewportReferenceOffset(in: sourceView, selection: sourceSelection) : anchor
        let preservedRelativeY = plainIdentical ? relativeViewportY(for: viewportAnchor, in: sourceView, scroll: sourceScroll) : nil
        pendingFind = nil
        formattingGeneration += 1
        clearReplacementScope()
        stashCurrent(); reading.toggle(); tab.isReading = reading; tab.sourceAnchor = anchor
        updateModeControls()
        if reading || active?.splitPreview == true {
            if reading { editor.clearTableVisuals() }
            renderReading()
        } else {
            presentationGeneration += 1
            tab.releasePresentation(); installedPresentation = nil; preview.textStorage?.setAttributedString(NSAttributedString(string: "")); editor.font = editorFont(); applyEditorTabLayout(); updateWrap(); scheduleHighlight(immediate: true)
            if outlineMode { refreshRecent() }
        }
        if plainIdentical {
            let targetView = displayedTextView
            let targetScroll = reading ? previewScroll : editorScroll
            let maxLen = targetView.string.utf16.count
            let loc = min(max(0, sourceSelection.location), maxLen)
            let len = min(max(0, sourceSelection.length), max(0, maxLen - loc))
            let preservedSelection = NSRange(location: loc, length: len)
            restoreViewportAndSelection(in: targetView, scroll: targetScroll,
                                        anchorOffset: min(max(0, viewportAnchor), maxLen),
                                        relativeY: preservedRelativeY,
                                        selection: preservedSelection)
            tab.sourceAnchor = loc
            tab.selection = preservedSelection
        } else {
            scrollToSource(anchor)
        }
        scheduleSearch(); scheduleSelectionHighlight()
        window?.makeFirstResponder(reading ? preview : editor); updateStatus()
    }
    private func viewportReferenceOffset(in view: NSTextView, selection: NSRange) -> Int {
        guard let lm = view.layoutManager, let tc = view.textContainer, !view.string.isEmpty else { return 0 }
        let rect = view.visibleRect.offsetBy(dx: -view.textContainerOrigin.x, dy: -view.textContainerOrigin.y)
        let glyphs = lm.glyphRange(forBoundingRect: rect, in: tc)
        let visible = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        if selection.location >= visible.location && selection.location <= NSMaxRange(visible) {
            return selection.location
        }
        let top = NSPoint(x: 2, y: max(0, rect.minY + 5))
        return min(lm.characterIndex(for: top, in: tc, fractionOfDistanceBetweenInsertionPoints: nil), view.string.utf16.count)
    }
    private func relativeViewportY(for offset: Int, in view: NSTextView, scroll: NSScrollView) -> CGFloat? {
        guard let lm = view.layoutManager else { return nil }
        let length = view.string.utf16.count
        let clamped = min(max(0, offset), length)
        lm.ensureLayout(forCharacterRange: NSRange(location: clamped, length: 0))
        let lineY: CGFloat
        if clamped == length {
            if !lm.extraLineFragmentRect.isEmpty { lineY = lm.extraLineFragmentRect.minY }
            else if clamped > 0 { lineY = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: clamped - 1), effectiveRange: nil).minY }
            else { lineY = 0 }
        } else {
            let glyph = lm.glyphIndexForCharacter(at: clamped)
            lineY = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        let relative = lineY + view.textContainerOrigin.y - scroll.contentView.bounds.minY
        return min(max(0, relative), max(0, scroll.contentSize.height))
    }
    private func restoreViewportAndSelection(in view: NSTextView, scroll: NSScrollView,
                                             anchorOffset: Int, relativeY: CGFloat?, selection: NSRange) {
        guard let lm = view.layoutManager else {
            view.setSelectedRange(selection)
            return
        }
        restoringLocation = true
        defer { restoringLocation = false }
        let length = view.string.utf16.count
        let clampedAnchor = min(max(0, anchorOffset), length)
        lm.ensureLayout(forCharacterRange: NSRange(location: clampedAnchor, length: 0))
        if selection.length > 0 {
            lm.ensureLayout(forCharacterRange: selection)
        }
        let y: CGFloat
        if clampedAnchor == length {
            if !lm.extraLineFragmentRect.isEmpty { y = lm.extraLineFragmentRect.minY }
            else if clampedAnchor > 0 { y = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: clampedAnchor - 1), effectiveRange: nil).minY }
            else { y = 0 }
        } else {
            let glyph = lm.glyphIndexForCharacter(at: clampedAnchor)
            y = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        }
        let targetOriginY = max(0, y + view.textContainerOrigin.y - (relativeY ?? 6))
        scrollDocument(scroll, to: NSPoint(x: 0, y: targetOriginY))
        view.setSelectedRange(selection)
    }
    @objc func editSelectionFromPreview(_ sender: Any?) {
        guard reading, !isActiveReadOnly else { return }
        toggleReading(nil)
    }
    @objc func editAtContextOffsetFromPreview(_ sender: Any?) {
        guard reading, !isActiveReadOnly else { return }
        let clamped = min(max(0, contextualOffset), preview.string.utf16.count)
        preview.setSelectedRange(NSRange(location: clamped, length: 0))
        toggleReading(nil)
    }
    var displayedTextView: NSTextView { reading ? preview : editor }
    func visibleOffset(in view: NSTextView) -> Int {
        guard let lm = view.layoutManager, let tc = view.textContainer, !view.string.isEmpty else { return 0 }
        let rect = view.visibleRect.offsetBy(dx: -view.textContainerOrigin.x, dy: -view.textContainerOrigin.y)
        let glyphs = lm.glyphRange(forBoundingRect: rect, in: tc)
        let visible = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let selected = view.selectedRange()
        if selected.location >= visible.location && selected.location <= NSMaxRange(visible) { return selected.location }
        let top = NSPoint(x: 2, y: max(0, rect.minY + 5))
        return min(lm.characterIndex(for: top, in: tc, fractionOfDistanceBetweenInsertionPoints: nil), view.string.utf16.count)
    }
    func currentSourceOffset() -> Int {
        let offset = visibleOffset(in: displayedTextView)
        return reading ? (active?.rendered?.sourceRange(forDisplayOffset: offset).location ?? offset) : offset
    }
    func scrollDocument(_ scroll: NSScrollView, to point: NSPoint) {
        let clip = scroll.contentView
        var proposed = clip.bounds
        proposed.origin = point
        clip.scroll(to: clip.constrainBoundsRect(proposed).origin)
        scroll.reflectScrolledClipView(clip)
    }
    func scrollToSource(_ offset: Int) {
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
    static func effectiveReadingWidth(in text: NSAttributedString?, baseWidth: CGFloat, available: CGFloat, fontSize: CGFloat, isLiteral: Bool, isCSV: Bool) -> CGFloat {
        guard !isLiteral else { return max(100, available) }
        let base = isCSV ? max(baseWidth, 940) : baseWidth
        guard let text, text.length > 0, available > base + 48 else { return base }
        let scale = min(30, max(10, fontSize)) / 16.0
        var desired = base
        text.enumerateAttribute(TextFeatures.desiredTableWidthAttribute, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let rawWidth = (value as? NSNumber)?.doubleValue, rawWidth > 0 else { return }
            let columns = (text.attribute(TextFeatures.tableColumnCountAttribute, at: range.location, effectiveRange: nil) as? NSNumber)?.intValue ?? 0
            guard columns >= 4 else { return }
            let tableDesired = CGFloat(rawWidth) * scale
            guard tableDesired > base else { return }
            if columns >= 5 || available >= 1200 {
                desired = max(desired, tableDesired)
            }
        }
        guard desired > base else { return base }
        return min(max(base, available - 64), desired)
    }

    func updateReadingWidth() {
        guard reading || active?.splitPreview == true else { return }
        let available = max(100, previewScroll.contentSize.width)
        let literal = active?.kind == .plain
        let isCSV = active?.kind == .csv
        let effective = Self.effectiveReadingWidth(
            in: preview.textStorage,
            baseWidth: readingWidth,
            available: available,
            fontSize: literal ? fontSize : fontSize + 1,
            isLiteral: literal,
            isCSV: isCSV
        )
        let width = literal ? max(100, available - editor.textContainerInset.width * 2)
            : min(max(100, available - 48), effective)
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
        if navigationWidth != nil { updateNavigationLayout() }
        if sidebarWidth != nil { sidebarWidth.constant = min(max(180, CGFloat(preferenceDefaults.object(forKey: "documentSidebarWidth") as? Double ?? 196)), min(340, max(180, root.bounds.width - navigationWidth.constant - 420))) }
        if toolsHeight != nil { updateContextToolbar() }
        layoutDocumentPanes()
        guard reading, let anchor = liveResizeAnchor ?? active?.sourceAnchor else { updateWrap(); editor.updateTableActionBar(); editor.needsDisplay = true; return }
        updateReadingWidth(); scrollToSource(anchor)
    }
    func windowDidMove(_ notification: Notification) { saveIsolatedWindowFrame() }
    func saveIsolatedWindowFrame() {
        guard isolatesWindowPreferences, let window else { return }
        preferenceDefaults.set(window.frameDescriptor, forKey: ReaderDefaults.frameKey)
    }
    func renderReading() {
        guard let tab = active else { return }
        presentationGeneration += 1
        let gen = presentationGeneration
        let capturedRevision = tab.contentRevision
        let anchor = tab.sourceAnchor
        let key = "\(tab.kind.rawValue)|\(capturedRevision)|\(autoHeadingStyling)|\(fontSize)|\(readingFontName)|\(txtFontName)|\(readingLineSpacing)|\(readingParagraphSpacing)|\(themeID.rawValue)|\(dark)|\(tab.file.url?.path ?? "")"
        if tab.renderKey != key || tab.rendered == nil {
            tab.mediaGeneration += 1; tab.mediaTask?.cancel(); tab.mediaTask = nil; tab.mediaNotices = []
            // For large Markdown documents (>24k UTF-16 units) with no cached presentation,
            // build off the main thread with a skeleton placeholder so first open stays responsive.
            let shouldBuildAsync = tab.kind == .markdown && tab.file.text.utf16.count > 24_000 && !tab.splitPreview
            if shouldBuildAsync {
                let skeleton = NSMutableAttributedString(
                    string: "\(tab.file.title)\n\n正在排版文档与图表…\n",
                    attributes: [.font: NSFont.systemFont(ofSize: fontSize + 1), .foregroundColor: theme.muted]
                )
                let wasChanging = changing; changing = true
                preview.clearCodeBlockOverlays()
                preview.textStorage?.setAttributedString(skeleton)
                installedPresentation = nil
                updateReadingWidth()
                changing = wasChanging

                let sourceText = tab.file.text
                let kind = tab.kind
                let palette = theme.palette
                let renderFontSize = fontSize + 1
                let bodyFont = readingFontName
                let lineSp = readingLineSpacing
                let paraSp = readingParagraphSpacing
                let isDarkMode = dark
                let baseFontSize = fontSize
                let mutedColor = theme.muted
                renderQueue.async { [weak self, weak tab] in
                    var built = ReadingDocument.build(text: sourceText, kind: kind, palette: palette, fontSize: renderFontSize, readingFontName: bodyFont, lineSpacing: lineSp, paragraphSpacing: paraSp)
                    let diagrams = ReaderWindow.renderDiagramsInto(built.attributedText, source: sourceText, fontSize: baseFontSize, dark: isDarkMode, lineSpacing: lineSp, paragraphSpacing: paraSp, mutedColor: mutedColor)
                    built = built.replacingPresentation(diagrams.attributed)
                    DispatchQueue.main.async {
                        guard let self, let tab,
                              self.presentationGeneration == gen,
                              self.active === tab,
                              (self.reading || tab.splitPreview),
                              tab.contentRevision == capturedRevision,
                              tab.file.text == sourceText else { return }
                        tab.rendered = built
                        tab.renderKey = key
                        tab.mediaNotices.append(contentsOf: diagrams.notices)
                        self.finishInstallingReadingPresentation(tab: tab, key: key, anchor: anchor)
                    }
                }
                return
            }
            let plainPreviewFont: NSFont? = tab.kind == .plain ? resolvedTXTFont(size: fontSize) : nil
            let plainLineHeight: CGFloat = (tab.kind == .plain && txtFontName != "monospaced") ? 1.75 : 0
            tab.rendered = ReadingDocument.build(text: tab.file.text, kind: tab.kind, palette: theme.palette, fontSize: tab.kind == .plain ? fontSize : fontSize + 1, readingFontName: readingFontName, lineSpacing: readingLineSpacing, paragraphSpacing: readingParagraphSpacing, plainFont: plainPreviewFont, plainLineHeightMultiple: plainLineHeight, autoHeadingStyling: autoHeadingStyling)
            tab.renderKey = key
            if tab.kind == .markdown, let document = tab.rendered {
                let diagrams = addSequenceDiagrams(document.attributedText, source: tab.file.text)
                tab.rendered = document.replacingPresentation(diagrams)
            }
        }
        finishInstallingReadingPresentation(tab: tab, key: key, anchor: anchor)
    }

    private func finishInstallingReadingPresentation(tab: ReaderTab, key: String, anchor: Int) {
        guard let document = tab.rendered else { return }
        let presentationChanged = installedPresentation !== document.attributedText
        if presentationChanged {
            let wasChanging = changing; changing = true
            preview.clearCodeBlockOverlays()
            preview.textStorage?.setAttributedString(document.attributedText); installedPresentation = document.attributedText
            updateReadingWidth()
            if reading { scrollToSource(anchor) }
            changing = wasChanging
        } else { updateReadingWidth() }
        preview.updateCodeBlockOverlays()
        paintSearchMatches()
        if tab.kind == .markdown, tab.mediaTask == nil {
            tab.mediaGeneration += 1; let mediaGeneration = tab.mediaGeneration
            let available = max(100, previewScroll.contentSize.width)
            let effective = Self.effectiveReadingWidth(
                in: document.attributedText,
                baseWidth: readingWidth,
                available: available,
                fontSize: fontSize + 1,
                isLiteral: false,
                isCSV: false
            )
            tab.mediaTask = ReadingMediaLoader.load(document: document.attributedText, baseURL: tab.file.url, maxWidth: min(effective, max(100, available - 48))) { [weak self, weak tab] text, notices in
                guard let self = self, let tab = tab, tab.renderKey == key, tab.mediaGeneration == mediaGeneration, self.tabs.contains(where: { $0 === tab }) else { return }
                tab.mediaNotices = Array(Set(tab.mediaNotices + notices)).sorted()
                tab.rendered = document.replacingPresentation(text)
                if self.active === tab, tab.renderKey == key {
                    let position = self.currentSourceOffset()
                    let wasChanging = self.changing; self.changing = true
                    self.preview.clearCodeBlockOverlays()
                    self.preview.textStorage?.setAttributedString(text); self.updateReadingWidth()
                    self.installedPresentation = tab.rendered?.attributedText
                    if self.reading { self.scrollToSource(position) }
                    self.preview.updateCodeBlockOverlays()
                    self.changing = wasChanging; self.scheduleSearch()
                    if !tab.mediaNotices.isEmpty { self.updateStatus(tab.mediaNotices.joined(separator: "；")) }
                }
            }
        }
        // Smart outline visibility: auto-hide outline sidebar when Markdown has fewer than 3 headings
        // (unless the user explicitly toggled the sidebar in this session).
        if tab.kind == .markdown && reading && outlineMode && showingSidebar && !userToggledSidebarExplicitly && document.headings.count < 3 {
            showingSidebar = false
            updateModeControls()
            updateReadingWidth()
        }
        if outlineMode { refreshRecent() }
        if presentationChanged { scheduleSearch() }
    }
    func refreshAutomaticKind(_ tab: ReaderTab) {
        tab.updateKindAfterPathChange()
        kindPopup.selectItem(at: tab.automaticKind ? 0 : (TextKind.allCases.firstIndex(of: tab.kind) ?? 0) + 1)
        tab.rendered = nil; tab.renderKey = nil; tab.mediaGeneration += 1; tab.mediaTask?.cancel(); tab.mediaTask = nil
        if reading || active?.splitPreview == true { renderReading() }
        else { scheduleHighlight(); if outlineMode { refreshRecent() } }
    }
    @objc func kindChanged() {
        guard let tab = active else { return }
        formattingGeneration += 1
        lastFormattingSkips = []
        let index = kindPopup.indexOfSelectedItem
        tab.automaticKind = index == 0
        if index > 0 { tab.kind = TextKind.allCases[index - 1] }
        refreshAutomaticKind(tab); updateModeControls(); updateStatus()
    }
    @objc func codecChanged() {
        guard let file = active?.file, !file.isReadOnlyTail else { return }
        let chosen = TextCodec.allCases[codecPopup.indexOfSelectedItem]
        if chosen == file.codec { return }
        let result = alert("保存编码改为 \(chosen.label)？", "这会在下次保存时转换文件编码。若只是打开后发现乱码，请取消并从“文件”菜单选择按编码重新打开。", buttons: ["转换编码", "取消"])
        if result == .alertFirstButtonReturn { file.codec = chosen; refreshTabs(); scheduleRecovery(); updateStatus("编码已选择，下次保存生效") }
        else { codecPopup.selectItem(at: TextCodec.allCases.firstIndex(of: file.codec) ?? 0) }
    }
    @objc func endingChanged() {
        guard let file = active?.file, !file.isReadOnlyTail else { return }
        let chosen: [LineEnding] = [.lf, .crlf, .cr, .mixed]
        if endingPopup.indexOfSelectedItem == 3 && file.lineEnding != .mixed { endingPopup.selectItem(at: chosen.firstIndex(of: file.lineEnding) ?? 0); return }
        file.lineEnding = chosen[endingPopup.indexOfSelectedItem]; refreshTabs(); scheduleRecovery(); updateStatus("换行符已选择，下次保存生效")
    }
    @objc func reopenEncoding(_ sender: NSMenuItem) {
        guard let tab = active, !tab.file.isReadOnlyTail, let url = tab.file.url, TextCodec.allCases.indices.contains(sender.tag) else { return }
        if tab.file.isDirty && alert("按编码重新打开？", "当前未保存的内容将被替换。", buttons: ["取消", "重新打开"]) != .alertSecondButtonReturn { return }
        do { tabs[current] = ReaderTab(try TextFile.open(url, codec: TextCodec.allCases[sender.tag])); selectTab(current, stash: false); writeRecovery() } catch { showError(error) }
    }
    func layoutDocumentPanes() {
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
        guard let tab = active, !tab.file.isReadOnlyTail, tab.kind == .markdown else { return }
        if reading { toggleReading(nil) }
        tab.splitPreview.toggle(); updateModeControls()
        if tab.splitPreview { renderReading() }
        splitButton.title = tab.splitPreview ? "关闭分屏" : "分屏编辑"
    }
    func scheduleSplitRender() {
        splitTask?.cancel(); active?.mediaGeneration += 1; active?.mediaTask?.cancel(); active?.mediaTask = nil
        guard active?.splitPreview == true else { return }
        let task = DispatchWorkItem { [weak self] in guard let self = self, !self.editor.hasMarkedText() else { return }; self.renderReading() }
        splitTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: task)
    }
    func pushNavigation() {
        guard let tab = active else { return }
        tab.navigation.append(currentSourceOffset()); if tab.navigation.count > 64 { tab.navigation.removeFirst() }; returnPositionButton.isEnabled = true
    }
    @objc func returnReadingPosition(_ sender: Any?) {
        guard let offset = active?.navigation.popLast() else { return }
        scrollToSource(offset); returnPositionButton.isEnabled = active?.navigation.isEmpty == false; updateStatus("已返回跳转前位置")
    }
    @objc func sidebarModeChanged() { setSidebarOutline(sidebarMode.selectedSegment == 0) }
    func activeOutlineHeadings() -> [ReadingHeading] {
        if let rendered = active?.rendered, !rendered.headings.isEmpty { return rendered.headings }
        guard let tab = active else { return [] }
        let source = reading ? tab.file.text : editor.string
        let ns = source as NSString
        guard ns.length > 0 else { return [] }
        // Remove the 120k cap for TXT and Markdown so long novels and specs get a complete outline.
        let scanLen = (tab.kind == .plain || tab.kind == .markdown) ? ns.length : min(ns.length, 240_000)
        var results: [ReadingHeading] = []
        let plainChapterRegex: NSRegularExpression? = tab.kind == .plain
            ? (try? NSRegularExpression(pattern: #"^\s*(?:第[〇零一二三四五六七八九十百千万两0-9]+[章节回卷部篇](?:\s*.*)?|(?:Chapter|Part)\s+[0-9IVXLCDM]+(?:\b.*)?)\s*$"#, options: [.caseInsensitive]))
            : nil
        var loc = 0
        while loc < scanLen && results.count < 500 {
            let lineRange = ns.lineRange(for: NSRange(location: loc, length: 0))
            let rawLine = ns.substring(with: lineRange).trimmingCharacters(in: .whitespacesAndNewlines)
            loc = NSMaxRange(lineRange)
            guard !rawLine.isEmpty else { continue }
            var title: String?
            var level = 1
            switch tab.kind {
            case .markdown:
                if rawLine.hasPrefix("#") {
                    let hashes = rawLine.prefix(while: { $0 == "#" }).count
                    let stripped = rawLine.dropFirst(hashes).trimmingCharacters(in: .whitespaces)
                    if !stripped.isEmpty { title = stripped; level = min(6, max(1, hashes)) }
                }
            case .plain:
                if rawLine.utf16.count <= 160 {
                    if let parsed = PlainHeading.parse(rawLine) {
                        title = parsed.formatted(width: 2); level = min(6, max(1, parsed.level))
                    } else if let re = plainChapterRegex,
                              re.firstMatch(in: rawLine, range: NSRange(location: 0, length: (rawLine as NSString).length)) != nil {
                        title = String(rawLine.prefix(160))
                        level = (rawLine.contains("卷") || rawLine.contains("部") || rawLine.contains("篇") || rawLine.lowercased().hasPrefix("part")) ? 1 : (rawLine.contains("节") ? 3 : 2)
                    }
                }
            case .ini, .toml:
                if rawLine.hasPrefix("[") && rawLine.hasSuffix("]") && rawLine.count > 2 { title = rawLine }
            case .python, .javascript, .typescript, .go, .rust, .java, .csharp, .shell, .powershell:
                let prefixes = ["class ", "struct ", "enum ", "interface ", "def ", "async def ", "func ", "fn ", "pub fn ", "pub struct ", "pub enum ", "function ", "export function ", "export class "]
                if let matched = prefixes.first(where: { rawLine.hasPrefix($0) }) {
                    let body = rawLine.dropFirst(matched.count)
                        .split(whereSeparator: { "({:<".contains($0) }).first
                        .map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ""
                    if !body.isEmpty { title = matched.trimmingCharacters(in: .whitespaces) + " " + body }
                }
            default:
                break
            }
            if let title {
                let r = NSRange(location: lineRange.location, length: min(lineRange.length, 1))
                results.append(ReadingHeading(title: title, sourceRange: r, displayRange: r, level: level))
            }
        }
        return results
    }
    func refreshOutlineSidebar() {
        updateSidebarTabs()
        let headings = activeOutlineHeadings()
        if headings.isEmpty { recentStack.addArrangedSubview(label("暂无可识别的章节")); return }
        let minLevel = headings.map(\.level).min() ?? 1
        for heading in headings.prefix(500) {
            let depth = max(0, min(4, heading.level - minLevel))
            let button = ActionButton(heading.title) { [weak self] in
                self?.pushNavigation(); self?.scrollToSource(heading.sourceRange.location); self?.highlightOutline()
            }
            button.contentAlignment = .left
            button.leadingIndent = CGFloat(depth) * 12
            button.horizontalPadding = 8
            button.controlHeight = 26
            button.toolTip = heading.title
            button.font = .systemFont(ofSize: depth == 0 ? 12 : 11, weight: depth == 0 ? .semibold : .regular)
            button.fill = theme.panel; button.hoverFill = theme.hover; button.ink = depth == 0 ? theme.text : theme.muted
            button.borderColor = .clear
            recentStack.addArrangedSubview(button); button.widthAnchor.constraint(equalTo: recentStack.widthAnchor).isActive = true
            outlineButtons.append((heading.sourceRange.location, button))
        }
        highlightOutline()
    }
    func highlightOutline() {
        guard outlineMode else { return }
        let offset = currentSourceOffset()
        let index = outlineButtons.lastIndex(where: { $0.0 <= offset }) ?? 0
        for (i, item) in outlineButtons.enumerated() {
            let activeItem = i == index
            let color = activeItem ? theme.selection : theme.panel
            if item.1.fill != color { item.1.fill = color }
            item.1.leftAccentBar = activeItem ? theme.accent : .clear
            item.1.ink = activeItem ? theme.accentText : (item.1.leadingIndent == 0 ? theme.text : theme.muted)
        }
    }
    @objc func tabBlankDoubleClick(_ gesture: NSClickGestureRecognizer) {
        let point = gesture.location(in: tabsStack)
        if !tabsStack.arrangedSubviews.contains(where: { $0.frame.contains(point) }) { newDocument(nil) }
    }
    func updateChangeMarks() {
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
    func retainResource(_ controller: NSWindowController) {
        resourceWindows.removeAll { $0.window?.isVisible == false }
        resourceWindows.append(controller); if resourceWindows.count > 8 { resourceWindows.removeFirst().close() }
    }
    func performDocumentMutation(_ action: @escaping () -> Void) {
        if modalDepth > 0 { deferredDocumentMutations.append(action) } else { action() }
    }
    @discardableResult func runDocumentModal<T>(_ action: () -> T) -> T {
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
    func alert(_ title: String, _ detail: String, buttons: [String]) -> NSApplication.ModalResponse {
        let a = NSAlert(); a.messageText = title; a.informativeText = detail; a.alertStyle = .warning
        buttons.forEach { a.addButton(withTitle: $0) }; return runDocumentModal({ a.runModal() })
    }
    func showError(_ error: Error) {
        let a = NSAlert(); a.messageText = "未能完成操作"; a.informativeText = error.localizedDescription; a.alertStyle = .warning; a.addButton(withTitle: "知道了"); runDocumentModal({ a.runModal() })
        updateStatus("操作未完成，编辑内容已保留")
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
