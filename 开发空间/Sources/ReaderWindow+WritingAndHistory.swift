import AppKit
import Foundation

extension ReaderWindow {
    static let txtFontOptions: [(id: String, label: String)] = [
        ("PingFang SC", "苹方（正文）"),
        ("Songti SC", "宋体（书卷）"),
        ("LXGW WenKai", "霞鹜文楷 / 楷体"),
        ("monospaced", "等宽字体")
    ]

    func resolvedTXTFont(size: CGFloat) -> NSFont {
        switch txtFontName {
        case "monospaced":
            return .monospacedSystemFont(ofSize: size, weight: .regular)
        case "Songti SC":
            return NSFont(name: "Songti SC", size: size)
                ?? NSFont(name: "STSongti-SC-Regular", size: size)
                ?? .systemFont(ofSize: size)
        case "LXGW WenKai":
            for candidate in ["LXGW WenKai", "LXGWWenKai-Regular", "LXGW WenKai Screen", "Kaiti SC", "STKaiti", "PingFang SC"] {
                if let font = NSFont(name: candidate, size: size) { return font }
            }
            return .systemFont(ofSize: size)
        default:
            return NSFont(name: "PingFang SC", size: size) ?? .systemFont(ofSize: size)
        }
    }

    var isTXTEditing: Bool {
        !reading && active?.kind == .plain
    }

    func editorParagraphStyle(for font: NSFont) -> NSMutableParagraphStyle {
        let style = ReaderTabLayout.paragraphStyle(font: font)
        if isTXTEditing && txtFontName != "monospaced" {
            // 1.72-1.8x comfortable prose line height for TXT writing.
            style.lineHeightMultiple = 1.75
            style.lineSpacing = 0
        }
        return style
    }

    func updateEditorWritingLayout() {
        let available = max(120, editorScroll.contentSize.width)
        let verticalPad: CGFloat = (!reading && typewriterScrolling)
            ? max(24, floor(editorScroll.contentSize.height * 0.42))
            : 20
        if active?.kind == .plain && wrapping {
            let targetWidth = min(max(120, available - 48), writingWidth)
            let sideMargin = max(24, floor((available - targetWidth) / 2))
            editor.textContainerInset = NSSize(width: sideMargin, height: verticalPad)
        } else {
            editor.textContainerInset = NSSize(width: 18, height: verticalPad)
        }
    }

    func applyCurrentLineStyle() {
        editor.highlightsCurrentLine = highlightCurrentLine
        editor.currentLineColor = dark
            ? NSColor.white.withAlphaComponent(0.045)
            : NSColor.black.withAlphaComponent(0.032)
        editor.currentLineBarColor = theme.accent.withAlphaComponent(0.48)
        editor.needsDisplay = true
    }

    func applyFocusParagraphDimming() {
        guard let lm = editor.layoutManager else { return }
        let length = editor.string.utf16.count
        let full = NSRange(location: 0, length: length)
        if !paintedFocusDimRanges.isEmpty {
            for r in paintedFocusDimRanges {
                let safe = NSIntersectionRange(r, full)
                if safe.length > 0 { lm.removeTemporaryAttribute(.foregroundColor, forCharacterRange: safe) }
            }
            paintedFocusDimRanges.removeAll(keepingCapacity: true)
        }
        guard focused && focusDimInactiveParagraphs && !reading && length > 0 && length <= 500_000 else { return }
        let ns = editor.string as NSString
        let sel = editor.selectedRange()
        let clampedLoc = min(max(0, sel.location), length)
        let clampedLen = min(max(0, sel.length), max(0, length - clampedLoc))
        let activeParagraph = ns.paragraphRange(for: NSRange(location: clampedLoc, length: clampedLen))
        let dimmedColor = theme.text.withAlphaComponent(0.32)
        if activeParagraph.location > 0 {
            let before = NSRange(location: 0, length: activeParagraph.location)
            lm.addTemporaryAttribute(.foregroundColor, value: dimmedColor, forCharacterRange: before)
            paintedFocusDimRanges.append(before)
        }
        let afterStart = NSMaxRange(activeParagraph)
        if afterStart < length {
            let after = NSRange(location: afterStart, length: length - afterStart)
            lm.addTemporaryAttribute(.foregroundColor, value: dimmedColor, forCharacterRange: after)
            paintedFocusDimRanges.append(after)
        }
    }

