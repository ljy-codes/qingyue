import AppKit

struct ReadingHomeChapter { var title: String; var sourceAnchor: Int }
struct ReadingHomeDocument {
    var path: String
    var excerpt: String
    var chapters: [ReadingHomeChapter]
    var sourceLength: Int
    var title: String? = nil
    var locationLabel: String? = nil
}
struct ReadingHomeSnapshot {
    var items: [ReadingListItem] = []
    var annotations: [DocumentAnnotation] = []
    var documents: [String: ReadingHomeDocument] = [:]
    var theme = ReaderTheme(id: .classic, dark: true)
    var warnings: [String] = []
    var unavailablePaths: Set<String> = []
    var currentTitle: String? = nil
    var openDocumentText: [String: String] = [:]
}

enum HomeExcerpt {
    private static let tableDelimiterRegex = try? NSRegularExpression(pattern: #"^\|?(?:\s*:?-{2,}:?\s*\|)+\s*:?-{2,}:?\s*\|?$"#)
    private static let imageRegex = try? NSRegularExpression(pattern: #"!\[([^\]]*)\]\([^)]*\)"#)
    private static let linkRegex = try? NSRegularExpression(pattern: #"\[([^\]]+)\]\([^)]*\)"#)
    private static let footnoteRefRegex = try? NSRegularExpression(pattern: #"\[\^[^\s\]]+\]"#)
    private static let emphasisRegex = try? NSRegularExpression(pattern: #"\*\*([^*]+)\*\*|__([^_]+)__|~~([^~]+)~~|\*([^*\n]+)\*|`([^`]+)`"#)

    static func stripMarkdownLine(_ raw: String) -> String {
        var line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty { return "" }
        if line.hasPrefix("```") || line.hasPrefix("~~~") { return "" }
        if line == "---" || line == "***" || line == "___" { return "" }
        if let re = tableDelimiterRegex,
           re.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) != nil {
            return ""
        }
        // Strip heading hashes, blockquote markers, and list bullets/checkboxes.
        line = line.replacingOccurrences(of: #"^#{1,6}[ \t]+"#, with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"^(?:>[ \t]*)+"#, with: "", options: .regularExpression)
        line = line.replacingOccurrences(of: #"^(?:[-+*]|[0-9]+\.)[ \t]+(?:\[[ xX]\][ \t]+)?"#, with: "", options: .regularExpression)
        // Strip Markdown table pipes into natural spacing.
        if line.contains("|") {
            let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            line = cells.joined(separator: " · ")
        }
        if let re = imageRegex {
            line = re.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "$1")
        }
        if let re = linkRegex {
            line = re.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "$1")
        }
        if let re = footnoteRefRegex {
            line = re.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: (line as NSString).length), withTemplate: "")
        }
        if let re = emphasisRegex {
            let ns = line as NSString
            let matches = re.matches(in: line, range: NSRange(location: 0, length: ns.length))
            if !matches.isEmpty {
                let mutable = NSMutableString(string: line)
                for match in matches.reversed() {
                    var inner = ""
                    for g in 1..<match.numberOfRanges {
                        let r = match.range(at: g)
                        if r.location != NSNotFound { inner = ns.substring(with: r); break }
                    }
                    mutable.replaceCharacters(in: match.range, with: inner)
                }
                line = mutable as String
            }
        }
        return line.trimmingCharacters(in: .whitespaces)
    }

    static func make(_ source: String, anchor: Int) -> String {
        let text = source as NSString
        guard text.length > 0 else { return "" }
        let point = min(max(0, anchor), text.length - 1)
        let start = max(0, point - 110)
        let previous = text.rangeOfCharacter(from: .newlines, options: .backwards, range: NSRange(location: start, length: point - start))
        let offset = previous.location == NSNotFound ? start : NSMaxRange(previous)
        let range = text.rangeOfComposedCharacterSequences(for: NSRange(location: offset, length: min(560, text.length - offset)))
        let lines = text.substring(with: range).split(whereSeparator: { $0.isNewline }).map {
            stripMarkdownLine(String($0))
        }
        return String(lines.filter { !$0.isEmpty }.joined(separator: "  ").prefix(190))
    }

    static func friendlyDate(_ date: Date, now: Date = Date()) -> String {
        let calendar = Calendar.current
        if calendar.isDate(date, inSameDayAs: now) { return "今天" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return "昨天" }
        if let dayBefore = calendar.date(byAdding: .day, value: -2, to: now),
           calendar.isDate(date, inSameDayAs: dayBefore) { return "前天" }
        let f = DateFormatter()
        let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
        f.dateFormat = sameYear ? "M月d日" : "yyyy/M/d"
        return f.string(from: date)
    }
}

final class ReadingHomeWindow: NSWindowController, NSWindowDelegate {
    var onOpenFile: (() -> Void)?
    var onOpenItem: ((ReadingListItem) -> Void)?
    var onOpenWorkspace: (() -> Void)?
    var onOpenReadingList: (() -> Void)?
    var onOpenFiles: (() -> Void)?
    var onOpenCurrentDocument: (() -> Void)?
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

    private let defaults: UserDefaults
    private let fallbackStore: ReadingListStore
    private let fallbackAnnotations: AnnotationStore
    private var fallbackLoaded = false
    private let root = ColorView()
    private let header = NSStackView()
    private let rail = ReaderNavigationRail()
    private var railWidth: NSLayoutConstraint!
    private var navigationToggle: ActionButton!
    private let scroll = NSScrollView()
    private let content = FlippedStackView()
    private let hero = HomeSurfaceView()
    private let recentSurface = HomeSurfaceView()
    private let heroTitle = NSTextField(wrappingLabelWithString: "打开下一份好文档")
    private let heroMeta = NSTextField(labelWithString: "")
    private let heroStatus = NSTextField(wrappingLabelWithString: "")
    private var previewGeneration = 0
    private let previewQueue = DispatchQueue(label: "qingyue.home.preview", qos: .utility)
    private let previewSurface = HomeSurfaceView()
    private let previewLabel = NSTextField(labelWithString: "上次读到这里")
    private let previewText = NSTextField(wrappingLabelWithString: "")
    private let previewLine = NSTextField(labelWithString: "")
    private let progress = HomeProgressView()
    private let recentRows = NSStackView()
    private let footer = NSTextField(wrappingLabelWithString: "")
    private var continueButton: ActionButton!
    private var relocateButton: ActionButton!
    private var removeButton: ActionButton!
    private var retryButton: ActionButton!
    private var buttons: [ActionButton] = []
    private var fields: [NSTextField] = []
    private var mutedFields: [NSTextField] = []
    private var snapshot = ReadingHomeSnapshot()
    private var selectedPath: String?
    private var selectionIsUserInitiated = false
    private var retainedWarnings: [String] = []
    private var localSaveFailure: String?
    private var statusMessage: String?
    private(set) var rhythm = ReadingRhythm.still.rawValue
    private(set) var isFocused = false
    private var selectedItem: ReadingListItem? { snapshot.items.first { $0.path == selectedPath } }
    private var sortedItems: [ReadingListItem] {
        snapshot.items.sorted {
            let left = $0.lastOpenedAt ?? $0.updatedAt, right = $1.lastOpenedAt ?? $1.updatedAt
            return left == right ? $0.path.localizedStandardCompare($1.path) == .orderedAscending : left > right
        }
    }

    init(supportDirectory: URL, defaults: UserDefaults? = nil, snapshotProvider: (() -> ReadingHomeSnapshot)? = nil) {
        self.defaults = defaults ?? ReaderDefaults.make(supportDirectory: supportDirectory); self.snapshotProvider = snapshotProvider
        fallbackStore = ReadingListStore(root: supportDirectory)
        fallbackAnnotations = AnnotationStore(root: supportDirectory)
        rhythm = ReadingRhythm.stored(in: self.defaults).rawValue
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let visibleFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let available = NSWindow.contentRect(forFrameRect: visibleFrame, styleMask: style).size
        let window = HomeApplicationWindow(contentRect: NSRect(x: 0, y: 0, width: min(1120, available.width), height: min(760, available.height)), styleMask: style, backing: .buffered, defer: false)
        window.title = "轻阅 · 书房"
        window.contentMinSize = NSSize(width: min(860, available.width), height: min(520, available.height))
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
        window.commandAction = { [weak self] in self?.onOpenQuickOpen?() }
        buildInterface(); window.center()
        var frame = window.frame
        frame.size.width = min(frame.width, visibleFrame.width); frame.size.height = min(frame.height, visibleFrame.height)
        frame.origin.x = min(max(frame.origin.x, visibleFrame.minX), visibleFrame.maxX - frame.width)
        frame.origin.y = min(max(frame.origin.y, visibleFrame.minY), visibleFrame.maxY - frame.height)
        window.setFrame(frame, display: false)
        reload()
        NotificationCenter.default.addObserver(self, selector: #selector(defaultsChanged), name: UserDefaults.didChangeNotification, object: self.defaults)
        NotificationCenter.default.addObserver(self, selector: #selector(navigationVisibilityChanged), name: ReaderDefaults.navigationVisibilityDidChange, object: nil)
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(defaultsChanged), name: NSNotification.Name("AppleInterfaceThemeChangedNotification"), object: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    deinit { NotificationCenter.default.removeObserver(self); DistributedNotificationCenter.default().removeObserver(self) }

    func apply(snapshot: ReadingHomeSnapshot) {
        self.snapshot = snapshot
        if !selectionIsUserInitiated || !snapshot.items.contains(where: { $0.path == selectedPath }) {
            selectionIsUserInitiated = false
            selectedPath = sortedItems.first { isReadableFile($0.path) }?.path
        }
        refreshContent()
    }
    func followLatestReading() { selectionIsUserInitiated = false; apply(snapshot: snapshot) }
    func reload() {
        rhythm = ReadingRhythm.stored(in: defaults).rawValue
        if let snapshotProvider { apply(snapshot: snapshotProvider()); return }
        if !fallbackLoaded { retainedWarnings += fallbackStore.load(); retainedWarnings += fallbackAnnotations.load(); fallbackLoaded = true }
        let follows = defaults.object(forKey: "followSystemAppearance") as? Bool ?? true
        let dark = follows ? NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua : defaults.object(forKey: "dark") as? Bool ?? true
        let theme = ReaderTheme(id: ReaderThemeID.stored(defaults.string(forKey: "readerThemeID"), legacy: defaults.string(forKey: "readerTheme")), dark: dark)
        apply(snapshot: ReadingHomeSnapshot(items: fallbackStore.items, annotations: fallbackAnnotations.items, theme: theme, warnings: retainedWarnings))
    }
    func reportStatus(_ message: String, isError: Bool = true) { statusMessage = message; localSaveFailure = isError ? message : nil; refreshContent() }
    override func showWindow(_ sender: Any?) { reload(); super.showWindow(sender); window?.makeKeyAndOrderFront(nil) }
    @objc private func defaultsChanged() { reload() }
    @objc private func navigationVisibilityChanged() { updateNavigationLayout() }
    func windowDidResize(_ notification: Notification) { updateNavigationLayout() }
    private func setNavigationVisible(_ visible: Bool) {
        ReaderDefaults.setNavigationVisible(visible, in: defaults)
    }
    private func updateNavigationLayout() {
        guard railWidth != nil else { return }
        let visible = ReaderDefaults.navigationVisible(in: defaults)
        if !visible, let responder = window?.firstResponder as? NSView, responder.isDescendant(of: rail) {
            window?.makeFirstResponder(continueButton)
        }
        let compact = root.bounds.width < 1100
        rail.isHidden = !visible; railWidth.constant = visible ? (compact ? 60 : 148) : 0
        rail.update(currentTitle: snapshot.currentTitle, selected: "home", compact: compact)
        navigationToggle.setAccessibilityLabel(visible ? "收起页面导航" : "显示页面导航")
        navigationToggle.toolTip = visible ? "收起页面导航" : "显示页面导航"
    }

    private func buildInterface() {
        window?.contentView = root
        identify(rail, "HomeRail"); add(rail, to: root)
        rail.onClose = { [weak self] in self?.setNavigationVisible(false) }
        rail.onAction = { [weak self] action in
            guard let self else { return }
            switch action {
            case "home": self.reload()
            case "files": (self.onOpenFiles ?? self.onOpenReadingList)?()
            case "annotations": self.onOpenAnnotations?()
            case "document": self.onOpenCurrentDocument?()
            case "settings": self.onOpenSettings?()
            case "quick": self.onOpenQuickOpen?()
            default: break
            }
        }
        header.orientation = .horizontal; header.alignment = .centerY; header.spacing = 12
        identify(header, "HomeHeader"); add(header, to: root)
        navigationToggle = action("", symbol: "sidebar.leading", id: "HomeNavigationToggle") { [weak self] in
            guard let self else { return }; self.setNavigationVisible(!ReaderDefaults.navigationVisible(in: self.defaults))
        }
        navigationToggle.widthAnchor.constraint(equalToConstant: 32).isActive = true
        header.addArrangedSubview(navigationToggle)
        let heading = label("书房", size: 23, weight: .semibold)
        header.addArrangedSubview(heading)
        let spacer = NSView(); spacer.setContentHuggingPriority(.init(1), for: .horizontal); header.addArrangedSubview(spacer)
        let search = action("快速打开  ⌘K", symbol: "magnifyingglass", id: "HomeCommand") { [weak self] in self?.onOpenQuickOpen?() }
        header.addArrangedSubview(search)
        let open = action("打开文件", symbol: "plus", id: "HomeOpenFile") { [weak self] in self?.onOpenFile?() }
        header.addArrangedSubview(open)
        scroll.drawsBackground = false; scroll.hasVerticalScroller = true; scroll.autohidesScrollers = true
        scroll.contentView = FlippedClipView(); scroll.contentView.drawsBackground = false
        content.orientation = .vertical; content.alignment = .leading; content.spacing = 20
        content.translatesAutoresizingMaskIntoConstraints = false; scroll.documentView = content; add(scroll, to: root)
        identify(hero, "HomeHero"); identify(progress, "HomeProgress"); identify(footer, "HomeStatus")
        let heroStack = vertical(12)
        heroStack.addArrangedSubview(label("继续上次阅读", size: 12, muted: true))
        heroTitle.font = .systemFont(ofSize: 27, weight: .semibold); heroTitle.maximumNumberOfLines = 2
        heroTitle.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); fields.append(heroTitle)
        heroStack.addArrangedSubview(heroTitle)
        heroMeta.font = .systemFont(ofSize: 11); heroMeta.lineBreakMode = .byTruncatingMiddle
        heroMeta.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); mutedFields.append(heroMeta)
        heroStack.addArrangedSubview(heroMeta)
        progress.heightAnchor.constraint(equalToConstant: 6).isActive = true; heroStack.addArrangedSubview(progress)
        heroStatus.font = .systemFont(ofSize: 11); mutedFields.append(heroStatus); heroStack.addArrangedSubview(heroStatus)
        let actions = NSStackView(); actions.orientation = .horizontal; actions.spacing = 8
        continueButton = action("继续阅读", symbol: "play.fill", id: "HomeContinue") { [weak self] in self?.continueReading() }
        relocateButton = action("重新定位", id: "HomeRelocate") { [weak self] in self?.relocateSelected() }
        removeButton = action("移除记录", id: "HomeRemove") { [weak self] in self?.removeSelected() }
        for button in [continueButton!, relocateButton!, removeButton!] { actions.addArrangedSubview(button) }
        heroStack.addArrangedSubview(actions)
        fill(heroStack, excluding: [actions])
        let heroColumns = NSStackView(); heroColumns.orientation = .horizontal; heroColumns.alignment = .centerY; heroColumns.spacing = 28
        heroColumns.addArrangedSubview(heroStack)
        heroStack.widthAnchor.constraint(equalTo: heroColumns.widthAnchor, multiplier: 0.48, constant: -14).isActive = true
        identify(previewSurface, "HomePreview")
        identify(previewText, "HomeExcerpt")
        previewText.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        previewLabel.font = .systemFont(ofSize: 11, weight: .semibold)
        previewText.font = .systemFont(ofSize: 13); previewText.maximumNumberOfLines = 4; previewText.lineBreakMode = .byWordWrapping
        previewLine.font = .systemFont(ofSize: 10)
        let previewStack = vertical(10); previewStack.addArrangedSubview(previewLabel); previewStack.addArrangedSubview(previewText); previewStack.addArrangedSubview(previewLine); fill(previewStack)
        pin(previewStack, in: previewSurface, inset: 16)
        previewSurface.heightAnchor.constraint(greaterThanOrEqualToConstant: 128).isActive = true
        heroColumns.addArrangedSubview(previewSurface); previewSurface.widthAnchor.constraint(equalTo: heroColumns.widthAnchor, multiplier: 0.52, constant: -14).isActive = true
        pin(heroColumns, in: hero, inset: 22); append(hero)
        let recentStack = vertical(8)
        let recentHeader = NSStackView(); recentHeader.orientation = .horizontal; recentHeader.alignment = .centerY
        recentHeader.addArrangedSubview(label("最近阅读", size: 14, weight: .semibold))
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal); recentHeader.addArrangedSubview(gap)
        recentHeader.addArrangedSubview(action("全部文件", symbol: "arrow.right", id: "HomeAllFiles") { [weak self] in (self?.onOpenFiles ?? self?.onOpenReadingList)?() })
        recentStack.addArrangedSubview(recentHeader)
        recentRows.orientation = .vertical; recentRows.alignment = .leading; recentRows.spacing = 0
        recentStack.addArrangedSubview(recentRows); fill(recentStack)
        pin(recentStack, in: recentSurface, inset: 18); append(recentSurface)
        footer.font = .systemFont(ofSize: 11); append(footer)
        retryButton = action("重试保存", id: "HomeRetry") { [weak self] in self?.retrySave() }; append(retryButton, fullWidth: false)
        railWidth = rail.widthAnchor.constraint(equalToConstant: 148)
        NSLayoutConstraint.activate([
            rail.leadingAnchor.constraint(equalTo: root.leadingAnchor), rail.topAnchor.constraint(equalTo: root.topAnchor), rail.bottomAnchor.constraint(equalTo: root.bottomAnchor), railWidth,
            header.leadingAnchor.constraint(equalTo: rail.trailingAnchor, constant: 28), header.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -28), header.topAnchor.constraint(equalTo: root.topAnchor, constant: 22), header.heightAnchor.constraint(equalToConstant: 40),
            scroll.leadingAnchor.constraint(equalTo: header.leadingAnchor), scroll.trailingAnchor.constraint(equalTo: header.trailingAnchor), scroll.topAnchor.constraint(equalTo: header.bottomAnchor, constant: 20), scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -20),
            content.leadingAnchor.constraint(equalTo: scroll.contentView.leadingAnchor), content.topAnchor.constraint(equalTo: scroll.contentView.topAnchor), content.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor)
        ])
    }

    private func refreshContent() {
        guard continueButton != nil else { return }
        let item = selectedItem, exists = item.map { isReadableFile($0.path) } ?? false
        heroTitle.stringValue = item.map { snapshot.documents[$0.path]?.title ?? URL(fileURLWithPath: $0.path).lastPathComponent } ?? "打开下一份好文档"
        heroMeta.stringValue = item?.path ?? "本机文档 · TXT / Markdown / EPUB / JSON / 配置文件"
        heroMeta.toolTip = item?.path
        let percent = Int(((item?.progress ?? 0) * 100).rounded())
        if let item {
            let location = snapshot.documents[item.path]?.locationLabel
                ?? item.lastLine.map { "上次读到第 \(max(1, $0)) 行" } ?? "上次位置已保存"
            heroStatus.stringValue = exists ? "\(item.completed ? "已读完" : "整本进度 \(percent)%") · \(location)" : "文件不存在或无法读取 · 阅读记录和摘录仍保留"
        } else { heroStatus.stringValue = "打开文档后，便可在这里恢复阅读位置。" }
        continueButton.isEnabled = item != nil && exists; continueButton.title = item?.completed == true ? "重新打开" : "继续阅读"
        relocateButton.isHidden = item == nil || exists; removeButton.isHidden = item == nil || exists
        progress.progress = item?.progress ?? 0
        updatePreview(exists ? item : nil)
        progress.setAccessibilityLabel("整本阅读进度"); progress.setAccessibilityValue("\(percent)%")
        updateRecentRows()
        var messages = [localSaveFailure ?? statusMessage].compactMap { $0 } + retainedWarnings
        for warning in snapshot.warnings where !messages.contains(warning) { messages.append(warning) }
        footer.stringValue = messages.isEmpty ? "阅读记录与摘录保存在本机" : messages.joined(separator: "\n")
        retryButton.isHidden = !messages.contains { $0.contains("保存失败") || $0.contains("尚未写入") }
        applyTheme(); window?.contentView?.layoutSubtreeIfNeeded()
    }

    private func updatePreview(_ item: ReadingListItem?) {
        previewGeneration += 1
        let generation = previewGeneration
        previewLine.stringValue = item.flatMap { snapshot.documents[$0.path]?.locationLabel
            ?? $0.lastLine.map { "第 \(max(1, $0)) 行" } } ?? ""
        guard let item else {
            previewText.stringValue = selectedItem == nil ? "打开文档后，这里会显示阅读片段。" : "文件暂不可用，阅读记录仍保留。"
            return
        }
        if let buffer = snapshot.openDocumentText[item.path] {
            showExcerpt(HomeExcerpt.make(buffer, anchor: item.sourceAnchor))
        } else if let document = snapshot.documents[item.path] {
            showExcerpt(HomeExcerpt.make(document.excerpt, anchor: 0))
        } else if URL(fileURLWithPath: item.path).pathExtension.lowercased() == "epub" {
            showExcerpt("只读 EPUB · 打开后可按书籍排版阅读，章节与段落位置保存在本机。")
        } else {
            previewText.stringValue = "正在读取片段…"
            let url = URL(fileURLWithPath: item.path)
            previewQueue.async { [weak self] in
                guard DispatchQueue.main.sync(execute: { self?.previewGeneration == generation }) else { return }
                let excerpt = (try? TextFile.open(url)).map { HomeExcerpt.make($0.text, anchor: item.sourceAnchor) }
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.previewGeneration == generation else { return }
                    self.showExcerpt(excerpt ?? "")
                }
            }
        }
    }

    private func showExcerpt(_ excerpt: String) {
        previewText.stringValue = excerpt.isEmpty ? "暂无可预览的正文。" : excerpt
    }

    private func updateRecentRows() {
        for child in recentRows.arrangedSubviews { recentRows.removeArrangedSubview(child); child.removeFromSuperview() }
        fields.removeAll { !$0.isDescendant(of: root) }; mutedFields.removeAll { !$0.isDescendant(of: root) }; buttons.removeAll { !$0.isDescendant(of: root) }
        guard !sortedItems.isEmpty else {
            let empty = label("还没有阅读记录。打开文件，或选择一个工作区开始。", size: 12, muted: true)
            addRow(empty); return
        }
        for item in sortedItems.prefix(5) {
            let row = NSStackView(); row.orientation = .horizontal; row.alignment = .centerY; row.spacing = 12
            let exists = isReadableFile(item.path)
            let name = action(snapshot.documents[item.path]?.title ?? URL(fileURLWithPath: item.path).lastPathComponent, symbol: item.pinned ? "pin" : "doc.text", id: "HomeRecent-" + item.id.uuidString) { [weak self] in
                guard let self else { return }
                self.selectedPath = item.path; self.selectionIsUserInitiated = true; self.refreshContent()
                if self.isReadableFile(item.path) { self.onOpenItem?(item) }
            }
            name.contentAlignment = .left
            name.controlHeight = 42; name.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            name.setContentHuggingPriority(.defaultLow, for: .horizontal); name.toolTip = item.path
            let pct = Int((item.progress * 100).rounded())
            let progressLabel = !exists ? "文件不可用" : (item.completed ? "已读完" : (pct == 0 ? "未开始" : "\(pct)%"))
            name.setAccessibilityLabel(name.title + (exists ? "，整本进度 \(progressLabel)" : "，文件不存在或无法读取"))
            row.addArrangedSubview(name)
            name.widthAnchor.constraint(equalTo: row.widthAnchor, multiplier: 0.40).isActive = true
            let date = label(HomeExcerpt.friendlyDate(item.lastOpenedAt ?? item.updatedAt), size: 11, muted: true)
            date.widthAnchor.constraint(equalToConstant: 84).isActive = true
            row.addArrangedSubview(date)
            let ext = URL(fileURLWithPath: item.path).pathExtension.uppercased()
            let badge = label(ext.isEmpty ? "文档" : String(ext.prefix(6)), size: 10, muted: true)
            badge.alignment = .center; badge.widthAnchor.constraint(equalToConstant: 48).isActive = true; row.addArrangedSubview(badge)
            let progressTrack = HomeProgressView(); progressTrack.progress = exists ? item.progress : 0; progressTrack.alphaValue = exists && (pct > 0 || item.completed) ? 1 : 0.35; progressTrack.setAccessibilityLabel(name.title); progressTrack.setAccessibilityValue(progressLabel); identify(progressTrack, "HomeRecentProgress-" + item.id.uuidString)
            progressTrack.heightAnchor.constraint(equalToConstant: 4).isActive = true; progressTrack.widthAnchor.constraint(greaterThanOrEqualToConstant: 80).isActive = true
            progressTrack.setContentHuggingPriority(.defaultLow, for: .horizontal); row.addArrangedSubview(progressTrack)
            let position = label(progressLabel, size: 11, muted: true)
            position.widthAnchor.constraint(equalToConstant: 84).isActive = true; position.alignment = .right; row.addArrangedSubview(position)
            addRow(row)
        }
    }
    private func applyTheme() {
        let theme = snapshot.theme; window?.appearance = NSAppearance(named: theme.dark ? .darkAqua : .aqua)
        root.color = theme.window; hero.color = theme.editor; hero.borderColor = theme.border
        recentSurface.color = theme.panel; recentSurface.borderColor = theme.border
        previewSurface.color = theme.editor.readerMixed(with: theme.window, fraction: 0.6); previewSurface.borderColor = theme.border
        previewLabel.textColor = theme.accentText.readerEnsureContrast(against: theme.editor, target: 5)
        previewText.textColor = theme.text.readerEnsureContrast(against: theme.editor, target: 5)
        previewLine.textColor = theme.muted.readerEnsureContrast(against: theme.editor, target: 5)
        for field in fields { field.textColor = theme.text }
        for field in mutedFields { field.textColor = theme.muted.readerEnsureContrast(against: field.isDescendant(of: hero) ? theme.editor : theme.panel, target: 4.5) }
        for button in buttons { button.fill = .clear; button.ink = theme.text; button.hoverFill = theme.hover; button.borderColor = theme.border; button.cornerRadius = 7 }
        heroMeta.textColor = theme.muted.readerEnsureContrast(against: theme.editor, target: 4.5)
        heroStatus.textColor = theme.muted.readerEnsureContrast(against: theme.editor, target: 4.5)
        let actionFill = theme.accent.readerEnsureContrast(against: theme.editor, target: 3)
        let lightInk = NSColor.white, darkInk = NSColor(hex: 0x11141A)
        let actionInk = lightInk.readerContrastRatio(with: actionFill) >= darkInk.readerContrastRatio(with: actionFill) ? lightInk : darkInk
        continueButton.fill = actionFill; continueButton.ink = actionInk; continueButton.borderColor = .clear
        continueButton.hoverFill = actionFill.readerMixed(with: actionInk.readerRelativeLuminance > 0.5 ? .black : .white, fraction: 0.10).readerEnsureContrast(against: theme.editor, target: 3)
        progress.accent = theme.accent; progress.track = theme.panel2
        for meter in descendants(of: recentRows).compactMap({ $0 as? HomeProgressView }) { meter.accent = theme.accent; meter.track = theme.panel2 }
        footer.textColor = localSaveFailure == nil && snapshot.warnings.isEmpty ? theme.muted : theme.unsaved.readerEnsureContrast(against: theme.window, target: 4.5)
        rail.apply(theme: theme); updateNavigationLayout()
    }
    func setRhythm(_ mode: String, persist: Bool = true) {
        guard let selected = ReadingRhythm(rawValue: mode) else { return }
        let changed = rhythm != mode; rhythm = mode
        if persist { selected.persist(in: defaults); if changed { onChangeRhythm?(mode) } }
    }
    private func continueReading() { guard let item = selectedItem else { onOpenFile?(); return }; selectionIsUserInitiated = true; guard isReadableFile(item.path) else { refreshContent(); return }; onOpenItem?(item) }
    private func relocateSelected() {
        guard let item = selectedItem else { return }
        if let onRelocateItem { onRelocateItem(item); return }
        let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try fallbackStore.relocate(path: item.path, to: url.path); try fallbackStore.save(); localSaveFailure = nil; statusMessage = nil; selectedPath = url.path; selectionIsUserInitiated = true; reload() }
        catch { reportStatus("重新定位保存失败：\(error.localizedDescription)") }
    }
    private func removeSelected() {
        guard let item = selectedItem else { return }
        if let onRemoveItem { onRemoveItem(item); return }
        _ = fallbackStore.remove(path: item.path)
        do { try fallbackStore.save(); localSaveFailure = nil; statusMessage = nil; selectedPath = nil; selectionIsUserInitiated = false; reload() }
        catch { reportStatus("移除记录保存失败，修改仍保留：\(error.localizedDescription)") }
    }
    private func retrySave() { if let onRetrySave { onRetrySave(); reload(); return }; do { try fallbackStore.save(); localSaveFailure = nil; statusMessage = nil; reload() } catch { reportStatus("保存失败：\(error.localizedDescription)") } }
    private func isReadableFile(_ path: String) -> Bool { guard !snapshot.unavailablePaths.contains(path) else { return false }; var directory: ObjCBool = false; return FileManager.default.fileExists(atPath: path, isDirectory: &directory) && !directory.boolValue && FileManager.default.isReadableFile(atPath: path) }
    private func label(_ string: String, size: CGFloat, weight: NSFont.Weight = .regular, muted: Bool = false) -> NSTextField { let value = NSTextField(wrappingLabelWithString: string); value.font = .systemFont(ofSize: size, weight: weight); value.setContentCompressionResistancePriority(.defaultLow, for: .horizontal); if muted { mutedFields.append(value) } else { fields.append(value) }; return value }
    private func action(_ title: String, symbol: String? = nil, id: String, _ handler: @escaping () -> Void) -> ActionButton { let button = ActionButton(title, symbol: symbol, action: handler); button.font = .systemFont(ofSize: 12); identify(button, id); buttons.append(button); return button }
    private func vertical(_ spacing: CGFloat) -> NSStackView { let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = spacing; return stack }
    private func add(_ view: NSView, to parent: NSView) { view.translatesAutoresizingMaskIntoConstraints = false; parent.addSubview(view) }
    private func identify(_ view: NSView, _ id: String) { view.identifier = NSUserInterfaceItemIdentifier(id); view.setAccessibilityIdentifier(id) }
    private func append(_ view: NSView, fullWidth: Bool = true) { content.addArrangedSubview(view); if fullWidth { view.widthAnchor.constraint(equalTo: content.widthAnchor).isActive = true } }
    private func fill(_ stack: NSStackView, excluding: [NSView] = []) { for child in stack.arrangedSubviews where !excluding.contains(where: { $0 === child }) { child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true } }
    private func pin(_ view: NSView, in parent: NSView, inset: CGFloat) { add(view, to: parent); NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset), view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset), view.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset), view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)]) }
    private func descendants(of view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + descendants(of: $0) } }
    private func addRow(_ view: NSView) { recentRows.addArrangedSubview(view); view.widthAnchor.constraint(equalTo: recentRows.widthAnchor).isActive = true }
}

