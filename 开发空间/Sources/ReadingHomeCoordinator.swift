import AppKit

/// Testable navigation shared by the application delegate and the homepage.
/// Only successful document activation changes the visible main window.
final class ReadingHomeCoordinator {
    let reader: ReaderWindow
    let home: ReadingHomeWindow
    let library: ReadingLibraryWindow
    var chooseFiles: (() -> [URL]?)?
    private let supportDirectory: URL
    private var picker: QuickOpenController?
    private var transientWarnings: [String] = []
    private var saveFailed = false

    init(supportDirectory: URL? = nil, defaults: UserDefaults? = nil) {
        let scope = ReaderDefaults.resolvedSupportDirectory(supportDirectory)
        self.supportDirectory = scope ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("LightReader")
        let reader = ReaderWindow(supportDirectory: scope, defaults: defaults, createsInitialDocument: false)
        self.reader = reader
        library = ReadingLibraryWindow(defaults: reader.preferenceDefaults)
        home = ReadingHomeWindow(supportDirectory: self.supportDirectory, defaults: reader.preferenceDefaults, snapshotProvider: {
            ReadingHomeSnapshot(items: reader.homeReadings, annotations: reader.homeAnnotations, theme: reader.homeTheme, warnings: reader.homeWarnings)
        })
        home.snapshotProvider = { [weak self] in self?.snapshot() ?? ReadingHomeSnapshot() }
        home.onOpenFile = { [weak self] in self?.openDocument() }
        home.onOpenItem = { [weak self] item in self?.openLocation(path: item.path, sourceAnchor: item.sourceAnchor) }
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
        library.onOpenItem = { [weak self] in self?.openLocation(path: $0.path, sourceAnchor: $0.sourceAnchor) }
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
        ReadingHomeSnapshot(items: reader.homeReadings, annotations: reader.homeAnnotations,
                            theme: reader.homeTheme, warnings: reader.homeWarnings + transientWarnings, unavailablePaths: reader.homeUnavailablePaths, currentTitle: reader.homeCurrentTitle, openDocumentText: reader.homeOpenDocumentText)
    }

    func showHome() {
        reader.homePrepareForReturn()
        if reader.documentCountForTests > 0 {
            do { try reader.homeRecordCurrentReading() } catch { reportSaveFailure(error) }
        }
        reader.window?.orderOut(nil)
        library.window?.orderOut(nil)
        refreshHome()
        home.showWindow(nil)
    }

    func openDocument() {
        let urls: [URL]?
        if let chooseFiles { urls = chooseFiles() }
        else {
            let panel = NSOpenPanel()
            panel.allowsMultipleSelection = true; panel.canChooseDirectories = false
            panel.message = "打开本机文本文件 · TXT / JSON / YAML / Markdown / 配置文件"
            urls = panel.runModal() == .OK ? panel.urls : nil
        }
        guard let urls, !urls.isEmpty else { return }
        reader.openURLs(urls)
    }

    func openURLs(_ urls: [URL]) { reader.openURLs(urls) }

    func openLocation(path: String, sourceAnchor: Int) {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
              !isDirectory.boolValue, FileManager.default.isReadableFile(atPath: path) else {
            home.reportStatus("文件不存在、已移动或无法读取。请重新定位文件，或仅移除阅读记录。")
            library.reportStatus("文件不存在、已移动或无法读取。请重新定位文件，或仅移除阅读记录。")
            return
        }
        reader.homeOpenLocation(path: path, sourceAnchor: sourceAnchor)
    }

    private var presentedWindow: NSWindow? { library.window?.isVisible == true ? library.window : home.window?.isVisible == true ? home.window : reader.window }
    func showPreferences() { reader.homePresentPreferences(relativeTo: presentedWindow) }
    func showReadingList() { showLibrary(scope: "pinned") }
    func showAnnotations() { reader.homePresentAnnotations(relativeTo: presentedWindow) }
    func showLibrary(scope: String? = nil) {
        reader.homePrepareForReturn()
        if reader.documentCountForTests > 0 {
            do { try reader.homeRecordCurrentReading() } catch { reportSaveFailure(error) }
        }
        reader.window?.orderOut(nil); home.window?.orderOut(nil)
        refreshHome()
        if let path = reader.preferenceDefaults.string(forKey: "workspaceRoot") { library.setWorkspaceRoot(URL(fileURLWithPath: path)) }
        if let scope { library.selectScope(scope) }
        library.showWindow(nil)
    }
    func showCurrentDocument() {
        guard reader.documentCountForTests > 0 else { return }
        home.window?.orderOut(nil); library.window?.orderOut(nil); reader.showWindow(nil)
    }
    func chooseLibraryWorkspace() {
        let panel = NSOpenPanel(); panel.canChooseFiles = false; panel.canChooseDirectories = true; panel.allowsMultipleSelection = false
        panel.prompt = "选择工作区"; panel.message = "浏览文件夹中的文本、Markdown 与配置文档。"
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
        picker = QuickOpenController(items: reader.homeQuickItems + commands, palette: palette) { [weak self] id in
            guard let self else { return }
            switch id {
            case "command:open": self.openDocument()
            case "command:workspace": self.showWorkspace()
            case "command:quotes": self.showAnnotations()
            case "command:settings": self.showPreferences()
            case "command:toggle-dark": self.reader.toggleTheme(nil); self.refreshHome()
            case "command:home": self.showHome()
            default: self.reader.homeActivateQuickItem(id)
            }
        }
        picker?.present(relativeTo: presentedWindow)
    }

    func retrySave() {
        do {
            try reader.homeRetrySave()
            saveFailed = false; transientWarnings.removeAll()
            refreshHome()
            home.reportStatus("本机阅读记录和批注已保存。", isError: false)
            library.reportStatus("本机阅读记录和批注已保存。")
        } catch { reportSaveFailure(error) }
    }

    func confirmQuit() -> Bool {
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
        do { try reader.homeRemoveReading(item); refreshHome(); home.reportStatus("已移除阅读记录，原文件与摘录仍保留。", isError: false) }
        catch { reportSaveFailure(error); refreshHome() }
    }

    func relocate(_ item: ReadingListItem, to url: URL? = nil) {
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

    private func documentActivated() {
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
