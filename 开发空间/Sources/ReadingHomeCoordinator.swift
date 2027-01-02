import AppKit

/// Testable navigation shared by the application delegate and the homepage.
/// Only successful document activation changes the visible main window.
final class ReadingHomeCoordinator {
    let reader: ReaderWindow
    let home: ReadingHomeWindow
    let library: ReadingLibraryWindow
    let epubStore: EPUBReadingStore
    let epub: EPUBReaderWindow
    private var lastDocumentWasEPUB = false
    private var suppressedEPUBPaths = Set<String>()
    var chooseFiles: (() -> [URL]?)?
    private let supportDirectory: URL
    private var picker: QuickOpenController?
    private var transientWarnings: [String] = []
    private var saveFailed = false

    private func canonicalEPUBPath(_ url: URL) -> String {
        url.resolvingSymlinksInPath().standardizedFileURL.path
    }

    init(supportDirectory: URL? = nil, defaults: UserDefaults? = nil) {
        let scope = ReaderDefaults.resolvedSupportDirectory(supportDirectory)
        self.supportDirectory = scope ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LightReader")
        let reader = ReaderWindow(supportDirectory: scope, defaults: defaults, createsInitialDocument: false)
        self.reader = reader
        let epubStore = EPUBReadingStore(supportDirectory: self.supportDirectory)
        self.epubStore = epubStore
        epub = EPUBReaderWindow(store: epubStore)
        library = ReadingLibraryWindow(defaults: reader.preferenceDefaults)
        home = ReadingHomeWindow(supportDirectory: self.supportDirectory, defaults: reader.preferenceDefaults, snapshotProvider: {
            ReadingHomeSnapshot(items: reader.homeReadings, annotations: reader.homeAnnotations, theme: reader.homeTheme, warnings: reader.homeWarnings)
        })
        home.snapshotProvider = { [weak self] in self?.snapshot() ?? ReadingHomeSnapshot() }
        home.onOpenFile = { [weak self] in self?.openDocument() }
        home.onOpenItem = { [weak self] item in self?.openReadingItem(item) }
        home.onOpenLocation = { [weak self] path, anchor in self?.openLocation(path: path, sourceAnchor: anchor) }
        home.onOpenWorkspace = { [weak self] in self?.showWorkspace() }
        home.onOpenReadingList = { [weak self] in self?.showLibrary() }
        home.onOpenFiles = { [weak self] in self?.showLibrary() }
        home.onOpenCurrentDocument = { [weak self] in self?.showCurrentDocument() }
        home.onOpenAnnotations = { [weak self] in self?.showAnnotations() }
        home.onOpenSettings = { [weak self] in self?.showPreferences() }
        home.onOpenQuickOpen = { [weak self] in self?.quickOpen() }
        home.onRelocateItem = { [weak self] item in self?.relocate(item) }
        home.onRemoveItem = { [weak self] item in self?.remove(item) }
        home.onRetrySave = { [weak self] in self?.retrySave() }
        home.onToggleAppearance = { [weak reader] in reader?.toggleTheme(nil) }
        home.onChangeRhythm = { [weak reader] mode in reader?.homeApplyRhythm(mode) }
        library.onOpenFile = { [weak self] in self?.openDocument() }
        library.onOpenItem = { [weak self] in self?.openReadingItem($0) }
        library.onOpenPath = { [weak self] in self?.openURLs([URL(fileURLWithPath: $0)]) }
        library.onChooseWorkspace = { [weak self] in self?.chooseLibraryWorkspace() }
        library.onTogglePin = { [weak self] item in
            guard let self else { return }
            do { try self.reader.homeSetPinned(item, pinned: !item.pinned); self.refreshHome() }
            catch { self.reportSaveFailure(error) }
        }
        library.onRelocateItem = { [weak self] in self?.relocate($0) }
        library.onRemoveItem = { [weak self] in self?.remove($0) }
        library.onRetrySave = { [weak self] in self?.retrySave() }
        library.onNavigate = { [weak self] action in
            switch action {
            case "home": self?.showHome()
            case "files": self?.showLibrary()
            case "annotations": self?.showAnnotations()
            case "document": self?.showCurrentDocument()
            case "settings": self?.showPreferences()
            case "quick": self?.quickOpen()
            default: break
            }
        }
        epub.onDidOpen = { [weak self] book, record in
            guard let self else { return }
            self.suppressedEPUBPaths.remove(record.path)
            self.reader.homePrepareForReturn()
            if self.reader.documentCountForTests > 0 {
                do { try self.reader.homeRecordCurrentReading() } catch { self.reportSaveFailure(error) }
            }
            self.lastDocumentWasEPUB = true
            self.reader.remember(book.url)
            self.recordEPUB(book, record: record, opened: true)
            self.reader.window?.orderOut(nil); self.home.window?.orderOut(nil); self.library.window?.orderOut(nil)
            self.epub.showWindow(nil); self.epub.window?.makeKeyAndOrderFront(nil)
            self.home.followLatestReading(); self.refreshHome()
            NSApp.activate(ignoringOtherApps: true)
        }
        epub.onRecordChange = { [weak self] book, record in self?.recordEPUB(book, record: record, opened: false) }
        epub.onReturnHome = { [weak self] in self?.showHome() }
        epub.onOpenDocument = { [weak self] in self?.openDocument() }
        epub.onClose = { [weak self] in self?.showHome() }
        epub.onError = { [weak self] error in
            guard let self else { return }
            let message = "EPUB 未能完成操作：\(error.localizedDescription)"
            self.home.reportStatus(message); self.library.reportStatus(message)
            if self.epub.window?.isVisible != true && self.reader.window?.isVisible != true {
                self.home.showWindow(nil)
            } else { NSAlert(error: error).runModal() }
        }
        reader.onOpenEPUB = { [weak self] urls in self?.openEPUBs(urls) }
        reader.isEPUBPresented = { [weak self] in self?.epub.window?.isVisible == true }
        reader.onCloseEPUB = { [weak self] in
            self?.closeEPUBContext(frontWindow: NSApp.keyWindow)
        }
        reader.onSaveEPUB = { [weak self] in
            self?.epub.captureAndSave { result in
                if case .failure(let error) = result { self?.reportSaveFailure(error) }
            }
        }
        reader.onEPUBOpenPanel = { [weak self] in self?.openDocument() }
        reader.onEPUBQuickOpen = { [weak self] in self?.quickOpen() }
        reader.onEPUBPreferences = { [weak self] in self?.showPreferences() }
        reader.onEPUBReadingList = { [weak self] in self?.showLibrary() }
        reader.onEPUBAdjustFont = { [weak self] in self?.epub.adjustFontSize(by: $0) }
        reader.onEPUBToggleTheme = { [weak self] in self?.epub.toggleTheme() }
        reader.onEPUBSetWidth = { [weak self] in self?.epub.setReadingWidth($0) }
        reader.onEPUBFileURL = { [weak self] in self?.epub.currentBook?.url }
        reader.onClearEPUBRecent = { [weak self] in self?.clearEPUBRecent() }
        reader.onOpenFiles = { [weak self] in self?.showLibrary() }
        reader.isHomePresented = { [weak self] in self?.home.window?.isVisible == true || self?.library.window?.isVisible == true }
        reader.onReturnHome = { [weak self] in self?.showHome() }
        reader.onDocumentActivated = { [weak self] in self?.documentActivated() }
        reader.onDocumentOpenFailure = { [weak self] error in
            guard let self else { return false }
            if self.library.window?.isVisible == true {
                self.library.reportStatus("文件未能打开：\(error.localizedDescription)")
                return true
            }
            if self.reader.window?.isVisible != true { self.showHome() }
            guard self.home.window?.isVisible == true else { return false }
            self.home.reportStatus("文件未能打开：\(error.localizedDescription)")
            return true
        }
        reader.onReadingSelection = { [weak self] in
            self?.home.followLatestReading()
            self?.refreshHome()
        }
        reader.onHomeStateChange = { [weak self] in self?.refreshHome() }
        refreshHome()
    }

