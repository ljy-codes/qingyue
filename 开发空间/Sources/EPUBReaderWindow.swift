import AppKit
import Foundation
import ImageIO

/// A native, read-only EPUB surface. Only local publication text and images are
/// rendered; chapter links stay inside the book and scripts are never evaluated.
final class EPUBReaderWindow: NSWindowController, NSWindowDelegate, NSTextViewDelegate {
    let store: EPUBReadingStore

    private(set) var currentBook: EPUBBook?
    private(set) var currentRecord: EPUBReadingRecord?
    private var chapterIndex = 0
    private var textView: NSTextView!
    private var scrollView: NSScrollView!
    private var chapterPopup: NSPopUpButton!
    private var titleField: NSTextField!
    private var progressField: NSTextField!
    private var statusField: NSTextField!
    private var previousButton: NSButton!
    private var nextButton: NSButton!
    private var anchors: [String: Int] = [:]
    private var renderRevision = 0
    private var awaitingLayout = false
    private var pendingLayoutCompletion: (revision: Int, finish: () -> Void)?
    private var isLayingOut = false
    private var pendingSave: DispatchWorkItem?
    private var isClosing = false
    private struct ChapterDestination {
        let title: String
        let href: String
        let depth: Int
    }
    private var chapterDestinations: [ChapterDestination] = []
    private var selectedDestination: String?
    private var discardedProgress = false
    var currentStyle: EPUBReadingStyle { currentRecord?.style ?? EPUBReadingStyle() }

    var hasOpenBook: Bool { currentBook != nil }
    var onDidOpen: ((EPUBBook, EPUBReadingRecord) -> Void)?
    var onRecordChange: ((EPUBBook, EPUBReadingRecord) -> Void)?
    var onReturnHome: (() -> Void)?
    var onOpenDocument: (() -> Void)?
    var onClose: (() -> Void)?
    var onError: ((Error) -> Void)?
    var onConfirmDiscardProgress: ((Error) -> Bool)?

