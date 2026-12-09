import AppKit

struct ReadingHomeChapter {
    var title: String
    var sourceAnchor: Int
}

struct ReadingHomeDocument {
    var path: String
    var excerpt: String
    var chapters: [ReadingHomeChapter]
    var sourceLength: Int
}

struct ReadingHomeSnapshot {
    var items: [ReadingListItem] = []
    var annotations: [DocumentAnnotation] = []
    var documents: [String: ReadingHomeDocument] = [:]
    var theme = ReaderTheme(id: .classic, dark: true)
    var warnings: [String] = []
    var unavailablePaths: Set<String> = []
}

/// Home owns presentation only. Live app snapshots come from the same stores as
/// ReaderWindow; the independent fallback is useful for previews and UI tests.
final class ReadingHomeWindow: NSWindowController, NSWindowDelegate {
    var onOpenFile: (() -> Void)?
    var onOpenItem: ((ReadingListItem) -> Void)?
    var onOpenWorkspace: (() -> Void)?
    var onOpenReadingList: (() -> Void)?
    var onOpenAnnotations: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onOpenQuickOpen: (() -> Void)?
    var onOpenLocation: ((String, Int) -> Void)?
    var onRelocateItem: ((ReadingListItem) -> Void)?
    var onRemoveItem: ((ReadingListItem) -> Void)?
    var onChangeRhythm: ((String) -> Void)?
    var onToggleAppearance: (() -> Void)?
    var onRetrySave: (() -> Void)?
    var snapshotProvider: (() -> ReadingHomeSnapshot)?

    private let supportDirectory: URL
    private let defaults: UserDefaults
    private let fallbackStore: ReadingListStore
    private let fallbackAnnotations: AnnotationStore
    private let root = HomeSurfaceView()
    private let header = NSStackView()
    private let rail = NSStackView()
    private let scroll = NSScrollView()
    private let content = FlippedStackView()
    private let welcome = NSStackView()
    private let dashboard = NSStackView()
    private let heroColumn = NSStackView()
    private let hero = HomeSurfaceView()
    private let side = NSStackView()
    private let recentSurface = HomeSurfaceView()
    private let quotesSurface = HomeSurfaceView()
    private let rhythmSurface = HomeSurfaceView()
    private let chaptersSurface = HomeSurfaceView()
    private let heroTitle = NSTextField(wrappingLabelWithString: "还没有最近阅读")
    private let heroMeta = NSTextField(labelWithString: "")
    private let heroExcerpt = NSTextField(wrappingLabelWithString: "")
    private let heroStatus = NSTextField(wrappingLabelWithString: "")
    private let progress = HomeProgressView()
    private let recentRows = NSStackView()
    private let quoteRows = NSStackView()
    private let chapterRows = NSStackView()
    private let chapterNote = NSTextField(wrappingLabelWithString: "")
    private let footer = NSTextField(wrappingLabelWithString: "")
    private var continueButton: ActionButton!
    private var relocateButton: ActionButton!
    private var removeButton: ActionButton!
    private var retryButton: ActionButton!
    private var focusButton: ActionButton!
    private var themeButton: ActionButton!
    private var heroDocumentLabel: NSTextField!
    private var brandLabel: NSTextField!
    private var headingLabel: NSTextField!
    private var rhythmButtons: [String: ActionButton] = [:]
    private var railButtons: [ActionButton] = []
    private var otherButtons: [ActionButton] = []
    private var heroButtons: [ActionButton] = []
    private var themeFields: [NSTextField] = []
    private var mutedFields: [NSTextField] = []
    private var heroFields: [NSTextField] = []
    private var sideWidth: NSLayoutConstraint!
    private var heroMinimumHeight: NSLayoutConstraint!
    private var snapshot = ReadingHomeSnapshot()
    private var selectedPath: String?
    private var selectionIsUserInitiated = false
    private var retainedWarnings: [String] = []
    private var localSaveFailure: String?
    private var statusMessage: String?
    private var filledViews = Set<ObjectIdentifier>()
    private(set) var rhythm = ReadingRhythm.still.rawValue
    private(set) var isFocused = false
    private var fallbackLoaded = false
    private var selectedItem: ReadingListItem? { snapshot.items.first { $0.path == selectedPath } }
    private var sortedItems: [ReadingListItem] {
        snapshot.items.sorted {
            let left = $0.lastOpenedAt ?? $0.updatedAt, right = $1.lastOpenedAt ?? $1.updatedAt
            if left != right { return left > right }
            return $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    init(supportDirectory: URL, defaults: UserDefaults = .standard, snapshotProvider: (() -> ReadingHomeSnapshot)? = nil) {
        self.supportDirectory = supportDirectory
        self.defaults = defaults
        self.snapshotProvider = snapshotProvider
        rhythm = ReadingRhythm.stored(in: defaults).rawValue
        fallbackStore = ReadingListStore(root: supportDirectory)
        fallbackAnnotations = AnnotationStore(root: supportDirectory)
        let window = HomeApplicationWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 760), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = "轻阅旗舰版 · 浮光书房"
        window.minSize = NSSize(width: 860, height: 620)
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.commandAction = { [weak self] in self?.onOpenQuickOpen?() }
        window.focusAction = { [weak self] in self?.setFocused(!(self?.isFocused ?? false)) }
        window.escapeAction = { [weak self] in self?.setFocused(false) }
        buildInterface()
        window.center()
        reload()
        NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged), name: UserDefaults.didChangeNotification, object: defaults)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(defaultsChanged), name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    deinit { NotificationCenter.default.removeObserver(self); DistributedNotificationCenter.default().removeObserver(self) }