    func snapshot() -> ReadingHomeSnapshot {
        var documents: [String: ReadingHomeDocument] = [:]
        for record in epubStore.records {
            documents[record.path] = ReadingHomeDocument(path: record.path,
                excerpt: record.location?.quote ?? "只读 EPUB · 按书籍排版阅读，章节与段落位置保存在本机。",
                chapters: [], sourceLength: 0, title: record.title,
                locationLabel: record.location.map { location in
                    if let index = location.chapterIndex, let count = location.chapterCount {
                        return "第 \(index + 1) / \(count) 节 · 节内 \(Int((location.fraction * 100).rounded()))%"
                            + (location.chapterTitle.map { " · " + $0 } ?? "")
                    }
                    return "章节位置已保存 · 节内 \(Int((location.fraction * 100).rounded()))%"
                })
        }
        if let book = epub.currentBook, var document = documents[canonicalEPUBPath(book.url)] {
            document.chapters = book.spine.enumerated().map { ReadingHomeChapter(title: $0.element.title, sourceAnchor: $0.offset) }
            document.sourceLength = book.spine.count
            if let location = epub.currentRecord?.location, let index = book.chapterIndex(for: location.chapterHref) {
                document.locationLabel = "第 \(index + 1) / \(book.spine.count) 节 · 节内 \(Int((location.fraction * 100).rounded()))%"
                    + " · " + book.spine[index].title
            }
            documents[document.path] = document
        }
        let warnings = reader.homeWarnings + [epubStore.loadWarning].compactMap { $0 } + transientWarnings
        return ReadingHomeSnapshot(items: reader.homeReadings, annotations: reader.homeAnnotations, documents: documents,
                            theme: reader.homeTheme, warnings: warnings, unavailablePaths: reader.homeUnavailablePaths,
                            currentTitle: lastDocumentWasEPUB ? epub.currentBook?.title : reader.homeCurrentTitle,
                            openDocumentText: reader.homeOpenDocumentText)
    }