    init(store: EPUBReadingStore) {
        self.store = store
        let style: NSWindow.StyleMask = [.titled, .closable, .miniaturizable, .resizable]
        let screen = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = NSWindow.contentRect(forFrameRect: screen, styleMask: style).size
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0,
            width: min(1080, size.width), height: min(760, size.height)),
            styleMask: style, backing: .buffered, defer: false)
        window.title = "轻阅 · EPUB"
        window.isReleasedWhenClosed = false
        window.contentMinSize = NSSize(width: 620, height: 440)
        super.init(window: window)
        window.delegate = self
        buildInterface()
        if !window.setFrameUsingName("EPUBReaderWindow") { window.center() }
        window.setFrameAutosaveName("EPUBReaderWindow")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit { pendingSave?.cancel(); NotificationCenter.default.removeObserver(self) }

    private func buildInterface() {
        guard let content = window?.contentView else { return }
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let root = NSStackView()
        root.orientation = .vertical
        root.spacing = 0
        root.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(root)
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            root.topAnchor.constraint(equalTo: content.topAnchor),
            root.bottomAnchor.constraint(equalTo: content.bottomAnchor)
        ])

        let bar = NSStackView()
        bar.orientation = .horizontal
        bar.alignment = .centerY
        bar.spacing = 8
        bar.edgeInsets = NSEdgeInsets(top: 10, left: 14, bottom: 10, right: 14)
        bar.setHuggingPriority(.required, for: .vertical)
        root.addArrangedSubview(bar)

        let home = NSButton(title: "书房", target: self, action: #selector(returnHome))
        home.bezelStyle = .texturedRounded
        bar.addArrangedSubview(home)
        let open = NSButton(title: "打开 EPUB…", target: self, action: #selector(openDocument))
        open.bezelStyle = .texturedRounded
        bar.addArrangedSubview(open)
        let separator = NSBox(); separator.boxType = .separator; separator.setContentHuggingPriority(.required, for: .horizontal)
        separator.widthAnchor.constraint(equalToConstant: 1).isActive = true; bar.addArrangedSubview(separator)

        chapterPopup = NSPopUpButton(frame: .zero, pullsDown: false)
        chapterPopup.target = self; chapterPopup.action = #selector(chapterChanged(_:))
        chapterPopup.widthAnchor.constraint(greaterThanOrEqualToConstant: 190).isActive = true
        chapterPopup.widthAnchor.constraint(lessThanOrEqualToConstant: 380).isActive = true
        chapterPopup.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        chapterPopup.setAccessibilityLabel("EPUB 目录")
        bar.addArrangedSubview(chapterPopup)
        previousButton = NSButton(title: "‹", target: self, action: #selector(previousChapter))
        previousButton.keyEquivalent = "["
        previousButton.keyEquivalentModifierMask = [.command]
        previousButton.toolTip = "上一节（⌘[）"; previousButton.setAccessibilityLabel("上一节")
        bar.addArrangedSubview(previousButton)
        nextButton = NSButton(title: "›", target: self, action: #selector(nextChapter))
        nextButton.keyEquivalent = "]"
        nextButton.keyEquivalentModifierMask = [.command]
        nextButton.toolTip = "下一节（⌘]）"; nextButton.setAccessibilityLabel("下一节")
        bar.addArrangedSubview(nextButton)
        titleField = NSTextField(labelWithString: "打开一本 EPUB 开始阅读")
        titleField.font = .systemFont(ofSize: 16, weight: .semibold)
        titleField.lineBreakMode = .byTruncatingMiddle
        titleField.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        bar.addArrangedSubview(titleField)
        let gap = NSView(); gap.setContentHuggingPriority(.init(1), for: .horizontal); bar.addArrangedSubview(gap)
        progressField = NSTextField(labelWithString: "")
        progressField.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        progressField.textColor = .secondaryLabelColor
        bar.addArrangedSubview(progressField)
        let typography = NSButton(title: "排版", target: self, action: #selector(showTypography(_:)))
        typography.bezelStyle = .texturedRounded
        typography.setAccessibilityLabel("EPUB 排版设置")
        bar.addArrangedSubview(typography)

        scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.setContentHuggingPriority(.init(1), for: .vertical)
        textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 800, height: 1))
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = true
        textView.importsGraphics = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.minSize = .zero
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        // This reader owns the document's width and height. AppKit's implicit
        // width reflow can clamp a clip view before windowDidResize captures
        // its position, especially when the first glyph is a tall image.
        textView.autoresizingMask = []
        textView.drawsBackground = false
        textView.delegate = self
        textView.setAccessibilityLabel("EPUB 阅读区")
        textView.textContainerInset = NSSize(width: 20, height: 24)
        textView.font = .systemFont(ofSize: 20)
        textView.textColor = .labelColor
        textView.textContainer?.widthTracksTextView = false
        textView.textContainer?.containerSize = NSSize(width: 760, height: CGFloat.greatestFiniteMagnitude)
        scrollView.documentView = textView
        root.addArrangedSubview(scrollView)

        statusField = NSTextField(labelWithString: "EPUB 为只读排版，阅读位置保存在本机。")
        statusField.font = .systemFont(ofSize: 11)
        statusField.textColor = .secondaryLabelColor
        statusField.lineBreakMode = .byTruncatingTail
        statusField.maximumNumberOfLines = 1
        statusField.setContentHuggingPriority(.required, for: .vertical)
        let footer = NSStackView()
        footer.orientation = .vertical; footer.alignment = .leading; footer.spacing = 0
        let rule = NSBox(); rule.boxType = .separator
        footer.addArrangedSubview(rule)
        rule.widthAnchor.constraint(equalTo: footer.widthAnchor).isActive = true
        let statusRow = NSStackView(views: [statusField])
        statusRow.orientation = .horizontal; statusRow.alignment = .centerY
        statusRow.edgeInsets = NSEdgeInsets(top: 6, left: 14, bottom: 6, right: 14)
        footer.addArrangedSubview(statusRow)
        statusRow.widthAnchor.constraint(equalTo: footer.widthAnchor).isActive = true
        footer.setHuggingPriority(.required, for: .vertical)
        root.addArrangedSubview(footer)
        footer.widthAnchor.constraint(equalTo: root.widthAnchor).isActive = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(boundsChanged(_:)), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
    }

    func open(_ url: URL, chapterIndex requestedIndex: Int? = nil) {
        guard url.isFileURL else { report(EPUBError.unsupported("仅支持本地 EPUB 文件")); return }
        do {
            let book = try EPUBBook.open(url)
            if currentBook != nil, !prepareToLeave() { return }
            let record = try store.open(url: url, fingerprint: book.fingerprint, title: book.title, author: book.author)
            currentBook = book
            currentRecord = record
            selectedDestination = nil; discardedProgress = false
            chapterIndex = max(0, min(book.spine.count - 1,
                requestedIndex ?? record.location.flatMap { book.chapterIndex(for: $0.chapterHref) } ?? 0))
            applyStyle(record.style)
            reloadChapter(restore: requestedIndex == nil)
            onDidOpen?(book, record)
        } catch { report(error) }
    }

    private func reloadChapter(restore: Bool, fragment: String? = nil) {
        guard let book = currentBook, book.spine.indices.contains(chapterIndex) else { return }
        do {
            pendingSave?.cancel()
            renderRevision += 1
            pendingLayoutCompletion = nil
            awaitingLayout = false
            let revision = renderRevision
            let savedLocation = restore ? currentRecord?.location : nil
            let chapter = book.spine[chapterIndex]
            let source = try book.readResource(chapter.href)
            let rendered = EPUBChapterRenderer.render(source, book: book, chapter: chapter,
                style: currentRecord?.style ?? EPUBReadingStyle())
            isLayingOut = true
            awaitingLayout = true
            textView.textStorage?.setAttributedString(rendered.text)
            anchors = rendered.anchors
            titleField.stringValue = book.title
            rebuildChapterPicker(book)
            previousButton.isEnabled = chapterIndex > 0
            nextButton.isEnabled = chapterIndex + 1 < book.spine.count
            statusField.stringValue = store.isStorageProtected ? "阅读记忆受保护，本次进度不会写入；原记录已保留，可正常关闭。" :
                (book.author.isEmpty ? "只读 EPUB · 阅读位置保存在本机" : "\(book.author) · 只读 EPUB · 阅读位置保存在本机")
            if !book.warnings.isEmpty { statusField.stringValue += " · " + book.warnings.joined(separator: "；") }
            window?.contentView?.layoutSubtreeIfNeeded()
            layoutDocument()
            scrollView.contentView.scroll(to: .zero)
            scrollView.reflectScrolledClipView(scrollView.contentView)
            isLayingOut = false
            // Usually the enclosing stack settles on the next run loop. A
            // synchronous save or leave action must be able to finish it now.
            pendingLayoutCompletion = (revision, { [weak self] in
                guard let self, self.renderRevision == revision else { return }
                self.isLayingOut = true
                self.window?.contentView?.layoutSubtreeIfNeeded()
                self.layoutDocument()
                if let fragment { self.scrollToFragment(fragment) }
                else if let location = savedLocation,
                        book.chapterIndex(for: location.chapterHref) == self.chapterIndex {
                    self.restoreLocation(location)
                }
                self.isLayingOut = false
                self.awaitingLayout = false
                self.updateProgress()
                self.window?.makeFirstResponder(self.textView)
            })
            DispatchQueue.main.async { [weak self] in
                self?.finishPendingLayout(for: revision)
            }
            updateProgress()
        } catch { report(error) }
    }

    private func finishPendingLayout(for revision: Int? = nil) {
        guard let pending = pendingLayoutCompletion,
              revision == nil || pending.revision == revision else { return }
        // Consume before running so an old queued callback cannot restore a
        // previously captured position, or consume a newer chapter's layout.
        pendingLayoutCompletion = nil
        pending.finish()
    }

    private func layoutDocument() {
        guard let container = textView.textContainer, let manager = textView.layoutManager else { return }
        let width = max(1, scrollView.contentSize.width)
        let inset = max(24, (width - CGFloat(currentRecord?.style.maxWidth ?? 760)) / 2)
        textView.textContainerInset = NSSize(width: inset, height: 30)
        textView.setFrameSize(NSSize(width: width, height: max(1, textView.frame.height)))
        container.containerSize = NSSize(width: max(1, width - inset * 2), height: CGFloat.greatestFiniteMagnitude)
        if let storage = textView.textStorage {
            storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, _, _ in
                guard let attachment = value as? NSTextAttachment, let image = attachment.image,
                      image.size.width > 0, image.size.height > 0 else { return }
                let imageWidth = min(image.size.width, max(1, width - inset * 2 - 12))
                attachment.bounds = NSRect(x: 0, y: 0, width: imageWidth,
                    height: imageWidth * image.size.height / image.size.width)
            }
            manager.invalidateLayout(forCharacterRange: NSRange(location: 0, length: storage.length), actualCharacterRange: nil)
        }
        manager.ensureLayout(for: container)
        let height = max(scrollView.contentSize.height, manager.usedRect(for: container).maxY + 60)
        textView.setFrameSize(NSSize(width: width, height: height))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    func windowDidResize(_ notification: Notification) {
        guard currentBook != nil, !isLayingOut else { return }
        let offset = visibleTextOffset()
        let fraction = currentScrollFraction()
        let insideImage = visiblePositionIsInsideImage()
        isLayingOut = true
        layoutDocument()
        if insideImage { restoreFraction(fraction) }
        else { restoreAnchor(at: offset, fraction: fraction) }
        isLayingOut = false
        updateProgress()
    }

    private func visiblePositionIsInsideImage() -> Bool {
        guard let storage = textView.textStorage, let container = textView.textContainer,
              let manager = textView.layoutManager else { return false }
        let visibleY = scrollView.contentView.bounds.minY
        var inside = false
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, stop in
            guard value is NSTextAttachment else { return }
            let glyphs = manager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            var rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
            rect.origin.y += textView.textContainerOrigin.y
            if visibleY >= rect.minY && visibleY < rect.maxY {
                inside = true
                stop.pointee = true
            }
        }
        return inside
    }

    private func restoreLocation(_ location: EPUBReadingLocation) {
        if location.fraction <= 0.0001 || location.fraction >= 0.9999 {
            restoreFraction(location.fraction); return
        }
        let text = textView.string as NSString
        if let offset = location.textOffset, offset >= 0, offset < text.length {
            let sample = text.substring(with: NSRange(location: offset, length: min(400, text.length - offset)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if location.quote.map({ sample.hasPrefix($0) }) ?? true {
                restoreAnchor(at: offset, fraction: location.fraction); return
            }
        }
        if let quote = location.quote, !quote.isEmpty {
            let range = text.range(of: quote)
            if range.location != NSNotFound { restoreAnchor(at: range.location, fraction: location.fraction); return }
        }
        restoreFraction(location.fraction)
    }

    private func restoreAnchor(at offset: Int, fraction: Double) {
        // Every visible point within a tall image has the same character
        // offset.  Its text anchor would restore the image's top, losing the
        // reader's position inside it; the saved scroll fraction retains it.
        if let storage = textView.textStorage, offset >= 0, offset < storage.length,
           storage.attribute(.attachment, at: offset, effectiveRange: nil) is NSTextAttachment {
            restoreFraction(fraction)
        } else { scrollToTextOffset(offset) }
    }

    private func restoreFraction(_ fraction: Double) {
        let maxY = max(0, scrollView.documentView!.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: maxY * CGFloat(min(1, max(0, fraction)))))
        scrollView.reflectScrolledClipView(scrollView.contentView)
        updateProgress()
    }

    @objc private func chapterChanged(_ sender: NSPopUpButton) {
        guard let item = sender.selectedItem, chapterDestinations.indices.contains(item.tag) else { return }
        navigate(to: chapterDestinations[item.tag].href)
    }

    @objc private func previousChapter() { goToChapter(chapterIndex - 1) }
    @objc private func nextChapter() { goToChapter(chapterIndex + 1) }

    private func rebuildChapterPicker(_ book: EPUBBook) {
        var navEntries: [(destination: ChapterDestination, spineIndex: Int)] = []
        var coveredSpines = Set<Int>()
        func collect(_ items: [EPUBNavigationItem], depth: Int) {
            for item in items {
                if let spineIndex = book.chapterIndex(for: item.href) {
                    navEntries.append((ChapterDestination(title: item.title, href: item.href, depth: depth), spineIndex))
                    coveredSpines.insert(spineIndex)
                }
                collect(item.children, depth: depth + 1)
            }
        }
        collect(book.navigation, depth: 0)
        // Interleave unlisted spine pages (e.g. cover / front matter / split pages)
        // at their natural reading-order positions instead of dumping them after the end.
        let unlisted = book.spine.enumerated().filter { !coveredSpines.contains($0.offset) }
        var nextUnlisted = 0
        chapterDestinations = []
        for entry in navEntries {
            while nextUnlisted < unlisted.count && unlisted[nextUnlisted].offset < entry.spineIndex {
                let page = unlisted[nextUnlisted].element
                chapterDestinations.append(ChapterDestination(title: page.title, href: page.href, depth: 0))
                nextUnlisted += 1
            }
            chapterDestinations.append(entry.destination)
        }
        while nextUnlisted < unlisted.count {
            let page = unlisted[nextUnlisted].element
            chapterDestinations.append(ChapterDestination(title: page.title, href: page.href, depth: 0))
            nextUnlisted += 1
        }
        chapterPopup.removeAllItems()
        for (index, destination) in chapterDestinations.enumerated() {
            // addItems(withTitles:) removes earlier equal titles. An explicit
            // menu item preserves every TOC destination, including duplicates.
            let item = NSMenuItem(title: destination.title, action: nil, keyEquivalent: "")
            item.tag = index; item.representedObject = destination.href
            item.indentationLevel = min(10, destination.depth)
            chapterPopup.menu?.addItem(item)
        }
        let selected = chapterDestinations.firstIndex { $0.href == selectedDestination } ??
            chapterDestinations.firstIndex { book.chapterIndex(for: $0.href) == chapterIndex }
        if let selected { chapterPopup.selectItem(at: selected) }
    }

    private func navigate(to href: String) {
        guard let book = currentBook, let index = book.chapterIndex(for: href) else { return }
        do { try saveLatestPosition() } catch { report(error); return }
        selectedDestination = href
        let fragment = href.split(separator: "#", maxSplits: 1).dropFirst().first.map(String.init)
        if index == chapterIndex {
            if let fragment { scrollToFragment(fragment) } else { restoreFraction(0) }
            rebuildChapterPicker(book); updateProgress(); window?.makeFirstResponder(textView)
        } else { chapterIndex = index; reloadChapter(restore: false, fragment: fragment) }
    }

    func goToChapter(_ index: Int) {
        guard let book = currentBook, book.spine.indices.contains(index), index != chapterIndex else { return }
        do { try saveLatestPosition() } catch { report(error); return }
        selectedDestination = nil
        chapterIndex = index; reloadChapter(restore: false)
    }

    /// Forgetting a library record must also stop future close/quit callbacks
    /// from recreating that record or trying to save a book that was removed.
    func forgetCurrentBook(at url: URL) {
        guard currentBook?.url.resolvingSymlinksInPath().standardizedFileURL ==
                url.resolvingSymlinksInPath().standardizedFileURL else { return }
        pendingSave?.cancel(); pendingSave = nil
        renderRevision += 1; awaitingLayout = false; pendingLayoutCompletion = nil
        currentBook = nil; currentRecord = nil; anchors = [:]; chapterIndex = 0
        selectedDestination = nil; discardedProgress = false; chapterDestinations = []
        isLayingOut = true
        textView.textStorage?.setAttributedString(NSAttributedString(string: ""))
        chapterPopup.removeAllItems(); previousButton.isEnabled = false; nextButton.isEnabled = false
        titleField.stringValue = "打开一本 EPUB 开始阅读"; progressField.stringValue = ""
        isLayingOut = false
        window?.orderOut(nil)
    }

    @objc private func boundsChanged(_ note: Notification) {
        updateProgress()
        guard !isLayingOut, !awaitingLayout, currentBook != nil, !store.isStorageProtected else { return }
        pendingSave?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do { try self.saveLatestPosition(); try self.store.save() } catch { self.report(error) }
        }
        pendingSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    private func updateProgress() {
        guard let book = currentBook else { progressField.stringValue = ""; return }
        let height = max(1, scrollView.documentView?.frame.height ?? 1)
        let visible = scrollView.contentView.bounds
        let fraction = min(1, max(0, Double(visible.minY / max(1, height - visible.height))))
        let progress = readingProgress(book: book, fraction: fraction)
        progressField.stringValue = "\(Int((progress * 100).rounded()))% · \(chapterIndex + 1)/\(book.spine.count)"
    }

    private func currentScrollFraction() -> Double {
        let maximum = max(1, textView.frame.height - scrollView.contentView.bounds.height)
        return min(1, max(0, Double(scrollView.contentView.bounds.minY / maximum)))
    }

    func saveLatestPosition() throws {
        guard currentBook != nil, !discardedProgress else { return }
        finishPendingLayout()
        guard let book = currentBook, !awaitingLayout else { return }
        pendingSave?.cancel()
        let height = max(1, scrollView.documentView?.frame.height ?? 1)
        let visible = scrollView.contentView.bounds
        let fraction = min(1, max(0, Double(visible.minY / max(1, height - visible.height))))
        let progress = readingProgress(book: book, fraction: fraction)
        let offset = visibleTextOffset()
        let quote = visibleQuote(at: offset)
        let location = EPUBReadingLocation(chapterHref: book.spine[chapterIndex].href,
            textOffset: offset, quote: quote, fraction: fraction, progress: progress,
            chapterIndex: chapterIndex, chapterCount: book.spine.count, chapterTitle: book.spine[chapterIndex].title)
        try store.updateLocation(location, for: book.url, fingerprint: book.fingerprint)
        currentRecord = store.record(for: book.url)
        if let record = currentRecord { onRecordChange?(book, record) }
    }

    private func readingProgress(book: EPUBBook, fraction: Double) -> Double {
        // A final short page is already fully visible without any scrolling.
        let finalPageVisible = chapterIndex == book.spine.count - 1 &&
            textView.frame.height <= scrollView.contentView.bounds.height + 1
        return finalPageVisible ? 1 : (Double(chapterIndex) + fraction) / Double(max(1, book.spine.count))
    }

    private func visibleTextOffset() -> Int {
        guard let container = textView.textContainer, let manager = textView.layoutManager,
              manager.numberOfGlyphs > 0 else { return 0 }
        let origin = textView.textContainerOrigin
        let point = NSPoint(x: 0, y: max(0, scrollView.contentView.bounds.minY - origin.y))
        let glyph = manager.glyphIndex(for: point, in: container)
        return manager.characterIndexForGlyph(at: min(glyph, manager.numberOfGlyphs - 1))
    }

    private func visibleQuote(at offset: Int) -> String? {
        let ns = textView.string as NSString
        guard ns.length > 0 else { return nil }
        let start = min(max(0, offset), ns.length - 1)
        let range = ns.rangeOfComposedCharacterSequences(for: NSRange(location: start, length: min(180, ns.length - start)))
        return String(ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines).prefix(180))
    }

    private func scrollToTextOffset(_ offset: Int) {
        let length = (textView.string as NSString).length
        if length > 0, offset >= length { restoreFraction(1); return }
        guard let container = textView.textContainer, let manager = textView.layoutManager,
              offset >= 0, offset < length else { restoreFraction(0); return }
        let glyphs = manager.glyphRange(forCharacterRange: NSRange(location: offset, length: 1), actualCharacterRange: nil)
        let rect = manager.boundingRect(forGlyphRange: glyphs, in: container)
        let maxY = max(0, textView.frame.height - scrollView.contentView.bounds.height)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: min(maxY, max(0, rect.minY + textView.textContainerOrigin.y))))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    private func scrollToFragment(_ fragment: String) {
        let decoded = fragment.removingPercentEncoding ?? fragment
        if let offset = anchors[decoded] { scrollToTextOffset(offset) }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let book = currentBook else { return true }
        let reference = (link as? URL)?.absoluteString ?? (link as? String) ?? ""
        do {
            let href = try book.resolve(reference, relativeTo: book.spine[chapterIndex].href)
            guard let index = book.chapterIndex(for: href) else {
                statusField.stringValue = "此链接指向阅读顺序之外的内容。"; return true
            }
            _ = index
            navigate(to: href)
        } catch { statusField.stringValue = "此链接无法在本机 EPUB 内打开。" }
        return true
    }

    func captureAndSave(completion: @escaping (Result<Void, Error>) -> Void) {
        do { try saveLatestPosition(); if !store.isStorageProtected { try store.save() }; completion(.success(())) }
        catch { completion(.failure(error)) }
    }

    /// Returning to a window after an explicit discard starts at the saved
    /// position, so the discarded screen cannot leak back into reading memory.
    func resumeReadingSession() {
        guard discardedProgress, let book = currentBook else { return }
        do {
            let record = try store.record(for: book.url) ?? store.open(url: book.url,
                fingerprint: book.fingerprint, title: book.title, author: book.author)
            currentRecord = record
            chapterIndex = record.location.flatMap { book.chapterIndex(for: $0.chapterHref) } ?? 0
            selectedDestination = nil
            discardedProgress = false
            applyStyle(record.style)
            reloadChapter(restore: true)
            onRecordChange?(book, record)
        } catch { report(error) }
    }

    /// A protected original is never overwritten and must not trap the reader
    /// inside this window. Ordinary write failures still give an explicit choice.
    func prepareToLeave() -> Bool {
        pendingSave?.cancel(); pendingSave = nil
        guard currentBook != nil else { return true }
        if discardedProgress { return true }
        if store.isStorageProtected { return true }
        do { try saveLatestPosition(); try store.save(); return true }
        catch {
            let discard: Bool
            if let confirmation = onConfirmDiscardProgress { discard = confirmation(error) }
            else {
                let alert = NSAlert()
                alert.messageText = "本次阅读进度尚未保存"
                alert.informativeText = error.localizedDescription + "\n可以放弃本次进度并继续，或取消后重试。"
                alert.addButton(withTitle: "放弃本次进度并继续")
                alert.addButton(withTitle: "取消")
                discard = alert.runModal() == .alertFirstButtonReturn
            }
            if discard {
                store.discardUnsavedChanges()
                discardedProgress = true
                if let book = currentBook { currentRecord = store.record(for: book.url) }
            }
            return discard
        }
    }

    private func applyStyle(_ style: EPUBReadingStyle) {
        let size = CGFloat(style.fontSize)
        textView?.font = EPUBTypography.font(style, size: size)
        textView?.textColor = EPUBTypography.foreground(style.theme)
        let isDarkAppearance = style.theme == .dark || style.theme == .black
        window?.appearance = NSAppearance(named: isDarkAppearance ? .darkAqua : .aqua)
        let background = EPUBTypography.background(style.theme)
        window?.backgroundColor = background
        window?.contentView?.layer?.backgroundColor = background.cgColor
    }

    func setReadingStyle(_ style: EPUBReadingStyle) {
        guard let book = currentBook else { return }
        do {
            try saveLatestPosition()
            try store.updateStyle(style, for: book.url, fingerprint: book.fingerprint)
            currentRecord = store.record(for: book.url)
            applyStyle(style); reloadChapter(restore: true)
            if !store.isStorageProtected { try store.save() }
            if let record = currentRecord { onRecordChange?(book, record) }
        } catch { report(error) }
    }

    func adjustFontSize(by delta: Double) {
        var style = currentStyle; style.fontSize = min(72, max(8, style.fontSize + delta)); setReadingStyle(style)
    }
    func toggleTheme() {
        var style = currentStyle
        style.theme = (style.theme == .dark || style.theme == .black) ? .paper : .dark
        setReadingStyle(style)
    }
    func setReadingWidth(_ width: Double) {
        var style = currentStyle; style.maxWidth = min(1_600, max(320, width)); setReadingStyle(style)
    }

    @objc private func showTypography(_ sender: NSButton) {
        let menu = NSMenu()
        func option(_ title: String, _ change: (inout EPUBReadingStyle) -> Void) {
            var style = currentStyle; change(&style)
            let item = NSMenuItem(title: title, action: #selector(selectTypography(_:)), keyEquivalent: "")
            item.target = self; item.representedObject = style
            item.state = style == currentStyle ? .on : .off
            menu.addItem(item)
        }
        option("增大字号") { $0.fontSize = min(72, $0.fontSize + 2) }
        option("减小字号") { $0.fontSize = max(8, $0.fontSize - 2) }
        menu.addItem(.separator())
        for (label, theme) in [("暖纸", EPUBReadingTheme.paper), ("浅色", .light), ("深色", .dark), ("黑纸白字", .black)] {
            option(label) { $0.theme = theme }
        }
        menu.addItem(.separator())
        for (label, family) in [("系统字体", Optional<String>.none), ("宋体", "Songti SC"), ("苹方", "PingFang SC")] {
            option(label) { $0.fontFamily = family }
        }
        menu.addItem(.separator())
        for width in [560.0, 760, 960] { option("版心 \(Int(width))") { $0.maxWidth = width } }
        for height in [1.4, 1.8, 2.2] { option("行距 \(height)") { $0.lineHeight = height } }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 3), in: sender)
    }
    @objc private func selectTypography(_ sender: NSMenuItem) {
        if let style = sender.representedObject as? EPUBReadingStyle { setReadingStyle(style) }
    }

    private func report(_ error: Error) { onError?(error) }
    @objc private func returnHome() { onReturnHome?() }
    @objc private func openDocument() { onOpenDocument?() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        prepareToLeave()
    }
    func windowWillClose(_ notification: Notification) {
        guard !isClosing else { return }; isClosing = true; onClose?(); isClosing = false
    }
}