private final class HomeApplicationWindow: NSWindow {
    var commandAction: (() -> Void)?
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask).contains(.command), event.charactersIgnoringModifiers?.lowercased() == "k" { commandAction?(); return true }
        return super.performKeyEquivalent(with: event)
    }
}
private final class HomeSurfaceView: NSView {
    var color: NSColor = .clear { didSet { needsDisplay = true } }
    var borderColor: NSColor = .clear { didSet { needsDisplay = true } }
    override func draw(_ dirtyRect: NSRect) { let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 10, yRadius: 10); color.setFill(); path.fill(); borderColor.setStroke(); path.lineWidth = 1; path.stroke() }
}
private final class HomeProgressView: NSView {
    var progress: Double = 0 { didSet { needsDisplay = true } }
    var accent: NSColor = .systemTeal { didSet { needsDisplay = true } }
    var track: NSColor = .darkGray { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) { super.init(frame: frameRect); setAccessibilityElement(true); setAccessibilityRole(.progressIndicator) }
    required init?(coder: NSCoder) { fatalError("init(coder:)") }
    override func draw(_ dirtyRect: NSRect) {
        let value = min(1, max(0, progress.isFinite ? progress : 0))
        track.setFill(); NSBezierPath(roundedRect: bounds, xRadius: 3, yRadius: 3).fill()
        if value > 0 { accent.setFill(); NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: bounds.width * value, height: bounds.height), xRadius: 3, yRadius: 3).fill() }
    }
}