    func applyTypewriterScrollingIfNeeded() {
        guard !reading && typewriterScrolling && !restoringLocation && !changing,
              let lm = editor.layoutManager else { return }
        let length = editor.string.utf16.count
        let loc = min(max(0, editor.selectedRange().location), length)
        lm.ensureLayout(forCharacterRange: NSRange(location: loc, length: 0))
        let lineY: CGFloat
        if loc == length {
            if !lm.extraLineFragmentRect.isEmpty { lineY = lm.extraLineFragmentRect.midY }
            else if loc > 0 { lineY = lm.lineFragmentRect(forGlyphAt: lm.glyphIndexForCharacter(at: loc - 1), effectiveRange: nil).midY }
            else { lineY = 0 }
        } else {
            let glyph = lm.glyphIndexForCharacter(at: loc)
            guard glyph < lm.numberOfGlyphs else { return }
            lineY = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).midY
        }
        let targetY = max(0, lineY + editor.textContainerOrigin.y - editorScroll.contentSize.height * 0.45)
        let currentY = editorScroll.contentView.bounds.origin.y
        if abs(targetY - currentY) > 6 {
            scrollDocument(editorScroll, to: NSPoint(x: editorScroll.contentView.bounds.origin.x, y: targetY))
        }
    }

    @objc func toggleCurrentLineHighlight(_ sender: Any?) {
        highlightCurrentLine.toggle()
        preferenceDefaults.set(highlightCurrentLine, forKey: "highlightCurrentLine")
        applyCurrentLineStyle()
        updateStatus(highlightCurrentLine ? "已开启当前行高亮提示" : "已关闭当前行高亮提示")
    }

    @objc func toggleInsertionCursor(_ sender: Any?) {
        showInsertionCursor.toggle()
        preferenceDefaults.set(showInsertionCursor, forKey: "showInsertionCursor")
        editor.showsInsertionCursor = showInsertionCursor
        updateStatus(showInsertionCursor ? "已显示输入光标（竖线）" : "已隐藏输入光标（竖线）")
    }

    @objc func toggleAutoHeadingStyling(_ sender: Any?) {
        autoHeadingStyling.toggle()
        preferenceDefaults.set(autoHeadingStyling, forKey: "autoHeadingStyling")
        scheduleHighlight(immediate: true)
        if reading || active?.splitPreview == true { renderReading() }
        updateStatus(autoHeadingStyling ? "已开启 TXT 自动标题化显示" : "已关闭 TXT 自动标题化显示（保留目录）")
    }

    @objc func toggleFocusDimParagraphs(_ sender: Any?) {
        focusDimInactiveParagraphs.toggle()
        preferenceDefaults.set(focusDimInactiveParagraphs, forKey: "focusDimInactiveParagraphs")
        applyFocusParagraphDimming()
        updateStatus(focusDimInactiveParagraphs ? "专注模式将淡化非当前段落" : "专注模式保持全段同亮")
    }

    @objc func toggleTypewriterScrolling(_ sender: Any?) {
        typewriterScrolling.toggle()
        preferenceDefaults.set(typewriterScrolling, forKey: "typewriterScrolling")
        updateWrap()
        applyTypewriterScrollingIfNeeded()
        updateStatus(typewriterScrolling ? "已开启打字机滚动（光标行保持居中）" : "已关闭打字机滚动")
    }

    @objc func showWritingStats(_ sender: Any?) {
        guard active != nil else { return }
        if writingStatsController == nil {
            writingStatsController = WritingStatsWindowController()
        }
        let controller = writingStatsController!
        controller.onGoalChanged = { [weak self] newGoal in
            guard let self else { return }
            self.writingStatsStore.dailyGoal = newGoal
            self.refreshWritingStatsPanel()
            self.updateStatus("今日写作目标已更新为 \(newGoal) 字")
        }
        controller.onJumpToOffset = { [weak self] offset in
            guard let self else { return }
            self.pushNavigation()
            self.scrollToSource(offset)
            self.window?.makeKeyAndOrderFront(nil)
            self.window?.makeFirstResponder(self.displayedTextView)
        }
        refreshWritingStatsPanel()
        controller.window?.center()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func refreshWritingStatsPanel() {
        guard let controller = writingStatsController, let tab = active else { return }
        let rawText = reading ? tab.file.text : editor.string
        let total = WritingStatsCalculator.wordCount(of: rawText)
        let sel = displayedTextView.selectedRange()
        let visibleText = displayedTextView.string as NSString
        let selWords: Int
        if sel.length > 0 && NSMaxRange(sel) <= visibleText.length {
            selWords = WritingStatsCalculator.wordCount(of: visibleText.substring(with: sel))
        } else {
            selWords = 0
        }
        let chapters = WritingStatsCalculator.chapterBreakdown(text: rawText, kind: tab.kind)
        controller.update(
            documentTitle: tab.file.title,
            totalWords: total,
            selectionWords: selWords,
            todayWords: writingStatsStore.todayWords(),
            dailyGoal: writingStatsStore.dailyGoal,
            chapters: chapters,
            theme: theme
        )
    }

    func recordLocalHistorySnapshot(for tab: ReaderTab, trigger: String) {
        guard !tab.file.isReadOnlyTail, let path = tab.file.url?.path else { return }
        localHistoryStore.recordSnapshotAsync(forPath: path, text: tab.file.text, trigger: trigger)
    }

    func recordAutomaticHistorySnapshots() {
        guard !restoringWorkspace && !shuttingDown else { return }
        stashCurrent()
        for tab in tabs where !tab.file.isReadOnlyTail && tab.file.url != nil && tab.file.isDirty {
            recordLocalHistorySnapshot(for: tab, trigger: "auto")
        }
    }

    @objc func showLocalHistory(_ sender: Any?) {
        guard let tab = active else { return }
        guard let path = tab.file.url?.path else {
            updateStatus("未保存的新文档尚无本地历史版本 · 请先保存文件")
            return
        }
        stashCurrent()
        let currentContent = reading ? tab.file.text : editor.string
        let controller = LocalHistoryWindowController(
            store: localHistoryStore,
            filePath: path,
            fileTitle: tab.file.title,
            currentText: currentContent,
            theme: theme
        )
        controller.onRestore = { [weak self] snapshotText, createdAt in
            guard let self, let activeTab = self.active, activeTab.file.url?.path == path else { return }
            if self.reading { self.toggleReading(nil) }
            guard !self.reading && !self.isActiveReadOnly else { return }
            let full = NSRange(location: 0, length: (self.editor.string as NSString).length)
            let edit = TextEditResult(range: full, replacement: snapshotText, selection: NSRange(location: 0, length: 0))
            if self.editor.applyExternalEdit(edit) {
                activeTab.undo.setActionName("恢复历史版本")
                self.scheduleHighlight(immediate: true)
                let f = DateFormatter(); f.dateFormat = "MM-dd HH:mm"
                self.updateStatus("已恢复至 \(f.string(from: createdAt)) 的历史版本（可 ⌘Z 撤销）")
            }
        }
        controller.onSaveCopy = { [weak self] snapshotText, _ in
            guard let self else { return }
            let panel = NSSavePanel()
            let base = (tab.file.title as NSString).deletingPathExtension
            let ext = (tab.file.title as NSString).pathExtension
            panel.nameFieldStringValue = "\(base)-历史副本" + (ext.isEmpty ? ".txt" : ".\(ext)")
            panel.canCreateDirectories = true
            guard self.runDocumentModal({ panel.runModal() }) == .OK, let dest = panel.url else { return }
            do {
                try Data(snapshotText.utf8).write(to: dest, options: .atomic)
                self.updateStatus("历史快照已另存为 \(dest.lastPathComponent)")
            } catch {
                self.showError(error)
            }
        }
        localHistoryController?.close()
        localHistoryController = controller
        controller.window?.center()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    func formattedStatusPath(for url: URL?) -> String {
        guard let url else { return "新建本机文本" }
        let filePath = url.standardizedFileURL.path
        if let root = workspaceRoot?.standardizedFileURL.path {
            let prefix = root.hasSuffix("/") ? root : root + "/"
            if filePath.hasPrefix(prefix) {
                return String(filePath.dropFirst(prefix.count))
            }
        }
        return url.lastPathComponent
    }

    func applyLargeDocumentVisibleHighlight(editedRange: NSRange? = nil) {
        guard !reading, let tab = active, let storage = editor.textStorage, !editor.hasMarkedText() else { return }
        let total = storage.length
        guard total > 0 else { return }
        let font = editorFont()
        let rangeToHighlight: NSRange
        if let edited = editedRange {
            let lo = max(0, edited.location - 4_000)
            let hi = min(total, NSMaxRange(edited) + 4_000)
            rangeToHighlight = NSRange(location: lo, length: max(0, hi - lo))
        } else if let lm = editor.layoutManager, let tc = editor.textContainer {
            let rect = editor.visibleRect.offsetBy(dx: -editor.textContainerOrigin.x, dy: -editor.textContainerOrigin.y)
            let glyphs = lm.glyphRange(forBoundingRect: rect, in: tc)
            let visible = lm.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let lo = max(0, visible.location - 8_000)
            let hi = min(total, NSMaxRange(visible) + 8_000)
            rangeToHighlight = NSRange(location: lo, length: max(0, hi - lo))
        } else {
            rangeToHighlight = NSRange(location: 0, length: min(total, 16_000))
        }
        let wasChanging = changing; changing = true
        TextFeatures.highlightRange(storage, range: rangeToHighlight, kind: tab.kind, palette: theme.palette, font: font, autoHeadingStyling: autoHeadingStyling)
        let style = editorParagraphStyle(for: font)
        if NSMaxRange(rangeToHighlight) <= storage.length {
            storage.addAttribute(.paragraphStyle, value: style, range: rangeToHighlight)
        }
        editor.typingAttributes = [.font: font, .foregroundColor: theme.text, .paragraphStyle: style]
        changing = wasChanging
    }

    func scheduleVisibleHighlightForLargeDocument() {
        guard !reading, let storage = editor.textStorage, storage.length > 200_000 else { return }
        largeVisibleHighlightTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            self?.applyLargeDocumentVisibleHighlight()
        }
        largeVisibleHighlightTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08, execute: task)
    }
}