struct EPUBRenderedChapter {
    let text: NSAttributedString
    let anchors: [String: Int]
}

private enum EPUBTypography {
    static func font(_ style: EPUBReadingStyle, size: CGFloat? = nil, traits: NSFontTraitMask = []) -> NSFont {
        let size = size ?? CGFloat(style.fontSize)
        let plain = style.fontFamily.flatMap { family in
            NSFont(name: family, size: size) ?? NSFontManager.shared.font(withFamily: family, traits: [], weight: 5, size: size)
        } ?? NSFont.systemFont(ofSize: size)
        return traits.isEmpty ? plain : NSFontManager.shared.convert(plain, toHaveTrait: traits)
    }
    static func foreground(_ theme: EPUBReadingTheme) -> NSColor {
        switch theme {
        case .black: return NSColor(calibratedWhite: 0.96, alpha: 1)
        case .dark: return NSColor(calibratedWhite: 0.87, alpha: 1)
        case .paper, .light: return NSColor(calibratedWhite: 0.16, alpha: 1)
        }
    }
    static func background(_ theme: EPUBReadingTheme) -> NSColor {
        switch theme {
        case .paper: return NSColor(calibratedRed: 0.97, green: 0.95, blue: 0.89, alpha: 1)
        case .light: return NSColor(calibratedWhite: 0.99, alpha: 1)
        case .dark: return NSColor(calibratedWhite: 0.12, alpha: 1)
        case .black: return NSColor(calibratedWhite: 0.0, alpha: 1)
        }
    }
    static func codeBackground(_ theme: EPUBReadingTheme) -> NSColor {
        switch theme {
        case .black: return NSColor(calibratedWhite: 0.11, alpha: 1)
        case .dark: return NSColor(calibratedWhite: 0.19, alpha: 1)
        case .paper, .light: return NSColor(calibratedWhite: 0.91, alpha: 1)
        }
    }
}