    func closeEPUBContext(frontWindow: NSWindow?) {
        if let front = frontWindow, front.isVisible,
           front !== epub.window, front !== reader.window,
           front !== home.window, front !== library.window {
            front.performClose(nil)
        } else { epub.window?.performClose(nil) }
    }

    /// Launch Services may deliver openFiles before didFinishLaunching. Keep
    /// whichever document surface that earlier event has already presented.
    func presentInitialWindowIfNeeded() {
        guard reader.window?.isVisible != true, epub.window?.isVisible != true,
              home.window?.isVisible != true, library.window?.isVisible != true else { return }
        showHome()
    }

    func showHome() { saveEPUBBeforeLeaving { [weak self] in self?.presentHome() } }
    private func presentHome() {
        reader.homePrepareForReturn()
        if reader.documentCountForTests > 0 {
            do { try reader.homeRecordCurrentReading() } catch { reportSaveFailure(error) }
        }
        reader.window?.orderOut(nil); epub.window?.orderOut(nil); library.window?.orderOut(nil)
        refreshHome(); home.showWindow(nil)
    }

    private func saveEPUBBeforeLeaving(_ completion: @escaping () -> Void) {
        guard epub.hasOpenBook, epub.window?.isVisible == true else { completion(); return }
        if epub.prepareToLeave() { completion() }
    }

    private func recordEPUB(_ book: EPUBBook, record: EPUBReadingRecord, opened: Bool) {
        guard !suppressedEPUBPaths.contains(record.path) else { return }
        do {
            _ = try reader.readingListStore.upsert(path: record.path, progress: record.location?.progress ?? 0,
                sourceAnchor: record.location.flatMap { book.chapterIndex(for: $0.chapterHref) } ?? 0,
                lastOpenedAt: opened ? record.lastOpenedAt : nil)
            try reader.readingListStore.save()
            refreshHome()
        } catch { reportSaveFailure(error) }
    }

    func openDocument() {
        let urls: [URL]?
        if let chooseFiles { urls = chooseFiles() }
        else {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
            panel.message = "打开本机文档 · TXT / Markdown / EPUB / JSON / 配置文件"
            urls = panel.runModal() == .OK ? panel.urls : nil
        }
        guard let urls, !urls.isEmpty else { return }
        openURLs(urls)
    }

    func openURLs(_ urls: [URL]) {
        let epubURLs = urls.filter { $0.pathExtension.lowercased() == "epub" }
        let textURLs = urls.filter { $0.pathExtension.lowercased() != "epub" }
        if !epubURLs.isEmpty { openEPUBs(epubURLs) }
        if !textURLs.isEmpty { reader.openURLs(textURLs) }
    }
    private func openEPUBs(_ urls: [URL]) {
        // The EPUB surface presents one book at a time. Its loader serializes
        // selection changes and captures the previous book before switching.
        for url in urls { epub.open(url) }
    }
    private func openReadingItem(_ item: ReadingListItem) {
        if URL(fileURLWithPath: item.path).pathExtension.lowercased() == "epub" {
            openURLs([URL(fileURLWithPath: item.path)])
        } else { openLocation(path: item.path, sourceAnchor: item.sourceAnchor) }
    }