    func apply(snapshot: ReadingHomeSnapshot) {
        self.snapshot = snapshot
        if !selectionIsUserInitiated || !snapshot.items.contains(where: { $0.path == selectedPath }) {
            selectionIsUserInitiated = false
            selectedPath = sortedItems.first { isReadableFile($0.path) }?.path
        }
        refreshContent()
    }

    /// A new reader activation supersedes an earlier deliberate home selection.
    /// Plain snapshot refreshes keep a user's choice, including a missing item
    /// whose relocation/removal controls they are currently using.
    func followLatestReading() {
        selectionIsUserInitiated = false
        apply(snapshot: snapshot)
    }

    func reload() {
        // Restoring presentation is read-only. Only a deliberate rhythm change
        // persists preferences or notifies the reader.
        rhythm = ReadingRhythm.stored(in: defaults).rawValue
        if let snapshotProvider { apply(snapshot: snapshotProvider()); return }
        if !fallbackLoaded {
            retainedWarnings += fallbackStore.load()
            retainedWarnings += fallbackAnnotations.load()
            fallbackLoaded = true
        }
        var value = ReadingHomeSnapshot()
        value.items = fallbackStore.items
        value.annotations = fallbackAnnotations.items
        value.theme = storedTheme()
        value.warnings = retainedWarnings
        apply(snapshot: value)
    }

    func reportStatus(_ message: String, isError: Bool = true) {
        statusMessage = message
        localSaveFailure = isError ? message : nil
        refreshContent()
    }

    override func showWindow(_ sender: Any?) {
        reload()
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
    }

    private func storedTheme() -> ReaderTheme {
        let followsSystem = defaults.object(forKey: "followSystemAppearance") as? Bool ?? true
        let dark = followsSystem ? NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua : defaults.object(forKey: "dark") as? Bool ?? true
        return ReaderTheme(id: ReaderThemeID.stored(defaults.string(forKey: "readerThemeID"), legacy: defaults.string(forKey: "readerTheme")), dark: dark)
    }
    @objc private func defaultsChanged() { reload() }