/// This parser builds native text runs rather than evaluating HTML. Images are
/// resolved against the manifest and loaded from the immutable archive only.
private final class EPUBChapterRenderer: NSObject, XMLParserDelegate {
    private let book: EPUBBook
    private let chapter: EPUBChapter
    private let style: EPUBReadingStyle
    private let output = NSMutableAttributedString()
    private var anchors: [String: Int] = [:]
    private var skipDepth = 0
    private var attributes: [[NSAttributedString.Key: Any]] = []
    private var base: [NSAttributedString.Key: Any]
    private var imageCount = 0
    private struct ImageRequest {
        let offset: Int
        let reference: String?
        let alt: String?
        let attributes: [NSAttributedString.Key: Any]
    }
    private var images: [ImageRequest] = []
    private var nodeCount = 0
    private var depth = 0
    private var refused = false
    private var preDepth = 0
    private var lists: [Int?] = []
    private static let blocks: Set<String> = ["p", "div", "section", "article", "h1", "h2", "h3", "h4", "h5", "h6", "li", "blockquote", "tr", "figure", "figcaption", "pre", "hr"]

    init(book: EPUBBook, chapter: EPUBChapter, style: EPUBReadingStyle) {
        self.book = book; self.chapter = chapter; self.style = style
        let paragraph = NSMutableParagraphStyle()
        paragraph.paragraphSpacing = CGFloat(style.fontSize * 0.55)
        paragraph.lineSpacing = CGFloat(style.fontSize * max(0, style.lineHeight - 1) * 0.5)
        base = [.font: EPUBTypography.font(style),
                .foregroundColor: EPUBTypography.foreground(style.theme), .paragraphStyle: paragraph]
        super.init()
    }