    func openLocation(path: String, sourceAnchor: Int) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue, FileManager.default.isReadableFile(atPath: path) else {
            home.reportStatus("文件不存在、已移动或无法读取。请重新定位文件，或仅移除阅读记录。")
            library.reportStatus("文件不存在、已移动或无法读取。请重新定位文件，或仅移除阅读记录。")
            return
        }
        if URL(fileURLWithPath: path).pathExtension.lowercased() == "epub" {
            epub.open(URL(fileURLWithPath: path), chapterIndex: max(0, sourceAnchor))
        } else { reader.homeOpenLocation(path: path, sourceAnchor: sourceAnchor) }
    }

    private var presentedWindow: NSWindow? { epub.window?.isVisible == true ? epub.window : library.window?.isVisible == true ? library.window : home.window?.isVisible == true ? home.window : reader.window }
    func showPreferences() {
        reader.homePresentPreferences(relativeTo: presentedWindow)
        guard epub.window?.isVisible == true, epub.hasOpenBook else { return }
        let style = epub.currentStyle
        let originalTextState = reader.preferencesState
        var state = originalTextState
        state.fontSize = CGFloat(style.fontSize)
        state.readingFontName = style.fontFamily ?? "PingFang SC"
        state.readingWidth = CGFloat(style.maxWidth)
        state.readingLineSpacing = CGFloat((style.lineHeight - 1) * style.fontSize)
        switch style.theme {
        case .paper: state.themeID = .coffee; state.dark = false
        case .light: state.themeID = .classic; state.dark = false
        case .dark: state.themeID = .classic; state.dark = true
        case .black: state.themeID = .paper; state.dark = true
        }
        state.followSystem = false
        reader.preferencesController?.update(state: state)
        let enteredState = state
        reader.preferencesController?.onChange = { [weak self] state in
            guard let self else { return }
            // Preserve the text reader's own typography and theme instead of
            // overwriting them with EPUB-prefilled values; forward only global
            // non-EPUB fields that the user explicitly changed.
            var textState = originalTextState
            if state.showLineNumbers != enteredState.showLineNumbers { textState.showLineNumbers = state.showLineNumbers }
            if state.wrapping != enteredState.wrapping { textState.wrapping = state.wrapping }
            if state.readingParagraphSpacing != enteredState.readingParagraphSpacing { textState.readingParagraphSpacing = state.readingParagraphSpacing }
            if state.iconTheme != enteredState.iconTheme { textState.iconTheme = state.iconTheme }
            if state.readingRhythm != enteredState.readingRhythm { textState.readingRhythm = state.readingRhythm }
            if state.txtFontName != enteredState.txtFontName { textState.txtFontName = state.txtFontName }
            if state.writingWidth != enteredState.writingWidth { textState.writingWidth = state.writingWidth }
            if state.highlightCurrentLine != enteredState.highlightCurrentLine { textState.highlightCurrentLine = state.highlightCurrentLine }
            if state.focusDimInactiveParagraphs != enteredState.focusDimInactiveParagraphs { textState.focusDimInactiveParagraphs = state.focusDimInactiveParagraphs }
            if state.typewriterScrolling != enteredState.typewriterScrolling { textState.typewriterScrolling = state.typewriterScrolling }
            if state.autoHeadingStyling != enteredState.autoHeadingStyling { textState.autoHeadingStyling = state.autoHeadingStyling }
            if state.showInsertionCursor != enteredState.showInsertionCursor { textState.showInsertionCursor = state.showInsertionCursor }
            if state.webSearchConfig != enteredState.webSearchConfig { textState.webSearchConfig = state.webSearchConfig }
            if textState != originalTextState { self.reader.applyPreferences(textState) }

            var next = self.epub.currentStyle
            if state.fontSize != enteredState.fontSize { next.fontSize = min(72, max(8, Double(state.fontSize))) }
            if state.readingFontName != enteredState.readingFontName { next.fontFamily = state.readingFontName }
            if state.readingWidth != enteredState.readingWidth { next.maxWidth = min(1_600, max(320, Double(state.readingWidth))) }
            if state.readingLineSpacing != enteredState.readingLineSpacing || state.fontSize != enteredState.fontSize {
                next.lineHeight = min(3, max(1, 1 + Double(state.readingLineSpacing) / next.fontSize))
            }
            if state.dark != enteredState.dark || state.themeID != enteredState.themeID || state.followSystem != enteredState.followSystem {
                let dark = state.followSystem ? NSApp.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua : state.dark
                if dark { next.theme = state.themeID == .paper ? .black : .dark }
                else { next.theme = state.themeID == .coffee ? .paper : .light }
            }
            self.epub.setReadingStyle(next)
            self.refreshHome()
        }
    }
    func showReadingList() { showLibrary(scope: "pinned") }
    func showAnnotations() { reader.homePresentAnnotations(relativeTo: presentedWindow) }
    func showLibrary(scope: String? = nil) {
        saveEPUBBeforeLeaving { [weak self] in self?.presentLibrary(scope: scope) }
    }
    private func presentLibrary(scope: String?) {
        reader.homePrepareForReturn()
        if reader.documentCountForTests > 0 {
            do { try reader.homeRecordCurrentReading() } catch { reportSaveFailure(error) }
        }
        reader.window?.orderOut(nil); epub.window?.orderOut(nil); home.window?.orderOut(nil)
        refreshHome()
        if let path = reader.preferenceDefaults.string(forKey: "workspaceRoot") { library.setWorkspaceRoot(URL(fileURLWithPath: path)) }
        if let scope { library.selectScope(scope) }
        library.showWindow(nil)
    }
    func showCurrentDocument() {
        if lastDocumentWasEPUB, epub.hasOpenBook {
            epub.resumeReadingSession()
            home.window?.orderOut(nil); library.window?.orderOut(nil); reader.window?.orderOut(nil)
            epub.showWindow(nil); epub.window?.makeKeyAndOrderFront(nil); return
        }
        guard reader.documentCountForTests > 0 else { return }
        home.window?.orderOut(nil); library.window?.orderOut(nil); reader.showWindow(nil)
    }
    func chooseLibraryWorkspace() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        panel.prompt = "选择工作区"; panel.message = "浏览文件夹中的 EPUB、文本、Markdown 与配置文档。"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        selectLibraryWorkspace(url)
    }
    func selectLibraryWorkspace(_ root: URL) {
        reader.homeSetWorkspaceRoot(root)
        library.setWorkspaceRoot(root); showLibrary(scope: "workspace")
    }
    func showWorkspace() {
        if let path = reader.preferenceDefaults.string(forKey: "workspaceRoot"), FileManager.default.fileExists(atPath: path) {
            library.setWorkspaceRoot(URL(fileURLWithPath: path)); showLibrary(scope: "workspace")
        } else { chooseLibraryWorkspace() }
    }

    func quickOpen() {
        let commands = [
            QuickOpenItem(id: "command:open", title: "打开文件", subtitle: "命令 · 本机文档", isOpen: false),
            QuickOpenItem(id: "command:workspace", title: "打开工作区", subtitle: "命令 · 文件夹", isOpen: false),
            QuickOpenItem(id: "command:quotes", title: "全部摘录与批注", subtitle: "命令 · 跨文档摘录", isOpen: false),
            QuickOpenItem(id: "command:settings", title: "主题与设置", subtitle: "命令 · 阅读外观", isOpen: false),
            QuickOpenItem(id: "command:toggle-dark", title: "切换浅色 / 深色外观", subtitle: "命令 · 主题外观", isOpen: false),
            QuickOpenItem(id: "command:home", title: "返回书房", subtitle: "命令 · 首页", isOpen: false)
        ]
        picker?.close()
        let theme = reader.homeTheme
        let palette = QuickOpenPalette(window: theme.window, editor: theme.editor, text: theme.text, muted: theme.muted, accent: theme.accent, selection: theme.selection, dark: theme.dark)
        let epubItems = epubQuickItems
        let epubPaths = Set(epubItems.map(\.subtitle))
        let visibleEPUB = epub.window?.isVisible == true
        let textItems = reader.homeQuickItems.filter { !epubPaths.contains($0.subtitle) && !(visibleEPUB && $0.id.hasPrefix("command:theme-")) }
        let epubThemes = visibleEPUB ? [("paper", "暖纸"), ("light", "浅色"), ("dark", "深色"), ("black", "黑纸白字")].map {
            QuickOpenItem(id: "command:epub-theme-" + $0.0, title: "EPUB 主题：" + $0.1, subtitle: "命令 · 当前电子书", isOpen: false)
        } : []
        picker = QuickOpenController(items: epubItems + textItems + epubThemes + commands, palette: palette) { [weak self] id in self?.activateQuickItem(id) }
        picker?.present(relativeTo: presentedWindow)
    }

    func activateQuickItem(_ id: String) {
        switch id {
        case "command:open": openDocument()
        case "command:workspace": showWorkspace()
        case "command:quotes": showAnnotations()
        case "command:settings": showPreferences()
        case "command:toggle-dark": reader.toggleTheme(nil); refreshHome()
        case "command:home": showHome()
        default:
            if id.hasPrefix("command:epub-theme-"), epub.window?.isVisible == true {
                var style = epub.currentStyle
                switch String(id.dropFirst("command:epub-theme-".count)) {
                case "paper": style.theme = .paper
                case "light": style.theme = .light
                case "dark": style.theme = .dark
                case "black": style.theme = .black
                default: return
                }
                epub.setReadingStyle(style); refreshHome()
            } else if id.hasPrefix("epub:") { openURLs([URL(fileURLWithPath: String(id.dropFirst(5)))]) }
            else { reader.homeActivateQuickItem(id) }
        }
    }

    func retrySave() {
        do {
            try reader.homeRetrySave()
            try epub.saveLatestPosition()
            try epubStore.save()
            saveFailed = false; transientWarnings.removeAll()
            refreshHome()
            home.reportStatus("本机阅读记录和批注已保存。", isError: false)
            library.reportStatus("本机阅读记录和批注已保存。")
        } catch { reportSaveFailure(error) }
    }

    var epubQuickItems: [QuickOpenItem] {
        epubStore.records.filter { !suppressedEPUBPaths.contains($0.path) }.map { record in
            QuickOpenItem(id: "epub:" + record.path, title: record.title, subtitle: record.path,
                isOpen: epub.currentBook.map { canonicalEPUBPath($0.url) == record.path } ?? false)
        }
    }

    private func clearEPUBRecent() {
        let visible = epub.window?.isVisible == true
        if let book = epub.currentBook { epub.forgetCurrentBook(at: book.url) }
        do { try epubStore.removeAll(); try epubStore.save() }
        catch { reportSaveFailure(error) }
        lastDocumentWasEPUB = false
        if visible { presentHome() } else { refreshHome() }
    }

    func prepareToQuit(completion: @escaping (Bool) -> Void) {
        guard epub.prepareToLeave() else { completion(false); return }
        let approved = confirmQuit(flushEPUB: false)
        if !approved, epub.window?.isVisible == true { epub.resumeReadingSession() }
        completion(approved)
    }
    func confirmQuit(flushEPUB: Bool = true) -> Bool {
        if (flushEPUB || !epub.hasOpenBook) && !epubStore.isStorageProtected {
            do { try epub.saveLatestPosition(); try epubStore.save() }
            catch { reportSaveFailure(error); return false }
        }
        if saveFailed || reader.homeHasPendingMetadata {
            do {
                try reader.homeRetrySave()
                saveFailed = false; transientWarnings.removeAll()
            } catch {
                reader.window?.orderOut(nil)
                library.window?.orderOut(nil)
                refreshHome()
                home.showWindow(nil)
                reportSaveFailure(error)
                return false
            }
        }
        return reader.confirmQuit()
    }

    func remove(_ item: ReadingListItem) {
        let removedCurrentEPUB = epub.currentBook.map { canonicalEPUBPath($0.url) == canonicalEPUBPath(URL(fileURLWithPath: item.path)) } ?? false
        do {
            if URL(fileURLWithPath: item.path).pathExtension.lowercased() == "epub" {
                suppressedEPUBPaths.insert(canonicalEPUBPath(URL(fileURLWithPath: item.path)))
                epub.forgetCurrentBook(at: URL(fileURLWithPath: item.path))
                if removedCurrentEPUB { lastDocumentWasEPUB = false }
                try epubStore.remove(URL(fileURLWithPath: item.path))
                // Prepare both pending removals before writing either store, so
                // retrying a failed save cannot leave the library item behind.
                do { try reader.homeRemoveReading(item) }
                catch { try? epubStore.save(); throw error }
                try epubStore.save()
            } else {
                try reader.homeRemoveReading(item)
            }
            refreshHome()
            home.reportStatus("已移除阅读记录，原文件仍保留。", isError: false)
        }
        catch { reportSaveFailure(error); refreshHome() }
        if removedCurrentEPUB, home.window?.isVisible != true, library.window?.isVisible != true { presentHome() }
    }

    func relocate(_ item: ReadingListItem, to url: URL? = nil) {
        if URL(fileURLWithPath: item.path).pathExtension.lowercased() == "epub" {
            relocateEPUB(item, to: url); return
        }
        let destination: URL
        if let url { destination = url }
        else {
            let panel = NSOpenPanel()
            panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
            panel.prompt = "重新定位"; panel.message = "为“\(URL(fileURLWithPath: item.path).lastPathComponent)”选择移动后的原文件，阅读从第 1 行开始，批注保留。"
            guard panel.runModal() == .OK, let url = panel.url else { return }
            destination = url
        }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: destination.path, isDirectory: &isDirectory),
              !isDirectory.boolValue, FileManager.default.isReadableFile(atPath: destination.path) else {
            home.reportStatus("请选择可读取的原文件，文件夹或不存在的路径无法用于重新定位。")
            return
        }
        do { try reader.homeRelocateReading(item, to: destination); refreshHome(); home.reportStatus("文件位置已更新。", isError: false) }
        catch {
            let failure = error as NSError
            if failure.domain == "Qingyue.Home" && failure.code == 3 { reportSaveFailure(error) }
            else { home.reportStatus("文件位置未更新：\(error.localizedDescription)") }
            refreshHome()
        }
    }

    private func relocateEPUB(_ item: ReadingListItem, to url: URL?) {
        let destination: URL
        if let url { destination = url }
        else {
            let panel = NSOpenPanel(); panel.canChooseDirectories = false; panel.allowsMultipleSelection = false
            panel.prompt = "重新定位"; panel.message = "选择移动后的 EPUB 文件；新位置会重新建立阅读记录。"
            guard panel.runModal() == .OK, let selected = panel.url else { return }; destination = selected
        }
        guard destination.pathExtension.lowercased() == "epub" else { home.reportStatus("请选择 EPUB 文件。"); return }
        guard canonicalEPUBPath(destination) != canonicalEPUBPath(URL(fileURLWithPath: item.path)) else { return }
        // Validate before changing metadata. Source bytes are never modified.
        do {
            _ = try EPUBBook.open(destination)
            try epub.saveLatestPosition()
            try epubStore.save()
            epub.forgetCurrentBook(at: URL(fileURLWithPath: item.path))
            try reader.homeRemoveReading(item)
            suppressedEPUBPaths.insert(canonicalEPUBPath(URL(fileURLWithPath: item.path)))
            try epubStore.remove(URL(fileURLWithPath: item.path)); try epubStore.save()
            epub.open(destination)
        } catch { home.reportStatus("文件位置未更新：\(error.localizedDescription)"); refreshHome() }
    }

    private func documentActivated() {
        saveEPUBBeforeLeaving { [weak self] in self?.presentTextDocument() }
    }
    private func presentTextDocument() {
        lastDocumentWasEPUB = false
        epub.window?.orderOut(nil)
        home.followLatestReading()
        home.window?.orderOut(nil)
        library.window?.orderOut(nil)
        reader.showWindow(nil)
        do { try reader.homeRecordCurrentReading() } catch { reportSaveFailure(error) }
        NSApp.activate(ignoringOtherApps: true)
        refreshHome()
    }

    private func reportSaveFailure(_ error: Error) {
        saveFailed = true
        let message = "本机记录保存失败，改动仍保留在内存：\(error.localizedDescription)"
        transientWarnings = [message]
        home.reportStatus(message)
        library.reportStatus(message)
    }

    func refreshHome() {
        // Home and library use existing metadata; no document text is loaded
        // merely to navigate to either surface.
        let value = snapshot()
        home.apply(snapshot: value)
        library.apply(snapshot: value)
    }
}