    private func buildInterface() {
        guard let window else { return }
        window.contentView = root
        identify(header, "HomeHeader"); identify(rail, "HomeRail"); identify(hero, "HomeHero")
        identify(quotesSurface, "HomeQuotes"); identify(chaptersSurface, "HomeChapters"); identify(rhythmSurface, "HomeRhythm")
        identify(progress, "HomeProgress"); identify(footer, "HomeStatus")
        header.orientation = .horizontal; header.alignment = .centerY; header.distribution = .fill; header.spacing = 14
        let brand = vertical(spacing: 3)
        brandLabel = label("轻阅 / 浮光书房", size: 17, weight: .semibold)
        brand.addArrangedSubview(brandLabel)
        brand.addArrangedSubview(label("旗舰版 · READING CONSTELLATION", size: 10, muted: true))
        brand.widthAnchor.constraint(equalToConstant: 210).isActive = true
        fillVerticalStacks(in: brand)
        header.addArrangedSubview(brand)
        let command = action("⌘K  搜索文档或执行命令…", id: "HomeCommand") { [weak self] in self?.onOpenQuickOpen?() }
        command.setContentHuggingPriority(.defaultLow, for: .horizontal)
        header.addArrangedSubview(command)
        themeButton = action("", symbol: "circle.lefthalf.filled", id: "HomeAppearance") { [weak self] in self?.toggleAppearance() }
        themeButton.setAccessibilityLabel("切换明暗主题"); themeButton.toolTip = "切换明暗主题"
        focusButton = action("", symbol: "viewfinder", id: "HomeFocus") { [weak self] in self?.setFocused(!(self?.isFocused ?? false)) }
        focusButton.setAccessibilityLabel("进入专注模式"); focusButton.toolTip = "专注模式 · ⇧F"
        for button in [themeButton!, focusButton!] { button.widthAnchor.constraint(equalToConstant: 36).isActive = true; header.addArrangedSubview(button) }
        add(header, to: root)

        rail.orientation = .vertical; rail.alignment = .centerX; rail.spacing = 10
        let navigationActions: [(String, String, () -> Void)] = [
            ("今日", "house", { [weak self] in self?.reload() }),
            ("书库", "folder", { [weak self] in self?.onOpenWorkspace?() }),
            ("摘录", "quote.bubble", { [weak self] in self?.onOpenAnnotations?() }),
            ("阅读清单", "bookmark", { [weak self] in self?.onOpenReadingList?() }),
            ("设置", "gearshape", { [weak self] in self?.onOpenSettings?() })
        ]
        for (title, symbol, handler) in navigationActions {
            let button = action("", symbol: symbol, id: "HomeNav-" + title, handler)
            button.setAccessibilityLabel(title); button.toolTip = title; button.controlHeight = 42
            button.widthAnchor.constraint(equalToConstant: 42).isActive = true
            railButtons.append(button); rail.addArrangedSubview(button)
        }
        add(rail, to: root)

        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true; scroll.contentView = FlippedClipView()
        scroll.contentView.drawsBackground = false
        content.orientation = .vertical; content.alignment = .leading; content.spacing = 18; content.translatesAutoresizingMaskIntoConstraints = false
        scroll.documentView = content; add(scroll, to: root)
        welcome.orientation = .vertical; welcome.alignment = .leading; welcome.spacing = 8
        headingLabel = label("把今天留给一页好文字。", size: 30, weight: .semibold)
        welcome.addArrangedSubview(headingLabel)
        welcome.addArrangedSubview(label("继续上次阅读，或打开一份本机文档。", size: 12, muted: true))
        append(welcome)

        dashboard.orientation = .horizontal; dashboard.alignment = .top; dashboard.distribution = .fill; dashboard.spacing = 18
        heroColumn.orientation = .vertical; heroColumn.alignment = .leading; heroColumn.spacing = 18
        heroColumn.addArrangedSubview(hero)
        let belowHero = HomeFlexibleView(); belowHero.setContentHuggingPriority(.init(1), for: .vertical); belowHero.setContentCompressionResistancePriority(.init(1), for: .vertical)
        heroColumn.addArrangedSubview(belowHero)
        hero.widthAnchor.constraint(equalTo: heroColumn.widthAnchor).isActive = true
        dashboard.addArrangedSubview(heroColumn); dashboard.addArrangedSubview(side)
        heroColumn.setContentHuggingPriority(.defaultLow, for: .horizontal)
        side.orientation = .vertical; side.alignment = .leading; side.spacing = 14
        sideWidth = side.widthAnchor.constraint(equalToConstant: 256); sideWidth.isActive = true
        heroMinimumHeight = hero.heightAnchor.constraint(greaterThanOrEqualToConstant: 294); heroMinimumHeight.isActive = true
        buildHero()
        side.addArrangedSubview(rhythmSurface); rhythmSurface.widthAnchor.constraint(equalTo: side.widthAnchor).isActive = true
        side.addArrangedSubview(quotesSurface); quotesSurface.widthAnchor.constraint(equalTo: side.widthAnchor).isActive = true
        side.addArrangedSubview(recentSurface); recentSurface.widthAnchor.constraint(equalTo: side.widthAnchor).isActive = true
        buildRhythm(); buildRecent(); buildQuotes()
        buildChapters()
        heroColumn.insertArrangedSubview(chaptersSurface, at: 1)
        chaptersSurface.widthAnchor.constraint(equalTo: heroColumn.widthAnchor).isActive = true
        append(dashboard)
        footer.font = .systemFont(ofSize: 11); footer.setAccessibilityLabel("首页状态")
        append(footer)
        retryButton = action("重试保存", id: "HomeRetry") { [weak self] in self?.retrySave() }
        append(retryButton, fullWidth: false)

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor, constant: 18), header.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24), header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24), header.heightAnchor.constraint(equalToConstant: 50),
            rail.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 24), rail.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 22), rail.widthAnchor.constraint(equalToConstant: 44), rail.bottomAnchor.constraint(lessThanOrEqualTo: root.bottomAnchor, constant: -24),
            scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 20), scroll.leadingAnchor.constraint(equalTo: rail.trailingAnchor, constant: 22), scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -24), scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -18),
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
        root.translatesAutoresizingMaskIntoConstraints = true
    }

    private func buildHero() {
        let stack = vertical(spacing: 14)
        heroDocumentLabel = label("继续阅读", size: 11, hero: true)
        stack.addArrangedSubview(heroDocumentLabel)
        let row = NSStackView(); row.orientation = .horizontal; row.alignment = .centerY; row.distribution = .fill; row.spacing = 16
        let titleStack = vertical(spacing: 10)
        heroTitle.font = NSFont(name: "Songti SC", size: 36) ?? .systemFont(ofSize: 36)
        heroTitle.maximumNumberOfLines = 2; heroTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        heroFields.append(heroTitle); titleStack.addArrangedSubview(heroTitle)
        heroMeta.font = .systemFont(ofSize: 11); heroMeta.lineBreakMode = .byTruncatingMiddle; heroMeta.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); heroFields.append(heroMeta); titleStack.addArrangedSubview(heroMeta)
        row.addArrangedSubview(titleStack); row.addArrangedSubview(progress)
        progress.widthAnchor.constraint(equalToConstant: 108).isActive = true; progress.heightAnchor.constraint(equalToConstant: 108).isActive = true
        titleStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        titleStack.widthAnchor.constraint(greaterThanOrEqualToConstant: 150).isActive = true
        stack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        heroExcerpt.font = NSFont(name: "Songti SC", size: 15) ?? .systemFont(ofSize: 15); heroExcerpt.maximumNumberOfLines = 3; heroFields.append(heroExcerpt); stack.addArrangedSubview(heroExcerpt)
        let buttons = NSStackView(); buttons.orientation = .horizontal; buttons.alignment = .centerY; buttons.spacing = 10
        continueButton = action("继续阅读", id: "HomeContinue", hero: true) { [weak self] in self?.continueReading() }
        buttons.addArrangedSubview(continueButton)
        let open = action("打开文件", id: "HomeOpenFile", hero: true) { [weak self] in self?.onOpenFile?() }
        buttons.addArrangedSubview(open); stack.addArrangedSubview(buttons)
        let missingActions = NSStackView(); missingActions.orientation = .horizontal; missingActions.spacing = 10
        relocateButton = action("重新定位", id: "HomeRelocate", hero: true) { [weak self] in self?.relocateSelected() }
        removeButton = action("移除记录", id: "HomeRemove", hero: true) { [weak self] in self?.removeSelected() }
        missingActions.addArrangedSubview(relocateButton); missingActions.addArrangedSubview(removeButton); stack.addArrangedSubview(missingActions)
        heroStatus.font = .systemFont(ofSize: 11); heroFields.append(heroStatus); stack.addArrangedSubview(heroStatus)
        pin(stack, in: hero, inset: 22)
    }

    private func buildRhythm() {
        let stack = vertical(spacing: 12)
        stack.addArrangedSubview(label("阅读节奏", size: 13, weight: .semibold))
        let row = NSStackView(); row.orientation = .horizontal; row.distribution = .fillEqually; row.spacing = 6
        for (mode, title) in [("still", "静读"), ("loom", "编织"), ("ink", "纸感")] {
            let button = action(title, id: "HomeRhythm-" + mode) { [weak self] in self?.setRhythm(mode) }
            button.horizontalPadding = 8; rhythmButtons[mode] = button; row.addArrangedSubview(button)
        }
        stack.addArrangedSubview(row); row.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        stack.addArrangedSubview(label("静读隐藏摘录，编织展开上下文。", size: 10, muted: true))
        pin(stack, in: rhythmSurface, inset: 16)
    }
    private func buildRecent() {
        let stack = vertical(spacing: 10)
        stack.addArrangedSubview(label("最近阅读", size: 13, weight: .semibold))
        recentRows.orientation = .vertical; recentRows.alignment = .leading; recentRows.spacing = 8
        stack.addArrangedSubview(recentRows); recentRows.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        pin(stack, in: recentSurface, inset: 16)
    }
    private func buildQuotes() {
        let stack = vertical(spacing: 10)
        stack.addArrangedSubview(label("阅读摘录", size: 13, weight: .semibold))
        quoteRows.orientation = .vertical; quoteRows.alignment = .leading; quoteRows.spacing = 10
        stack.addArrangedSubview(quoteRows); quoteRows.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        pin(stack, in: quotesSurface, inset: 16)
    }
    private func buildChapters() {
        let stack = vertical(spacing: 12)
        stack.addArrangedSubview(label("阅读星图", size: 14, weight: .semibold))
        chapterNote.font = .systemFont(ofSize: 11); mutedFields.append(chapterNote); stack.addArrangedSubview(chapterNote)
        let chapterScroll = NSScrollView(); chapterScroll.drawsBackground = false; chapterScroll.hasHorizontalScroller = true; chapterScroll.autohidesScrollers = true; chapterScroll.heightAnchor.constraint(equalToConstant: 48).isActive = true
        chapterRows.orientation = .horizontal; chapterRows.alignment = .centerY; chapterRows.spacing = 12; chapterRows.translatesAutoresizingMaskIntoConstraints = false
        chapterScroll.documentView = chapterRows; stack.addArrangedSubview(chapterScroll); chapterScroll.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        NSLayoutConstraint.activate([chapterRows.leadingAnchor.constraint(equalTo: chapterScroll.contentView.leadingAnchor), chapterRows.topAnchor.constraint(equalTo: chapterScroll.contentView.topAnchor), chapterRows.heightAnchor.constraint(equalToConstant: 36)])
        pin(stack, in: chaptersSurface, inset: 18)
    }

    private func refreshContent() {
        let item = selectedItem
        let exists = item.map { isReadableFile($0.path) } ?? false
        heroTitle.stringValue = item.map { URL(fileURLWithPath: $0.path).deletingPathExtension().lastPathComponent } ?? "从一份好文字开始"
        heroMeta.stringValue = item.map { friendlyLocation($0.path) } ?? "本机文档 · TXT / Markdown / JSON / 配置文件"
        heroMeta.toolTip = item?.path
        heroDocumentLabel.stringValue = item == nil ? "欢迎来到浮光书房" : "继续阅读"
        let document = item.flatMap { snapshot.documents[$0.path] }
        heroExcerpt.stringValue = document?.excerpt.isEmpty == false ? document!.excerpt : (item == nil ? "打开文档后，首页会显示你的阅读位置、整本进度和摘录。" : exists ? "从上次保存的位置继续阅读。" : "原文件已移动、删除，或暂时无法读取。阅读记录和摘录仍保留。")
        if let item {
            let position = item.lastLine.map { "上次读到第 \(max(1, $0)) 行" } ?? "上次位置已保存"
            heroStatus.stringValue = !exists ? "文件不存在或无法读取 · 请重新定位，或移除这条记录" : (item.completed ? "整本已读完" : "整本进度 \(Int((item.progress * 100).rounded()))%") + " · " + position
        } else { heroStatus.stringValue = "还没有可继续阅读的记录" }
        continueButton.isEnabled = item != nil && exists
        continueButton.title = item?.completed == true ? "重新打开" : "继续阅读"
        relocateButton.isHidden = item == nil || exists; removeButton.isHidden = item == nil || exists
        progress.progress = item?.progress ?? 0
        progress.setAccessibilityLabel("整本阅读进度")
        progress.setAccessibilityValue("\(Int(((item?.progress ?? 0) * 100).rounded()))%")
        updateRecentRows(); updateQuoteRows(); updateChapters()
        var messages = [localSaveFailure ?? statusMessage].compactMap { $0 } + retainedWarnings
        for warning in snapshot.warnings where !messages.contains(warning) { messages.append(warning) }
        footer.stringValue = messages.joined(separator: "\n")
        if footer.stringValue.isEmpty { footer.stringValue = "本地数据 · 阅读清单与摘录保存在本机" }
        retryButton.isHidden = !messages.contains { $0.contains("保存失败") || $0.contains("尚未写入") }
        applyTheme()
        setRhythm(rhythm, persist: false)
        window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func updateRecentRows() {
        clear(recentRows)
        guard !sortedItems.isEmpty else {
            let empty = label("还没有阅读记录。打开文档，或先选择一个工作区。", size: 11, muted: true); empty.maximumNumberOfLines = 3
            row(empty, in: recentRows)
            row(action("创建工作区", id: "HomeEmptyWorkspace") { [weak self] in self?.onOpenWorkspace?() }, in: recentRows)
            return
        }
        for item in sortedItems.prefix(3) {
            let exists = isReadableFile(item.path)
            let button = action(URL(fileURLWithPath: item.path).lastPathComponent, id: "HomeRecent-" + item.id.uuidString) { [weak self] in
                guard let self else { return }
                self.selectedPath = item.path; self.selectionIsUserInitiated = true; self.refreshContent()
                if self.isReadableFile(item.path) { self.onOpenItem?(item) }
            }
            button.toolTip = exists ? "整本 \(Int((item.progress * 100).rounded()))% · \(item.path)" : "文件不存在或无法读取；选择后可重新定位或移除记录"
            button.setAccessibilityLabel(button.title + (exists ? "，整本进度 \(Int((item.progress * 100).rounded()))%" : "，文件不存在或无法读取"))
            row(button, in: recentRows)
        }
    }
    private func updateQuoteRows() {
        clear(quoteRows)
        let annotations = snapshot.annotations.sorted { $0.updatedAt > $1.updatedAt }
        guard !annotations.isEmpty else {
            row(label("还没有摘录。阅读时选中文字即可添加批注。", size: 11, muted: true), in: quoteRows)
            row(action("开始阅读", id: "HomeEmptyQuote") { [weak self] in
                if self?.selectedItem != nil { self?.continueReading() } else { self?.onOpenFile?() }
            }, in: quoteRows)
            return
        }
        for annotation in annotations.prefix(3) {
            let quote = label("“" + String(annotation.quote.prefix(90)) + "”", size: 12)
            quote.font = NSFont(name: "Songti SC", size: 13) ?? .systemFont(ofSize: 13); quote.maximumNumberOfLines = 3
            row(quote, in: quoteRows)
            let name = annotation.path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "未保存文档"
            let button = action(name + " · 打开来源", id: "HomeQuote-" + annotation.id.uuidString) { [weak self] in
                guard let self else { return }
                if let path = annotation.path { self.openLocation(path: path, sourceAnchor: annotation.sourceStart) }
                else { self.onOpenAnnotations?() }
            }
            button.font = .systemFont(ofSize: 10); button.controlHeight = 26
            row(button, in: quoteRows)
        }
    }
    private func updateChapters() {
        clear(chapterRows)
        guard let item = selectedItem else { chapterNote.stringValue = "打开一份文档后，这里会显示它的真实章节。"; return }
        guard let document = snapshot.documents[item.path] else {
            chapterNote.stringValue = isReadableFile(item.path) ? "正在读取章节；也可直接继续阅读。" : "原文件不可用，重新定位后可恢复章节导航。"
            return
        }
        guard !document.chapters.isEmpty else { chapterNote.stringValue = "此文档没有章节标题；继续阅读会恢复上次位置。"; return }
        let index = document.chapters.lastIndex { $0.sourceAnchor <= item.sourceAnchor } ?? 0
        chapterNote.stringValue = "\(document.chapters.count) 个真实章节 · 上次读到“\(document.chapters[index].title)”"
        for (i, chapter) in document.chapters.enumerated() {
            let button = action(String(format: "%02d", i + 1) + " · " + chapter.title, id: "HomeChapter-\(i)") { [weak self] in self?.openLocation(path: item.path, sourceAnchor: chapter.sourceAnchor) }
            button.horizontalPadding = 12; button.controlHeight = 34; button.toolTip = chapter.title
            button.state = i == index ? .on : .off
            if i == index { button.bottomAccent = snapshot.theme.accent }
            chapterRows.addArrangedSubview(button)
        }
    }

    func setRhythm(_ mode: String, persist: Bool = true) {
        guard let selected = ReadingRhythm(rawValue: mode) else { return }
        let changed = rhythm != mode
        rhythm = mode
        quotesSurface.isHidden = mode == "still" || isFocused
        recentSurface.isHidden = isFocused
        let paper = mode == "ink"
        let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = paper ? 8 : 4
        heroExcerpt.attributedStringValue = NSAttributedString(string: heroExcerpt.stringValue, attributes: [.font: NSFont(name: "Songti SC", size: paper ? 18 : 15) ?? NSFont.systemFont(ofSize: paper ? 18 : 15), .paragraphStyle: paragraph, .foregroundColor: snapshot.theme.text])
        heroMinimumHeight.constant = paper ? 322 : 294
        for (key, button) in rhythmButtons { button.state = key == mode ? .on : .off; button.fill = key == mode ? snapshot.theme.selection : snapshot.theme.panel; button.borderColor = key == mode ? snapshot.theme.accent : snapshot.theme.border; button.setAccessibilityValue(key == mode ? "已选中" : "未选中") }
        if persist {
            selected.persist(in: defaults)
            if changed { onChangeRhythm?(mode) }
        }
    }

    private func applyTheme() {
        let theme = snapshot.theme
        window?.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        root.color = theme.window
        for surface in [recentSurface, quotesSurface, rhythmSurface, chaptersSurface] { surface.color = theme.panel; surface.borderColor = theme.border }
        hero.color = theme.editor; hero.borderColor = theme.border
        for field in themeFields { field.textColor = theme.text }
        for field in mutedFields { field.textColor = theme.muted.readerEnsureContrast(against: theme.panel, target: 4.5) }
        for field in heroFields { field.textColor = theme.text }
        for button in otherButtons { style(button, theme: theme) }
        for button in heroButtons { style(button, theme: theme) }
        for (index, button) in railButtons.enumerated() { button.fill = index == 0 ? theme.accent : .clear; button.ink = index == 0 ? theme.accentForeground : theme.muted; button.borderColor = .clear }
        continueButton.fill = theme.accent; continueButton.ink = theme.accentForeground; continueButton.borderColor = .clear
        continueButton.hoverFill = theme.accent.readerMixed(with: theme.accentForeground.readerRelativeLuminance > 0.5 ? .black : .white, fraction: 0.10)
        progress.ink = theme.text; progress.accent = theme.accent; progress.track = theme.panel.readerMixed(with: theme.text, fraction: 0.14)
        footer.textColor = localSaveFailure == nil && retainedWarnings.isEmpty && snapshot.warnings.isEmpty ? theme.muted : theme.unsaved.readerEnsureContrast(against: theme.window, target: 4.5)
    }
    private func style(_ button: ActionButton, theme: ReaderTheme) { button.fill = theme.button; button.ink = theme.text; button.hoverFill = theme.hover; button.borderColor = theme.border; button.cornerRadius = 9 }

    private func setFocused(_ active: Bool) {
        isFocused = active
        rail.isHidden = active; welcome.isHidden = active; chaptersSurface.isHidden = active
        side.isHidden = active
        focusButton.setAccessibilityLabel(active ? "退出专注模式" : "进入专注模式")
        focusButton.toolTip = active ? "退出专注模式 · Esc" : "专注模式 · ⇧F"
        setRhythm(rhythm, persist: false)
    }
    private func toggleAppearance() {
        if let onToggleAppearance { onToggleAppearance(); reload() }
        else { snapshot.theme = ReaderTheme(id: snapshot.theme.id, dark: !snapshot.theme.dark); refreshContent() }
    }
    private func continueReading() {
        guard let item = selectedItem else { onOpenFile?(); return }
        selectionIsUserInitiated = true
        guard isReadableFile(item.path) else { refreshContent(); return }
        onOpenItem?(item)
    }
    private func openLocation(path: String, sourceAnchor: Int) {
        selectedPath = path; selectionIsUserInitiated = true
        guard isReadableFile(path) else {
            refreshContent()
            if selectedItem == nil { reportStatus("来源文件不存在或无法读取：\(URL(fileURLWithPath: path).lastPathComponent)") }
            return
        }
        if let onOpenLocation { onOpenLocation(path, sourceAnchor) }
        else if var item = snapshot.items.first(where: { $0.path == path }) { item.sourceAnchor = sourceAnchor; onOpenItem?(item) }
    }
    private func relocateSelected() {
        guard let item = selectedItem else { return }
        if let onRelocateItem { onRelocateItem(item); return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false; panel.message = "选择“\(URL(fileURLWithPath: item.path).lastPathComponent)”的新位置"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try fallbackStore.relocate(path: item.path, to: url.path)
            try fallbackStore.save(); localSaveFailure = nil; selectedPath = url.path; selectionIsUserInitiated = true; reload()
        } catch { localSaveFailure = "重新定位保存失败：\(error.localizedDescription)"; refreshContent() }
    }
    private func removeSelected() {
        guard let item = selectedItem else { return }
        if let onRemoveItem { onRemoveItem(item); return }
        _ = fallbackStore.remove(path: item.path)
        do { try fallbackStore.save(); localSaveFailure = nil; selectedPath = nil; selectionIsUserInitiated = false; reload() }
        catch { localSaveFailure = "移除记录保存失败，修改仍保留：\(error.localizedDescription)"; refreshContent() }
    }
    private func retrySave() {
        if let onRetrySave { onRetrySave(); reload(); return }
        do { try fallbackStore.save(); localSaveFailure = nil; reload() }
        catch { localSaveFailure = "保存失败，修改仍保留：\(error.localizedDescription)"; refreshContent() }
    }
    private func friendlyLocation(_ path: String) -> String {
        let folder = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        let temporary = FileManager.default.temporaryDirectory.standardizedFileURL.path
        if path.hasPrefix(temporary + "/") || path.hasPrefix("/tmp/") || path.hasPrefix("/private/tmp/") || folder.isEmpty { return "本机文档" }
        return "本机文档 · " + folder
    }
    private func isReadableFile(_ path: String) -> Bool {
        guard !snapshot.unavailablePaths.contains(path) else { return false }
        var directory: ObjCBool = false
        return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue && FileManager.default.isReadableFile(atPath: path)
    }

    private func label(_ string: String, size: CGFloat, weight: NSFont.Weight = .regular, muted: Bool = false, hero: Bool = false) -> NSTextField {
        let field = NSTextField(wrappingLabelWithString: string); field.font = .systemFont(ofSize: size, weight: weight)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if hero { heroFields.append(field) } else if muted { mutedFields.append(field) } else { themeFields.append(field) }
        return field
    }
    private func action(_ title: String, symbol: String? = nil, id: String, hero: Bool = false, _ handler: @escaping () -> Void) -> ActionButton {
        let button = ActionButton(title, symbol: symbol, action: handler); identify(button, id); button.font = .systemFont(ofSize: 12); button.horizontalPadding = 12; button.controlHeight = 32
        if hero { heroButtons.append(button) } else { otherButtons.append(button) }; return button
    }
    private func vertical(spacing: CGFloat) -> NSStackView { let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing; return stack }
    private func add(_ child: NSView, to parent: NSView) { child.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(child) }
    private func identify(_ view: NSView, _ identifier: String) { view.identifier = NSUserInterfaceItemIdentifier(identifier); view.setAccessibilityIdentifier(identifier) }
    private func append(_ view: NSView, fullWidth: Bool = true) { fillVerticalStacks(in: view); content.addArrangedSubview(view); if fullWidth { view.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true } }
    private func pin(_ child: NSView, in parent: NSView, inset: CGFloat) { fillVerticalStacks(in: child); add(child, to: parent); NSLayoutConstraint.activate([child.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset), child.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset), child.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset), child.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)]) }
    private func fillVerticalStacks(in view: NSView) {
        if let stack = view as? NSStackView, stack.orientation == .vertical {
            for child in stack.arrangedSubviews where child.identifier?.rawValue != "HomeRetry" {
                if filledViews.insert(ObjectIdentifier(child)).inserted {
                    let constraint = child.widthAnchor.constraint(equalTo: stack.widthAnchor)
                    constraint.identifier = "HomeFillWidth"; constraint.isActive = true
                }
            }
        }
        for child in view.subviews { fillVerticalStacks(in: child) }
    }
    private func row(_ view: NSView, in stack: NSStackView) { stack.addArrangedSubview(view); view.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true }
    private func clear(_ stack: NSStackView) {
        stack.arrangedSubviews.forEach { stack.removeArrangedSubview($0); $0.removeFromSuperview() }
        themeFields.removeAll { $0.superview == nil }
        mutedFields.removeAll { $0.superview == nil }
        otherButtons.removeAll { $0.superview == nil }
    }
}