    static func render(_ data: Data, book: EPUBBook, chapter: EPUBChapter, style: EPUBReadingStyle) -> EPUBRenderedChapter {
        let renderer = EPUBChapterRenderer(book: book, chapter: chapter, style: style)
        guard let decoded = try? EPUBXML.normalizedSource(data) else {
            return EPUBRenderedChapter(text: NSAttributedString(string: "此页的编码或实体声明不受支持。", attributes: renderer.base), anchors: [:])
        }
        let parser = XMLParser(data: Data(decoded.utf8))
        parser.delegate = renderer
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        if !parser.parse() {
            if renderer.refused {
                return EPUBRenderedChapter(text: NSAttributedString(string: "此页内容超出安全排版范围。", attributes: renderer.base), anchors: [:])
            }
            // Retain readable text from older, non-XML HTML without executing it.
            let safe = Self.fallbackPlainText(from: decoded)
            renderer.output.setAttributedString(NSAttributedString(string: safe, attributes: renderer.base))
            renderer.anchors = [:]
        } else { renderer.renderImages() }
        if renderer.output.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            renderer.output.setAttributedString(NSAttributedString(string: "（此页没有正文或可显示的本机图片。）", attributes: renderer.base))
        }
        return EPUBRenderedChapter(text: renderer.output, anchors: renderer.anchors)
    }

    private static func fallbackPlainText(from normalizedSource: String) -> String {
        var text = normalizedSource
            .replacingOccurrences(of: #"(?is)<(head|script|style)\b[^>]*>.*?</\1\s*>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?s)<!--.*?-->"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?s)<!\[CDATA\[(.*?)\]\]>"#, with: "$1", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<br\b[^>]*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<hr\b[^>]*>"#, with: "\n──────────\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</(p|div|section|article|h[1-6]|li|blockquote|tr|pre|figcaption)\s*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: " ", options: .regularExpression)
        text = decodeNumericCharacterReferences(in: text)
            .replacingOccurrences(of: "&nbsp;", with: "\u{00A0}")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
        let lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { line -> String in
                String(line)
                    .replacingOccurrences(of: #"[ \t\f]+"#, with: " ", options: .regularExpression)
                    .trimmingCharacters(in: CharacterSet(charactersIn: " \t\u{0C}"))
            }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n")
    }

    private static func decodeNumericCharacterReferences(in text: String) -> String {
        guard text.contains("&#"),
              let regex = try? NSRegularExpression(pattern: #"&#(?:([0-9]{1,7})|[xX]([0-9a-fA-F]{1,6}));"#) else {
            return text
        }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return text }
        let mutable = NSMutableString(string: text)
        for match in matches.reversed() {
            let codePoint: UInt32?
            if match.range(at: 1).location != NSNotFound {
                codePoint = UInt32(ns.substring(with: match.range(at: 1)), radix: 10)
            } else if match.range(at: 2).location != NSNotFound {
                codePoint = UInt32(ns.substring(with: match.range(at: 2)), radix: 16)
            } else {
                codePoint = nil
            }
            guard let value = codePoint,
                  value == 0x09 || value == 0x0A || value == 0x0D || value >= 0x20,
                  let scalar = UnicodeScalar(value) else { continue }
            mutable.replaceCharacters(in: match.range, with: String(scalar))
        }
        return mutable as String
    }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName qName: String?, attributes values: [String: String] = [:]) {
        nodeCount += 1; depth += 1
        guard nodeCount <= 100_000, depth <= 128 else { refused = true; parser.abortParsing(); return }
        let tag = (qName ?? name).lowercased().split(separator: ":").last.map(String.init) ?? name.lowercased()
        if skipDepth > 0 { skipDepth += 1; return }
        if ["head", "script", "style"].contains(tag) { skipDepth = 1; return }
        if Self.blocks.contains(tag) || tag == "br" { addBreak() }
        var current = attributes.last ?? base
        if let link = values["href"], tag == "a" {
            current[.link] = link; current[.foregroundColor] = NSColor.linkColor
        }
        if ["h1", "h2", "h3", "h4", "h5", "h6", "strong", "b"].contains(tag) {
            let multipliers = ["h1": 1.45, "h2": 1.25, "h3": 1.15, "h4": 1.08, "h5": 1.0, "h6": 0.95]
            current[.font] = EPUBTypography.font(style, size: CGFloat(style.fontSize * (multipliers[tag] ?? 1)), traits: .boldFontMask)
        }
        if tag == "em" || tag == "i", let font = current[.font] as? NSFont {
            current[.font] = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask)
            // Some CJK families omit italic faces. AppKit can synthesize a
            // visible slant while preserving the requested family.
            current[.obliqueness] = 0.16
        }
        if tag == "blockquote", let paragraph = (current[.paragraphStyle] as? NSParagraphStyle)?.mutableCopy() as? NSMutableParagraphStyle {
            paragraph.headIndent += CGFloat(style.fontSize); paragraph.firstLineHeadIndent = paragraph.headIndent
            paragraph.tailIndent -= CGFloat(style.fontSize)
            current[.paragraphStyle] = paragraph
        }
        if tag == "ul" { lists.append(nil) }
        if tag == "ol" { lists.append(Int(values["start"] ?? "1") ?? 1) }
        if tag == "li" {
            if let index = lists.indices.last, let number = lists[index] {
                append("\(number). ", attributes: current); lists[index] = number + 1
            } else { append("• ", attributes: current) }
        }
        if tag == "pre" { preDepth += 1 }
        if tag == "pre" || tag == "code" {
            current[.font] = NSFont.monospacedSystemFont(ofSize: CGFloat(style.fontSize * 0.9), weight: .regular)
            current[.backgroundColor] = EPUBTypography.codeBackground(style.theme)
        }
        if tag == "sup" { current[.baselineOffset] = style.fontSize * 0.3; current[.font] = EPUBTypography.font(style, size: CGFloat(style.fontSize * 0.72)) }
        if tag == "td" || tag == "th", output.length > 0, !output.string.hasSuffix("\n") { append("  ·  ", attributes: current) }
        attributes.append(current)
        if let id = values["id"] ?? values["name"], anchors[id] == nil { anchors[id] = output.length }
        if tag == "hr" { append("──────────", attributes: current); addBreak() }
        if tag == "img" || tag == "image" {
            addImage(values["src"] ?? values["xlink:href"] ?? values["href"], alt: values["alt"], attributes: current)
        }
    }

    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName qName: String?) {
        depth = max(0, depth - 1)
        if skipDepth > 0 { skipDepth -= 1; return }
        let tag = (qName ?? name).lowercased().split(separator: ":").last.map(String.init) ?? name.lowercased()
        if Self.blocks.contains(tag) { addBreak() }
        if tag == "pre" { preDepth = max(0, preDepth - 1) }
        if (tag == "ul" || tag == "ol"), !lists.isEmpty { lists.removeLast() }
        if !attributes.isEmpty { attributes.removeLast() }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard skipDepth == 0 else { return }
        if preDepth > 0 {
            append(string.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n"), attributes: attributes.last ?? base)
            return
        }
        // HTML collapses source whitespace, while nbsp and typographic spaces
        // remain real text and must keep their nonbreaking behavior.
        var normalized = string.replacingOccurrences(of: #"[ \t\r\n\f]+"#, with: " ", options: .regularExpression)
        if output.length == 0 || output.string.hasSuffix("\n") || output.string.hasSuffix(" ") {
            normalized = normalized.replacingOccurrences(of: #"^ +"#, with: "", options: .regularExpression)
        }
        append(normalized, attributes: attributes.last ?? base)
    }

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        if let text = String(data: data, encoding: .utf8) { self.parser(parser, foundCharacters: text) }
    }

    private func addImage(_ reference: String?, alt: String?, attributes: [NSAttributedString.Key: Any]) {
        guard imageCount < 256 else { append("[图片数量超限]", attributes: attributes); return }
        imageCount += 1
        addBreak()
        images.append(ImageRequest(offset: output.length, reference: reference, alt: alt, attributes: attributes))
        append("\u{FFFC}", attributes: attributes)
        addBreak()
    }

    private func renderImages() {
        // AppKit image decoding can itself parse XML metadata. Keep it outside
        // XMLParser callbacks so nested parsers cannot interrupt the chapter.
        var decodedPixels = 0
        var inputBytes = 0
        for request in images.reversed() {
            let replacement: NSAttributedString
            if let reference = request.reference,
               let path = try? book.resolve(reference, relativeTo: chapter.href),
               book.mediaType(for: path)?.hasPrefix("image/") == true,
               let data = try? book.readResource(path), data.count <= 8 * 1_024 * 1_024,
               data.count <= 32 * 1_024 * 1_024 - inputBytes,
               let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
               let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
               let widthValue = properties[kCGImagePropertyPixelWidth] as? NSNumber,
               let heightValue = properties[kCGImagePropertyPixelHeight] as? NSNumber,
               widthValue.intValue > 0, heightValue.intValue > 0,
               widthValue.intValue <= 16_000_000 / heightValue.intValue,
               widthValue.intValue * heightValue.intValue <= 48_000_000 - decodedPixels,
               let bitmap = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true,
                    kCGImageSourceThumbnailMaxPixelSize: 2048
               ] as [CFString: Any] as CFDictionary) {
                inputBytes += data.count
                decodedPixels += widthValue.intValue * heightValue.intValue
                let image = NSImage(cgImage: bitmap, size: NSSize(width: bitmap.width, height: bitmap.height))
                let attachment = NSTextAttachment()
                attachment.image = image
                let width = min(image.size.width, CGFloat(style.maxWidth - 12))
                attachment.bounds = NSRect(x: 0, y: 0, width: width, height: width * image.size.height / image.size.width)
                replacement = NSAttributedString(attachment: attachment)
            } else {
                let label = request.alt.flatMap { $0.isEmpty ? nil : $0 } ?? "图片无法显示"
                replacement = NSAttributedString(string: "[\(label)]", attributes: request.attributes)
            }
            output.replaceCharacters(in: NSRange(location: request.offset, length: 1), with: replacement)
            let delta = replacement.length - 1
            if delta != 0 {
                for (id, offset) in anchors where offset > request.offset { anchors[id] = offset + delta }
            }
        }
    }

    private func append(_ text: String, attributes: [NSAttributedString.Key: Any]) {
        guard !text.isEmpty else { return }
        output.append(NSAttributedString(string: text, attributes: attributes))
    }

    private func addBreak() {
        guard output.length > 0, !output.string.hasSuffix("\n") else { return }
        append("\n", attributes: attributes.last ?? base)
    }

    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { nil }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        refused = true; parser.abortParsing()
    }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        refused = true; parser.abortParsing()
    }
}
