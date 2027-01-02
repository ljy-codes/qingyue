import AppKit

/// Exercises the actual shared menus and coordinator with an independent EPUB,
/// including a dirty text tab that must never receive EPUB commands.
@main
struct EPUBIntegrationWorkflowTests {
    private static var checks = 0

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-epub-integration-\(UUID().uuidString)")
        let suite = "qingyue-epub-integration-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "recoveryEnabled")
        defer {
            NSApplication.shared.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: root)
        }
        let bookURL = try fixture(in: root)
        let bookBytes = try Data(contentsOf: bookURL)
        let textURL = root.appendingPathComponent("隐藏的文本.txt")
        let text = "这是不能被 EPUB 快捷键修改或保存的文本。\n"
        try Data(text.utf8).write(to: textURL)
        let support = root.appendingPathComponent("Support")
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("coordinator startup") { !coordinator.reader.isRestoringForTests }
        coordinator.presentInitialWindowIfNeeded()
        try expect(coordinator.home.window?.isVisible == true && coordinator.reader.window?.isVisible != true && coordinator.epub.window?.isVisible != true, "launch without a document presents the home")
        coordinator.openURLs([textURL])
        try wait("text tab opens") { coordinator.reader.documentCountForTests == 1 }
        coordinator.presentInitialWindowIfNeeded()
        try expect(coordinator.reader.window?.isVisible == true && coordinator.home.window?.isVisible == false, "launch completion preserves a text document opened by an earlier event")
        let reader = coordinator.reader
        let dirtyText = text + "尚未保存的修改。\n"
        reader.editor.string = dirtyText
        reader.active?.file.text = dirtyText
        try expect(reader.active?.file.isDirty == true, "the hidden-tab fixture has genuine unsaved changes")

        coordinator.openURLs([bookURL])
        try wait("EPUB becomes visible") { coordinator.epub.window?.isVisible == true }
        drainLayout()
        coordinator.presentInitialWindowIfNeeded()
        try expect(coordinator.epub.window?.isVisible == true && coordinator.home.window?.isVisible == false, "launch completion preserves an EPUB opened by an earlier event")
        try expect(reader.window?.isVisible == false && coordinator.home.window?.isVisible == false, "opening an EPUB presents only its dedicated reader")
        try expect(reader.documentCountForTests == 1, "EPUB opening does not create a text tab")

        let applicationTarget = NSObject()
        let menus = ReaderMenus(reader: reader, applicationTarget: applicationTarget, aboutAction: NSSelectorFromString("description"))
        let save = try menuItem(#selector(ReaderWindow.saveDocument(_:)), in: menus.mainMenu)
        let close = try menuItem(#selector(ReaderWindow.closeCurrent(_:)), in: menus.mainMenu)
        try expect(reader.validateMenuItem(save) && save.title == "保存阅读位置", "the actual save menu describes EPUB position persistence")
        try expect(reader.validateMenuItem(close) && close.title == "关闭 EPUB", "the actual close menu stays available for the EPUB window")
        let blocked: [Selector] = [
            #selector(ReaderWindow.saveAs(_:)), #selector(ReaderWindow.saveAllDocuments(_:)),
            #selector(ReaderWindow.renameCurrentDocument(_:)), #selector(ReaderWindow.closeAllTabs(_:)),
            #selector(ReaderWindow.closeOtherDocuments(_:)), #selector(ReaderWindow.undoEdit(_:)),
            #selector(ReaderWindow.formatDocument(_:)), #selector(ReaderWindow.showFind(_:)),
            #selector(ReaderWindow.exportReadingHTML(_:)), #selector(ReaderWindow.exportReadingPDF(_:)),
            #selector(ReaderWindow.printCurrentDocument(_:)), #selector(ReaderWindow.copyReadingFull(_:)),
            #selector(ReaderWindow.copyReadingPlain(_:)), #selector(ReaderWindow.copyMarkdownSource(_:)),
            #selector(ReaderWindow.reloadDocument(_:))
        ]
        for action in blocked {
            try expect(!reader.validateMenuItem(try menuItem(action, in: menus.mainMenu)), "EPUB disables hidden-text command \(NSStringFromSelector(action))")
        }
        for action in [#selector(ReaderWindow.openDocument(_:)), #selector(ReaderWindow.quickOpen(_:)), #selector(ReaderWindow.showPreferences(_:)), #selector(ReaderWindow.showReadingList(_:))] {
            try expect(reader.validateMenuItem(try menuItem(action, in: menus.mainMenu)), "EPUB retains global navigation \(NSStringFromSelector(action))")
        }

        for action in [#selector(ReaderWindow.copyCurrentPath(_:)), #selector(ReaderWindow.revealCurrentFile(_:)),
                       #selector(ReaderWindow.increaseFont(_:)), #selector(ReaderWindow.decreaseFont(_:)),
                       #selector(ReaderWindow.toggleTheme(_:)), #selector(ReaderWindow.changeReadingWidth(_:))] {
            try expect(reader.validateMenuItem(try menuItem(action, in: menus.mainMenu)), "EPUB enables its own safe command \(NSStringFromSelector(action))")
        }
        let initialStyle = coordinator.epub.currentStyle
        reader.increaseFont(nil)
        try expect(coordinator.epub.currentStyle.fontSize == initialStyle.fontSize + 1, "the shared font shortcut changes EPUB typography")
        reader.decreaseFont(nil)
        reader.toggleTheme(nil)
        try expect(coordinator.epub.currentStyle.theme != initialStyle.theme, "the shared theme action changes the visible EPUB")
        let widthItem = NSMenuItem(); widthItem.tag = 520
        reader.changeReadingWidth(widthItem)
        try expect(coordinator.epub.currentStyle.maxWidth == 520 && reader.active?.file.text == dirtyText, "EPUB width commands preserve the hidden editor")
        coordinator.epub.setReadingStyle(initialStyle)
        let initialTextPreferences = reader.preferencesState
        coordinator.showPreferences()
        var epubPreferences = reader.preferencesState
        epubPreferences.fontSize = 22; epubPreferences.readingFontName = "Songti SC"
        epubPreferences.readingWidth = 840; epubPreferences.readingLineSpacing = 12
        epubPreferences.readingRhythm = .still; epubPreferences.followSystem = false
        epubPreferences.dark = false; epubPreferences.themeID = .coffee
        reader.preferencesController?.onChange?(epubPreferences)
        try expect(coordinator.epub.currentStyle.fontSize == 22 && coordinator.epub.currentStyle.fontFamily == "Songti SC" && coordinator.epub.currentStyle.maxWidth == 840, "preferences apply typography to the active EPUB")
        try expect(coordinator.epub.currentStyle.theme == .paper, "preferences apply an explicit paper appearance to EPUB")
        try expect(reader.preferencesState.fontSize == initialTextPreferences.fontSize && reader.preferencesState.followSystem == initialTextPreferences.followSystem && reader.preferencesState.themeID == initialTextPreferences.themeID, "applying EPUB preferences does not overwrite the text reader's typography or theme preferences")
        var customStyle = coordinator.epub.currentStyle
        customStyle.fontSize = 48; customStyle.maxWidth = 960; customStyle.lineHeight = 2.1
        coordinator.epub.setReadingStyle(customStyle)
        coordinator.showPreferences()
        var unrelatedPreferences = reader.preferencesState
        unrelatedPreferences.fontSize = 48; unrelatedPreferences.readingWidth = 960
        unrelatedPreferences.readingLineSpacing = CGFloat((customStyle.lineHeight - 1) * customStyle.fontSize)
        unrelatedPreferences.readingFontName = customStyle.fontFamily ?? "PingFang SC"
        unrelatedPreferences.themeID = .classic; unrelatedPreferences.dark = true; unrelatedPreferences.followSystem = false
        reader.preferencesController?.onChange?(unrelatedPreferences)
        try expect(coordinator.epub.currentStyle.fontSize == 48 && coordinator.epub.currentStyle.maxWidth == 960 && coordinator.epub.currentStyle.lineHeight == 2.1, "an appearance-only preference preserves EPUB custom width and large typography")
        coordinator.showPreferences()
        var blackPreferences = reader.preferencesState
        blackPreferences.fontSize = 48; blackPreferences.readingWidth = 960
        blackPreferences.readingLineSpacing = CGFloat((customStyle.lineHeight - 1) * customStyle.fontSize)
        blackPreferences.readingFontName = customStyle.fontFamily ?? "PingFang SC"
        blackPreferences.themeID = .paper; blackPreferences.dark = true; blackPreferences.followSystem = false
        reader.preferencesController?.onChange?(blackPreferences)
        try expect(coordinator.epub.currentStyle.theme == .black && coordinator.epub.currentStyle.fontSize == 48, "preferences dark paper theme maps to EPUB black-on-white")
        coordinator.activateQuickItem("command:epub-theme-black")
        try expect(coordinator.epub.currentStyle.theme == .black, "quick-open supports switching EPUB to black-on-white")
        coordinator.activateQuickItem("command:epub-theme-light")
        try expect(coordinator.epub.currentStyle.theme == .light && coordinator.epub.currentStyle.fontSize == 48, "quick-open theme commands change the visible EPUB while preserving typography")
        reader.preferencesController?.window?.orderOut(nil)
        coordinator.epub.setReadingStyle(initialStyle)
        coordinator.epub.goToChapter(1)
        drainLayout()
        let activePopup = coordinator.epub.window?.contentView.flatMap { descendants($0).compactMap { $0 as? NSPopUpButton }.first }
        try expect(activePopup?.indexOfSelectedItem == 1, "chapter navigation remains active after repeated typography changes")
        try expect(coordinator.epub.window?.isVisible == true, "preferences preserve the visible EPUB context")
        try expect(NSApp.sendAction(save.action!, to: save.target, from: save), "the real save menu dispatches through its configured target")
        try expect(coordinator.epub.currentRecord?.location?.chapterIndex == 1, "save captures the current EPUB chapter immediately")
        try expect(coordinator.snapshot().documents[bookURL.path]?.locationLabel?.contains("第二章") == true, "the active publication snapshot retains its chapter title")
        let quickItem = try require(coordinator.epubQuickItems.first { $0.id == "epub:" + bookURL.path }, "EPUB metadata supplies its quick-open item")
        try expect(quickItem.title == "集成测试书" && quickItem.isOpen, "quick open keeps the metadata title and active state even for an EPUB in recent paths")
        coordinator.library.apply(snapshot: coordinator.snapshot())
        coordinator.library.selectType("epub")
        coordinator.library.setQuery("集成测试书")
        try expect(coordinator.library.visiblePaths == [bookURL.path], "the EPUB type filter searches the publication title")
        coordinator.library.selectType("code"); coordinator.library.setQuery("")
        try expect(!coordinator.library.visiblePaths.contains(bookURL.path), "EPUB is excluded from code and configuration files")
        coordinator.library.selectType("epub"); coordinator.library.selectScope("workspace"); coordinator.library.setWorkspaceRoot(root)
        try wait("EPUB workspace scan completes") { coordinator.library.visiblePaths.contains(bookURL.path) }
        try expect(coordinator.library.visiblePaths == [bookURL.path], "workspace browsing includes EPUB publications")
        coordinator.library.selectScope("recent"); coordinator.library.selectType("all")
        let chapter = try require(coordinator.epub.currentBook?.spine.last?.href, "the book has a final chapter")
        let savedChapter = EPUBReadingStore(supportDirectory: support).record(for: bookURL)?.location?.chapterHref
        try expect(savedChapter == chapter, "save persists the EPUB chapter instead of the hidden text (saved: \(savedChapter ?? "nil"), expected: \(chapter))")
        try expect(try Data(contentsOf: textURL) == Data(text.utf8) && reader.active?.file.isDirty == true, "EPUB save preserves the dirty hidden tab and its original bytes")
        var openRequests = 0
        coordinator.chooseFiles = { openRequests += 1; return nil }
        reader.openDocument(nil)
        try expect(openRequests == 1 && coordinator.epub.window?.isVisible == true && reader.documentCountForTests == 1, "the global open action uses the coordinator and cancel preserves the EPUB")
        reader.showPreferences(nil)
        let settings = try require(reader.preferencesController?.window, "the real EPUB settings action opens its auxiliary window")
        try expect(settings.isVisible && reader.validateMenuItem(close), "the close command is available while EPUB settings is open")
        // Activation is prohibited in this isolated AppKit executable. Supply the
        // actual front window to the same routing method used by the menu callback.
        coordinator.closeEPUBContext(frontWindow: settings)
        try expect(!settings.isVisible && coordinator.epub.window?.isVisible == true && reader.window?.isVisible == false, "close dismisses the front auxiliary window and preserves the EPUB context")
        try expect(NSApp.sendAction(close.action!, to: close.target, from: close), "the real close menu dispatches through its configured target")
        try wait("EPUB close returns home") { coordinator.home.window?.isVisible == true && coordinator.epub.window?.isVisible == false }
        try expect(reader.documentCountForTests == 1 && reader.active?.file.text == dirtyText, "EPUB close keeps the hidden dirty text tab intact")
        let homeContent = try require(coordinator.home.window?.contentView, "home has content")
        let homeFields = descendants(homeContent).compactMap { ($0 as? NSTextField)?.stringValue }
        try expect(homeFields.contains("集成测试书"), "the visible home uses the publication metadata title")
        try expect(homeFields.filter { $0.contains("第 2 / 2 节") }.count >= 2, "home hero and preview both display the EPUB section position")
        try expect(homeFields.filter { $0.contains("第 2 / 2 节") && $0.contains("第二章") }.count >= 2, "closing EPUB retains the chapter title in both the home hero and preview")
        let continueButton = try require(descendants(homeContent).compactMap { $0 as? NSButton }.first { $0.identifier?.rawValue == "HomeContinue" }, "the home has its actual continue-reading button")
        continueButton.performClick(nil)
        try wait("the actual continue button reopens EPUB") { coordinator.epub.window?.isVisible == true }
        drainLayout()
        let popup = try require(coordinator.epub.window?.contentView.flatMap { descendants($0).compactMap { $0 as? NSPopUpButton }.first }, "EPUB has a chapter selector")
        try expect(popup.indexOfSelectedItem == 1 && reader.window?.isVisible == false, "home continue restores the saved EPUB chapter")

        // Select an EPUB from the text reader's real recent/quick-open route.
        reader.editor.string = text; reader.active?.file.text = text
        coordinator.openURLs([textURL])
        try wait("switch back to the existing text tab") { reader.window?.isVisible == true && coordinator.epub.window?.isVisible == false }
        try expect(reader.validateMenuItem(save) && save.title == "保存" && reader.validateMenuItem(close) && close.title == "关闭当前标签", "menu labels and targets return to text-tab behavior after switching documents")
        reader.handleQuickOpenSelection("path:" + bookURL.path)
        try wait("quick-open path displays EPUB") { coordinator.epub.window?.isVisible == true }
        try expect(reader.window?.isVisible == false, "quick-open does not bring the hidden text window over the EPUB")
        reader.showReadingList(nil)
        try wait("EPUB menu opens the file library") { coordinator.library.window?.isVisible == true && coordinator.epub.window?.isVisible == false }
        coordinator.showCurrentDocument()
        try expect(coordinator.epub.window?.isVisible == true && reader.window?.isVisible == false, "the current-document route returns from the library to the EPUB")

        let item = try require(reader.homeReadings.first { $0.path == bookURL.path }, "the shared reading list contains the EPUB")
        drainLayout()
        let epubText = try require(coordinator.epub.window?.contentView.flatMap { descendants($0).compactMap { $0 as? NSTextView }.first }, "EPUB has a real scrollable text view")
        let epubScroll = try require(epubText.enclosingScrollView, "EPUB text has its real scroll view")
        epubScroll.contentView.scroll(to: NSPoint(x: 0, y: 500))
        epubScroll.reflectScrolledClipView(epubScroll.contentView)
        try expect(epubScroll.contentView.bounds.minY > 0, "a real EPUB scroll queues a debounced position save before removal")
        coordinator.remove(item)
        try expect(!coordinator.epub.hasOpenBook && coordinator.epubStore.record(for: bookURL) == nil, "removal detaches the active EPUB before deleting its persisted record")
        try expect(!reader.homeReadings.contains { $0.path == bookURL.path } && coordinator.home.window?.isVisible == true, "removal leaves a usable home without the removed item")
        try coordinator.epub.saveLatestPosition()
        try coordinator.epubStore.save()
        drainLayout(0.8)
        try expect(coordinator.epubStore.record(for: bookURL) == nil, "pending layout and debounced save callbacks cannot recreate a removed EPUB record")
        try expect(try Data(contentsOf: bookURL) == bookBytes, "removing an EPUB record preserves the original publication")

        coordinator.openURLs([bookURL])
        drainLayout()
        let oldItem = try require(reader.homeReadings.first { $0.path == bookURL.path }, "reopening explicitly recreates a removed reading item")
        let invalid = root.appendingPathComponent("无效替代.epub")
        try Data("invalid archive".utf8).write(to: invalid)
        coordinator.relocate(oldItem, to: invalid)
        try expect(coordinator.epub.currentBook?.url == bookURL && coordinator.epubStore.record(for: bookURL) != nil, "invalid relocation preserves the current EPUB and its record")
        let movedURL = root.appendingPathComponent("移动后的测试书.epub")
        try FileManager.default.moveItem(at: bookURL, to: movedURL)
        coordinator.relocate(oldItem, to: movedURL)
        drainLayout()
        try expect(coordinator.epub.currentBook?.url == movedURL && coordinator.epub.window?.isVisible == true, "relocating the active EPUB opens the validated destination")
        try expect(coordinator.epubStore.record(for: bookURL) == nil && coordinator.epubStore.record(for: movedURL) != nil, "relocation leaves only the new EPUB memory path")
        try expect(!reader.homeReadings.contains { $0.path == bookURL.path } && reader.homeReadings.contains { $0.path == movedURL.path }, "relocation updates the shared home and library list")
        try expect(try Data(contentsOf: movedURL) == bookBytes, "relocation preserves the publication bytes")
        var quitResult: Bool?
        coordinator.prepareToQuit { quitResult = $0 }
        try wait("quit persistence completes") { quitResult != nil }
        try expect(quitResult == true, "closing, removing and relocating EPUBs leave no stale-record quit failure")
        try verifyFailedRemoval(root: root, defaults: defaults, bookURL: movedURL)
        try verifyProtectedStorage(root: root, defaults: defaults, bookURL: movedURL)
        try verifyCancelledQuitAfterDiscard(root: root, defaults: defaults, bookURL: movedURL)
        try verifyColdMetadata(root: root, defaults: defaults, bookURL: movedURL)
        try verifyClearRecent(root: root, defaults: defaults, bookURL: movedURL)
        print("EPUBIntegrationWorkflowTests: \(checks) checks passed")
    }

    private static func verifyCancelledQuitAfterDiscard(root: URL, defaults: UserDefaults, bookURL: URL) throws {
        let support = root.appendingPathComponent("CancelledQuitSupport")
        let bytes = try Data(contentsOf: bookURL)
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("cancelled-quit startup") { !coordinator.reader.isRestoringForTests }
        coordinator.openURLs([bookURL]); drainLayout()
        coordinator.epub.goToChapter(0)
        try coordinator.epub.saveLatestPosition(); try coordinator.epubStore.save()
        let savedStyle = coordinator.epub.currentStyle
        let memory = support.appendingPathComponent("EpubReading.json")
        let previous = support.appendingPathComponent("EpubReading.previous.json")
        let savedBytes = try Data(contentsOf: memory)
        var reportedErrors: [Error] = []
        coordinator.epub.onError = { reportedErrors.append($0) }
        try FileManager.default.moveItem(at: memory, to: previous)
        try FileManager.default.createDirectory(at: memory, withIntermediateDirectories: false)
        var confirmations = 0
        coordinator.epub.onConfirmDiscardProgress = { _ in confirmations += 1; return true }
        coordinator.epub.adjustFontSize(by: 4)
        coordinator.epub.goToChapter(1)
        // A second quit guard deterministically cancels after the EPUB discard,
        // matching cancellation of the hidden text editor's close confirmation.
        coordinator.reader.modalDepth = 1
        var approved: Bool?
        coordinator.prepareToQuit { approved = $0 }
        coordinator.reader.modalDepth = 0
        try expect(!reportedErrors.isEmpty, "the injected EPUB style write failure is reported without an interactive test alert")
        try expect(confirmations == 1 && approved == false, "a later quit guard cancels after the EPUB progress was explicitly discarded")
        try expect(coordinator.epub.window?.isVisible == true, "cancelled application quit keeps the EPUB reading window available")
        try expect(coordinator.epub.currentRecord?.location?.chapterIndex == 0 && coordinator.epub.currentStyle == savedStyle, "cancelled quit resumes the last saved chapter and typography instead of discarded progress")
        try expect(try Data(contentsOf: previous) == savedBytes, "discard and cancelled quit preserve the last saved progress bytes")
        try FileManager.default.removeItem(at: memory)
        try FileManager.default.moveItem(at: previous, to: memory)
        coordinator.epub.goToChapter(1)
        try coordinator.epub.saveLatestPosition(); try coordinator.epubStore.save()
        try expect(EPUBReadingStore(supportDirectory: support).record(for: bookURL)?.location?.chapterIndex == 1, "reading and immediate saving work again after cancelled quit")
        drainLayout(0.8)
        try expect(EPUBReadingStore(supportDirectory: support).record(for: bookURL)?.location?.chapterIndex == 1, "old layout and delayed callbacks cannot restore discarded progress after cancelled quit")
        try expect(try Data(contentsOf: bookURL) == bytes, "discard and cancelled quit preserve the original publication")
        coordinator.epub.window?.orderOut(nil)
    }

    private static func verifyClearRecent(root: URL, defaults: UserDefaults, bookURL: URL) throws {
        let support = root.appendingPathComponent("ClearRecentSupport")
        let bytes = try Data(contentsOf: bookURL)
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("clear-recent startup") { !coordinator.reader.isRestoringForTests }
        coordinator.openURLs([bookURL]); drainLayout()
        let text = try require(coordinator.epub.window?.contentView.flatMap { descendants($0).compactMap { $0 as? NSTextView }.first }, "clear-recent fixture has its native reading view")
        let scroll = try require(text.enclosingScrollView, "clear-recent fixture has its native scroll view")
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 500))
        scroll.reflectScrolledClipView(scroll.contentView)
        try expect(scroll.contentView.bounds.minY > 0, "scrolling queues a position save before clear-recent")
        coordinator.reader.clearRecent(nil)
        try expect(!coordinator.epub.hasOpenBook && coordinator.epubStore.records.isEmpty, "clear-recent detaches the publication and clears its reading memory")
        try expect(coordinator.home.window?.isVisible == true, "clearing memory returns the visible EPUB to a usable home")
        drainLayout(0.8)
        try expect(EPUBReadingStore(supportDirectory: support).records.isEmpty, "pending save callbacks cannot recreate cleared EPUB memory")
        try expect(coordinator.reader.homeReadings.contains { $0.path == bookURL.path }, "clearing recent memory preserves the separately managed reading list")
        try expect(try Data(contentsOf: bookURL) == bytes, "clearing recent memory preserves the original publication")
        coordinator.home.window?.orderOut(nil)
    }

    private static func verifyProtectedStorage(root: URL, defaults: UserDefaults, bookURL: URL) throws {
        let support = root.appendingPathComponent("ProtectedStorageSupport")
        let original = EPUBReadingStore(supportDirectory: support)
        _ = try original.open(url: bookURL, fingerprint: EPUBBook.open(bookURL).fingerprint, title: "只读测试", author: "测试")
        try original.save()
        let url = support.appendingPathComponent("EpubReading.json")
        let bytes = try Data(contentsOf: url)
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("protected-store startup") { !coordinator.reader.isRestoringForTests }
        try expect(coordinator.epubStore.isStorageProtected, "unreadable saved progress remains protected")
        coordinator.openURLs([bookURL]); drainLayout()
        try expect(coordinator.epub.hasOpenBook, "a protected progress file still permits reading a publication")
        coordinator.showLibrary()
        try expect(coordinator.library.window?.isVisible == true && coordinator.epub.window?.isVisible == false, "protected progress cannot trap navigation to the library")
        coordinator.showCurrentDocument(); coordinator.epub.window?.performClose(nil)
        try expect(coordinator.home.window?.isVisible == true, "protected progress permits closing the EPUB")
        coordinator.showCurrentDocument()
        var result: Bool?
        coordinator.prepareToQuit { result = $0 }
        try expect(result == true, "protected progress permits a normal application quit")
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        try expect(try Data(contentsOf: url) == bytes, "navigation and quit preserve the unreadable original progress file")
        coordinator.home.window?.orderOut(nil); coordinator.epub.window?.orderOut(nil); coordinator.library.window?.orderOut(nil)
    }

    private static func verifyColdMetadata(root: URL, defaults: UserDefaults, bookURL: URL) throws {
        let support = root.appendingPathComponent("ColdMetadataSupport")
        let first = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("cold metadata startup") { !first.reader.isRestoringForTests }
        first.openURLs([bookURL]); drainLayout(); first.epub.goToChapter(1); drainLayout()
        try first.epub.saveLatestPosition(); try first.epubStore.save()
        first.epub.window?.orderOut(nil)
        let cold = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("cold metadata reload") { !cold.reader.isRestoringForTests }
        let document = try require(cold.snapshot().documents[bookURL.path], "cold home retains the publication document")
        try expect(document.locationLabel?.contains("第 2 / 2 节") == true && document.locationLabel?.contains("节内") == true, "cold home uses persisted chapter metadata without opening the EPUB")
        try expect(document.locationLabel?.contains("第二章") == true, "cold home retains the same chapter title after reloading reading memory")
        try expect(!cold.epub.hasOpenBook, "cold home metadata does not parse or open the publication")
    }

    private static func verifyFailedRemoval(root: URL, defaults: UserDefaults, bookURL: URL) throws {
        let support = root.appendingPathComponent("FailedRemovalSupport")
        let coordinator = ReadingHomeCoordinator(supportDirectory: support, defaults: defaults)
        try wait("failed-removal coordinator startup") { !coordinator.reader.isRestoringForTests }
        coordinator.openURLs([bookURL]); drainLayout()
        let item = try require(coordinator.reader.homeReadings.first { $0.path == bookURL.path }, "failed-removal fixture has a shared reading item")
        let close = NSMenuItem(title: "关闭当前标签", action: #selector(ReaderWindow.closeCurrent(_:)), keyEquivalent: "w")
        try expect(coordinator.reader.documentCountForTests == 0 && coordinator.reader.validateMenuItem(close), "EPUB close is available even when no text tab has ever been opened")
        coordinator.reader.saveDocument(nil)
        let memoryURL = support.appendingPathComponent("EpubReading.json")
        let previousURL = support.appendingPathComponent("EpubReading.previous.json")
        try FileManager.default.moveItem(at: memoryURL, to: previousURL)
        try FileManager.default.createDirectory(at: memoryURL, withIntermediateDirectories: false)
        coordinator.remove(item)
        try expect(!coordinator.epub.hasOpenBook && !coordinator.reader.homeReadings.contains { $0.path == item.path }, "a failed metadata save retains the pending removal in both stores")
        try expect(!coordinator.confirmQuit(), "unresolved EPUB metadata failures block quitting")
        try FileManager.default.removeItem(at: memoryURL)
        try FileManager.default.moveItem(at: previousURL, to: memoryURL)
        coordinator.retrySave()
        let shared = ReadingListStore(root: support); _ = shared.load()
        try expect(EPUBReadingStore(supportDirectory: support).record(for: bookURL) == nil && shared.item(for: bookURL.path) == nil, "retry completes the original removal in both persisted stores")
        try expect(coordinator.confirmQuit(), "retrying a failed removal releases the quit guard")
    }

    private static func fixture(in root: URL) throws -> URL {
        let directory = root.appendingPathComponent("EPUBFixture")
        func write(_ path: String, _ text: String) throws {
            let url = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: url)
        }
        try write("mimetype", "application/epub+zip")
        try write("META-INF/container.xml", """
        <?xml version="1.0"?><container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """)
        try write("OPS/book.opf", """
        <?xml version="1.0"?><package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id"><metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:identifier id="id">qingyue-integration-fixture</dc:identifier><dc:title>集成测试书</dc:title><dc:creator>测试作者</dc:creator><dc:language>zh</dc:language></metadata><manifest><item id="nav" href="nav.xhtml" media-type="application/xhtml+xml" properties="nav"/><item id="one" href="one.xhtml" media-type="application/xhtml+xml"/><item id="two" href="two.xhtml" media-type="application/xhtml+xml"/></manifest><spine><itemref idref="one"/><itemref idref="two"/></spine></package>
        """)
        try write("OPS/nav.xhtml", """
        <html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><head><title>目录</title></head><body><nav epub:type="toc"><ol><li><a href="one.xhtml">第一章</a></li><li><a href="two.xhtml">第二章</a></li></ol></nav></body></html>
        """)
        for (index, name) in ["one", "two"].enumerated() {
            let paragraphs = (0..<100).map { "<p>第 \(index + 1) 章第 \($0 + 1) 段：这是独立生成的中文集成测试正文，用于验证实际的窗口、菜单和阅读记忆。</p>" }.joined()
            try write("OPS/\(name).xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>第 \(index + 1) 章</title></head><body><h1>第 \(index + 1) 章</h1>\(paragraphs)</body></html>")
        }
        let archive = root.appendingPathComponent("集成测试.epub")
        for arguments in [["-q", "-0", archive.path, "mimetype"], ["-q", "-r", "-X", archive.path, "META-INF", "OPS"]] {
            let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            process.arguments = arguments; process.currentDirectoryURL = directory
            try process.run(); process.waitUntilExit()
            try expect(process.terminationStatus == 0, "the independent EPUB fixture archives successfully")
        }
        return archive
    }

    private static func menuItem(_ action: Selector, in menu: NSMenu) throws -> NSMenuItem {
        for item in menu.items {
            if item.action == action { return item }
            if let child = item.submenu, let found = try? menuItem(action, in: child) { return found }
        }
        throw failure("Missing actual menu action: \(NSStringFromSelector(action))")
    }
    private static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func wait(_ description: String, until predicate: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 12)
        while !predicate() {
            guard Date() < deadline else { throw failure("Timed out: " + description) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func drainLayout(_ duration: TimeInterval = 0.2) {
        var queueDrained = false
        DispatchQueue.main.async { queueDrained = true }
        let deadline = Date(timeIntervalSinceNow: duration)
        let timeout = Date(timeIntervalSinceNow: max(5, duration))
        while Date() < deadline || (!queueDrained && Date() < timeout) {
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    private static func failure(_ message: String) -> NSError { NSError(domain: "EPUBIntegrationWorkflowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}