private final class HomeApplicationWindow: NSWindow {
    var commandAction: (() -> Void)?
    var focusAction: (() -> Void)?
    var escapeAction: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "k" { commandAction?(); return true }
        if flags.contains(.shift), !flags.contains(.command), event.charactersIgnoringModifiers?.lowercased() == "f" { focusAction?(); return true }
        return super.performKeyEquivalent(with: event)
    }
    override func cancelOperation(_ sender: Any?) { escapeAction?() }
}

private final class HomeSurfaceView: NSView {
    var color: NSColor = .clear { didSet { wantsLayer = true; layer?.backgroundColor = color.cgColor; layer?.cornerRadius = 16; needsDisplay = true } }
    var borderColor: NSColor = .clear { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 16, yRadius: 16)
        color.setFill(); path.fill(); borderColor.setStroke(); path.lineWidth = 1; path.stroke()
    }
}

private final class HomeFlexibleView: NSView {
    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: 0) }
}

private final class HomeProgressView: NSView {
    var progress: Double = 0 { didSet { progress = min(1, max(0, progress.isFinite ? progress : 0)); needsDisplay = true } }
    var ink: NSColor = .white { didSet { needsDisplay = true } }
    var accent: NSColor = .systemTeal { didSet { needsDisplay = true } }
    var track: NSColor = .darkGray { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); setAccessibilityElement(true); setAccessibilityRole(.progressIndicator) }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func draw(_ dirtyRect: NSRect) {
        let inset: CGFloat = 7; let diameter = min(bounds.width, bounds.height) - inset * 2
        let rect = NSRect(x: bounds.midX - diameter / 2, y: bounds.midY - diameter / 2, width: diameter, height: diameter)
        let circle = NSBezierPath(ovalIn: rect); circle.lineWidth = 9; track.setStroke(); circle.stroke()
        let arc = NSBezierPath(); arc.appendArc(withCenter: NSPoint(x: bounds.midX, y: bounds.midY), radius: diameter / 2, startAngle: 90, endAngle: 90 - CGFloat(progress) * 360, clockwise: true); arc.lineWidth = 9; arc.lineCapStyle = .round; accent.setStroke(); if progress > 0 { arc.stroke() }
        let value = "\(Int((progress * 100).rounded()))%" as NSString
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 23, weight: .medium), .foregroundColor: ink]
        let size = value.size(withAttributes: attributes); value.draw(at: NSPoint(x: bounds.midX - size.width / 2, y: bounds.midY - 4), withAttributes: attributes)
        let label = "整本进度" as NSString; let small: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10), .foregroundColor: ink.withAlphaComponent(0.8)]; let smallSize = label.size(withAttributes: small); label.draw(at: NSPoint(x: bounds.midX - smallSize.width / 2, y: bounds.midY - 21), withAttributes: small)
    }
}
