import AppKit
import Foundation

extension ReaderWindow {
    @objc func showDiagnostics(_ sender: Any?) {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "9"
        let details = ["Mac \(version) · 构建 \(build)", "原生 AppKit / TextKit", "打开文件上限 50 MiB（超大日志支持尾部 8 MiB 只读浏览），富预览上限 50 万 UTF-16 单元", "当前标签数：\(tabs.count)"] + restoreNotices + (active?.mediaNotices ?? [])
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
                let title: String
                if let v = release.version, let b = release.build {
                    title = "发现 Mac \(v.stringValue)（构建 \(b)）"
                } else if let v = release.version {
                    title = "发现 Mac \(v.stringValue)"
                } else {
                    title = "发现 Mac 构建 \(release.build ?? build)"
                }
                if self.alert(title, "打开 GitHub 发布页下载 Mac 更新。", buttons: ["打开发布页", "稍后"]) == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(release.url)
                }
            case .success(nil): self.updateStatus("没有比当前版本更新的 Mac 发布包")
            case .failure(let error): self.updateStatus("更新检查未完成 · \(error.localizedDescription)")
            }
        }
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

    @objc func jumpBookmark(_ item: NSMenuItem) {
        if let offset = item.representedObject as? Int { pushNavigation(); scrollToSource(offset) }
    }

    func migrateReadingMetadata(_ tab: ReaderTab, oldPath: String?) {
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

    func repairAnnotations(_ tab: ReaderTab) {
        let items = annotationStore.forDocument(documentID: tab.file.id, path: tab.file.url?.path)
        guard !items.isEmpty else { return }
        let repairs = items.map { AnnotationAnchorResolver.repair($0, in: tab.file.text) }
        if annotationStore.applyAnchorRepairs(repairs) > 0 {
            let result = annotationStore.save()
            if !result.errors.isEmpty { updateStatus(result.errors.joined(separator: "；")) }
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
        let tags = NSTextField(frame: NSRect(x: 0, y: 0, width: 224, height: 26)); tags.placeholderString = "标签，逗号分隔（可选）"
        let colorPicker = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 128, height: 26))
        colorPicker.addItems(withTitles: ["🟠 琥珀", "🔵 蓝色", "🟢 绿色", "🔴 玫瑰", "🟣 紫色"])
        colorPicker.selectItem(at: min(max(0, lastAnnotationColorIndex), AnnotationColor.allCases.count - 1))
        let row = NSStackView(views: [tags, colorPicker]); row.orientation = .horizontal; row.spacing = 8
        colorPicker.widthAnchor.constraint(equalToConstant: 124).isActive = true
        let content = NSStackView(views: [note, row]); content.orientation = .vertical; content.spacing = 8; content.frame = NSRect(x: 0, y: 0, width: 360, height: 64)
        note.widthAnchor.constraint(equalToConstant: 360).isActive = true
        row.widthAnchor.constraint(equalToConstant: 360).isActive = true
        let alert = NSAlert(); alert.messageText = "添加批注"; alert.informativeText = String(quote.prefix(400)); alert.accessoryView = content
        alert.addButton(withTitle: "保存批注"); alert.addButton(withTitle: "取消")
        alert.window.initialFirstResponder = note
        guard runDocumentModal({ alert.runModal() }) == .alertFirstButtonReturn else { return }
        let chosenIdx = max(0, min(colorPicker.indexOfSelectedItem, AnnotationColor.allCases.count - 1))
        lastAnnotationColorIndex = chosenIdx
        let chosenColor = AnnotationColor.allCases[chosenIdx]
        let cleanTags = tags.stringValue.split(whereSeparator: { $0 == "," || $0 == "，" }).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let draft = AnnotationDraft(documentID: tab.file.id, path: tab.file.url?.path, sourceStart: range.location, sourceEnd: NSMaxRange(range), quote: quote, contextBefore: before, contextAfter: after, note: note.stringValue, tags: cleanTags, color: chosenColor)
        do {
            _ = try annotationStore.add(draft)
            let result = annotationStore.save()
            paintSearchMatches()
            updateStatus(result.errors.isEmpty ? "批注已保存到本机" : result.errors.joined(separator: "；"))
        } catch {
            updateStatus("批注保存失败 · \(error.localizedDescription)")
        }
    }

    @objc func showAnnotations(_ sender: Any?) {
        guard let tab = active else { return }
        repairAnnotations(tab)
        let controller = AnnotationPanelWindow(store: annotationStore, documentID: tab.file.id, path: tab.file.url?.path, theme: theme)
        controller.jump = { [weak self, weak tab] annotation in
            guard let self, let tab, let index = self.tabs.firstIndex(where: { $0 === tab }) else { return }
            if self.active !== tab { self.selectTab(index) }
            self.pushNavigation(); self.scrollToSource(annotation.sourceStart)
            self.updateStatus("已跳转到批注 · " + annotation.anchorState.label)
        }
        controller.onChange = { [weak self] in self?.paintSearchMatches(); self?.updateStatus("批注已更新") }
        retainResource(controller); controller.present(relativeTo: window)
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

    @objc func showFind(_ sender: Any?) {
        if !searchVisible { searchReturnOffset = currentSourceOffset() }
        replacementVisible = false; showSearchPanel()
    }
    @objc func showReplace(_ sender: Any?) {
        if isActiveReadOnly {
            showFind(sender)
            updateStatus("只读尾部片段不支持替换，已切换为查找")
            return
        }
        if !searchVisible { searchReturnOffset = currentSourceOffset() }
        replacementVisible = true; showSearchPanel()
    }
    func showSearchPanel() {
        searchVisible = true; searchContainer.isHidden = false; searchBar.isHidden = false; searchOptionsRow.isHidden = false
        replaceBar.isHidden = !replacementVisible; searchHeight.constant = replacementVisible ? 110 : 76
        replaceInSelectionCheck.isHidden = reading || isActiveReadOnly
        let selected = displayedTextView.selectedRange()
        if selected.length > 0 && NSMaxRange(selected) <= displayedTextView.string.utf16.count {
            let text = (displayedTextView.string as NSString).substring(with: selected)
            let isMultiline = text.contains("\n") || text.contains("\r")
            if !reading && !isActiveReadOnly && replacementVisible && (isMultiline || selected.length > 200) {
                lockReplacementScope(selected)
            } else if !isMultiline {
                searchField.stringValue = text
            }
        }
        updateReplaceScopeUI()
        scheduleSearch(); window?.makeFirstResponder(searchField)
    }
    func hideFind() {
        searchVisible = false; replacementVisible = false; searchContainer.isHidden = true; searchBar.isHidden = true; searchOptionsRow.isHidden = true; replaceBar.isHidden = true; searchHeight.constant = 0
        clearReplacementScope()
        searchVersion += 1; searchTask?.cancel(); searchMatches = []; searchReady = false; pendingFind = nil
        searchCancellation?.cancel(); searchCancellation = nil
        paintSearchMatches(); if let offset = searchReturnOffset { scrollToSource(offset) }; searchReturnOffset = nil
        window?.makeFirstResponder(displayedTextView)
    }
    func lockReplacementScope(_ range: NSRange) {
        guard !reading, !isActiveReadOnly, let tab = active,
              range.location >= 0, range.length > 0, NSMaxRange(range) <= editor.string.utf16.count else { return }
        replacementScopeRange = range
        replacementScopeInvalidated = false
        replacementScopeTabID = tab.file.id
        replaceInSelectionCheck.state = .on
        updateReplaceScopeUI()
        paintSearchMatches()
    }
    func clearReplacementScope() {
        replacementScopeRange = nil
        replacementScopeInvalidated = false
        replacementScopeTabID = nil
        replaceInSelectionCheck.state = .off
        updateReplaceScopeUI()
    }
    @objc func toggleReplaceInSelection(_ sender: Any?) {
        guard !reading, !isActiveReadOnly, active != nil else {
            clearReplacementScope()
            return
        }
        if replaceInSelectionCheck.state == .on {
            let selected = editor.selectedRange()
            if selected.length > 0 && NSMaxRange(selected) <= editor.string.utf16.count {
                lockReplacementScope(selected)
                scheduleSearch()
            } else {
                clearReplacementScope()
                updateStatus("请先选中文本范围，再启用“仅在选区内”")
            }
        } else {
            clearReplacementScope()
            paintSearchMatches()
            scheduleSearch()
        }
    }
    func adjustReplacementScope(forEditIn affectedRange: NSRange, replacementLength: Int) {
        guard replaceInSelectionCheck.state == .on else { return }
        if isReplacingWithinScope { return }
        guard let scope = replacementScopeRange, !replacementScopeInvalidated,
              replacementScopeTabID == active?.file.id else {
            replacementScopeInvalidated = true
            replacementScopeRange = nil
            updateReplaceScopeUI()
            return
        }
        let editStart = affectedRange.location
        let editEnd = NSMaxRange(affectedRange)
        let scopeStart = scope.location
        let scopeEnd = NSMaxRange(scope)
        let delta = replacementLength - affectedRange.length
        if editEnd <= scopeStart {
            replacementScopeRange = NSRange(location: max(0, scopeStart + delta), length: scope.length)
        } else if editStart >= scopeEnd {
            // Outside after the locked scope; unchanged.
        } else if editStart >= scopeStart && editEnd <= scopeEnd {
            let newLength = scope.length + delta
            if newLength <= 0 {
                replacementScopeInvalidated = true
                replacementScopeRange = nil
            } else {
                replacementScopeRange = NSRange(location: scopeStart, length: newLength)
            }
        } else {
            // Edit crosses a boundary of the locked selection; invalidate safely without falling back to full document.
            replacementScopeInvalidated = true
            replacementScopeRange = nil
        }
        updateReplaceScopeUI()
    }
    func updateReplaceScopeUI() {
        guard replacementButtons.count >= 2 else { return }
        if isActiveReadOnly {
            replacementButtons[0].isEnabled = false
            replacementButtons[1].title = "全部替换"
            replacementButtons[1].isEnabled = false
            return
        }
        if replaceInSelectionCheck.state == .on {
            if replacementScopeInvalidated || replacementScopeRange == nil || replacementScopeTabID != active?.file.id {
                replacementButtons[0].isEnabled = false
                replacementButtons[1].title = "选区已失效"
                replacementButtons[1].isEnabled = false
            } else {
                let count = searchMatches.count
                replacementButtons[0].isEnabled = searchReady && count > 0
                replacementButtons[1].title = "替换选区内 \(count) 处"
                replacementButtons[1].isEnabled = searchReady && count > 0
            }
        } else {
            replacementButtons[0].isEnabled = true
            replacementButtons[1].title = "全部替换"
            replacementButtons[1].isEnabled = true
        }
    }
    @objc func searchOptionsChanged() { scheduleSearch() }
    func controlTextDidChange(_ obj: Notification) { scheduleSearch() }
    func scheduleSearch() {
        searchTask?.cancel(); searchCancellation?.cancel(); searchCancellation = nil
        searchVersion += 1; searchReady = false; searchMatches = []; searchIndex = -1
        paintSearchMatches()
        guard searchVisible, let tab = active else { updateReplaceScopeUI(); return }
        let scopedMode = !reading && !isActiveReadOnly && replaceInSelectionCheck.state == .on
        if scopedMode {
            if replacementScopeInvalidated || replacementScopeRange == nil || replacementScopeTabID != tab.file.id {
                searchReady = true
                findCounter.stringValue = "原选区已失效，请重新选区或取消勾选"
                findCounter.textColor = .systemOrange
                updateReplaceScopeUI()
                return
            }
        }
        let query = searchField.stringValue
        if query.isEmpty {
            findCounter.stringValue = scopedMode ? "已锁定选区 · 输入查找内容" : "输入查找内容"
            findCounter.textColor = theme.muted
            updateReplaceScopeUI()
            return
        }
        let version = searchVersion, id = tab.file.id, mode = reading, fullSource = displayedTextView.string, replacement = reading ? "" : replaceField.stringValue
        let activeScope: NSRange? = scopedMode ? replacementScopeRange : nil
        if let scope = activeScope, NSMaxRange(scope) > fullSource.utf16.count {
            replacementScopeInvalidated = true
            replacementScopeRange = nil
            searchReady = true
            findCounter.stringValue = "原选区已失效，请重新选区或取消勾选"
            findCounter.textColor = .systemOrange
            updateReplaceScopeUI()
            return
        }
        let searchSource = activeScope.map { (fullSource as NSString).substring(with: $0) } ?? fullSource
        let baseOffset = activeScope?.location ?? 0
        var options = SearchOptions(); options.caseSensitive = caseCheck.state == .on; options.regularExpression = regexCheck.state == .on; options.wholeWord = wordCheck.state == .on
        findCounter.stringValue = "正在查找…"; findCounter.textColor = theme.muted
        updateReplaceScopeUI()
        let cancellation = TextSearchCancellation()
        searchCancellation = cancellation
        let task = DispatchWorkItem { [weak self] in
            guard let self = self else { return }
            self.searchQueue.async { [weak self] in
                let result = Result {
                    let rawMatches = try TextSearch.matches(in: searchSource, query: query, replacement: replacement, options: options,
                                          progress: { [weak self] progress in
                                              guard let self = self else { return }
                                              DispatchQueue.main.async {
                                                  guard self.searchVersion == version, self.active?.file.id == id,
                                                        self.reading == mode, self.searchVisible else { return }
                                                  let percent = Int((progress.fraction * 100).rounded())
                                                  self.findCounter.stringValue = "正在查找… \(percent)%"
                                              }
                                          }, cancellation: cancellation)
                    return baseOffset == 0 ? rawMatches : rawMatches.map {
                        SearchMatch(range: NSRange(location: $0.range.location + baseOffset, length: $0.range.length), replacement: $0.replacement)
                    }
                }
                DispatchQueue.main.async {
                    guard let self = self, self.searchVersion == version, self.active?.file.id == id, self.reading == mode, self.searchVisible else { return }
                    switch result {
                    case .success(let matches):
                        self.searchMatches = matches; self.searchReady = true
                        self.findCounter.stringValue = activeScope != nil ? "选区内共 \(matches.count) 处" : "共 \(matches.count) 处"
                        self.findCounter.textColor = self.theme.muted
                        self.updateReplaceScopeUI()
                        self.paintSearchMatches()
                        if self.pendingFind == nil && !matches.isEmpty { self.find(backward: false) }
                        if let backward = self.pendingFind { self.pendingFind = nil; self.find(backward: backward) }
                    case .failure(let error):
                        self.findCounter.stringValue = error.localizedDescription; self.findCounter.textColor = .systemRed; self.pendingFind = nil
                        self.updateReplaceScopeUI()
                    }
                    if self.searchCancellation === cancellation { self.searchCancellation = nil }
                }
            }
        }
        searchTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.22, execute: task)
    }

    func paintSearchMatches() {
        if let oldView = paintedBackgroundView {
            let length = oldView.string.utf16.count
            for range in paintedBackgroundRanges where range.length > 0 && NSMaxRange(range) <= length {
                oldView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: range)
            }
            if !searchVisible {
                oldView.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: NSRange(location: 0, length: length))
            }
        }
        paintedBackgroundView = nil; paintedBackgroundRanges = []
        paintAnnotationMatches()
        guard let lm = displayedTextView.layoutManager else { return }
        let length = displayedTextView.string.utf16.count
        var ranges: [NSRange] = []
        if !reading && searchVisible && replaceInSelectionCheck.state == .on && !replacementScopeInvalidated,
           let scope = replacementScopeRange, scope.length > 0, NSMaxRange(scope) <= length {
            lm.addTemporaryAttribute(.backgroundColor, value: theme.accent.withAlphaComponent(dark ? 0.13 : 0.10), forCharacterRange: scope)
            ranges.append(scope)
        }
        for match in selectionHighlightMatches.prefix(3000) where match.range.length > 0 && NSMaxRange(match.range) <= length {
            lm.addTemporaryAttribute(.backgroundColor, value: theme.accent.withAlphaComponent(0.22), forCharacterRange: match.range)
            ranges.append(match.range)
        }
        if searchVisible {
            for match in searchMatches.prefix(3000) where match.range.length > 0 && NSMaxRange(match.range) <= length {
                lm.addTemporaryAttribute(.backgroundColor, value: theme.accent.withAlphaComponent(0.26), forCharacterRange: match.range)
                ranges.append(match.range)
            }
        }
        paintedBackgroundView = displayedTextView; paintedBackgroundRanges = ranges
    }

    func scheduleSelectionHighlight() {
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
            let source = self.displayedTextView.string
            guard NSMaxRange(selected) <= source.utf16.count else { return }
            let query = (source as NSString).substring(with: selected)
            let hasWordScalar = query.unicodeScalars.contains { scalar in
                switch scalar.properties.generalCategory {
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                     .decimalNumber, .letterNumber, .otherNumber:
                    return true
                default:
                    return false
                }
            }
            guard query.count >= 2, hasWordScalar, query.utf16.count <= 256,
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

    func paintAnnotationMatches() {
        for entry in paintedAnnotationRanges {
            let len = entry.view.string.utf16.count
            let safe = NSIntersectionRange(entry.range, NSRange(location: 0, length: len))
            if safe.length > 0 {
                entry.view.layoutManager?.removeTemporaryAttribute(.backgroundColor, forCharacterRange: safe)
                entry.view.layoutManager?.removeTemporaryAttribute(.toolTip, forCharacterRange: safe)
            }
        }
        paintedAnnotationRanges.removeAll(keepingCapacity: true)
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
            switch annotation.color {
            case .amber: color = .systemOrange
            case .blue: color = .systemBlue
            case .green: color = .systemGreen
            case .rose: color = .systemPink
            case .violet: color = .systemPurple
            }
            let bgFill = color.withAlphaComponent(dark ? 0.19 : 0.14)
            let tagPart = annotation.tags.isEmpty ? "" : " [#" + annotation.tags.joined(separator: " #") + "]"
            let rawNote = annotation.note ?? ""
            let tip = (rawNote.isEmpty ? "批注摘录" : "批注：\(rawNote)") + tagPart
            let attrs: [NSAttributedString.Key: Any] = [
                .underlineStyle: NSUnderlineStyle.single.rawValue,
                .underlineColor: color,
                .backgroundColor: bgFill,
                .toolTip: tip
            ]
            if sourceRange.length > 0, NSMaxRange(sourceRange) <= editor.string.utf16.count {
                editor.layoutManager?.addTemporaryAttributes(attrs, forCharacterRange: sourceRange)
                paintedAnnotationRanges.append((editor, sourceRange))
            }
            if let rendered = tab.rendered {
                let block = rendered.displayRange(forSourceOffset: anchor.sourceStart)
                guard NSMaxRange(block) <= preview.string.utf16.count else { continue }
                let quote = (preview.string as NSString).range(of: annotation.quote, range: block)
                let target = quote.location == NSNotFound ? block : quote
                if target.length > 0, NSMaxRange(target) <= preview.string.utf16.count {
                    preview.layoutManager?.addTemporaryAttributes(attrs, forCharacterRange: target)
                    paintedAnnotationRanges.append((preview, target))
                }
            }
        }
    }

    @objc func findNext(_ sender: Any?) { find(backward: false) }
    @objc func findPrevious(_ sender: Any?) { find(backward: true) }
    func find(backward: Bool) {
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
        let scoped = !reading && replaceInSelectionCheck.state == .on && !replacementScopeInvalidated && replacementScopeRange != nil
        findCounter.stringValue = scoped ? "选区内 \(searchIndex + 1) / \(searchMatches.count) 处" : "\(searchIndex + 1) / \(searchMatches.count) 处"
    }
    @objc func replaceOne(_ sender: Any?) {
        guard !isActiveReadOnly else { updateStatus("只读尾部片段不支持替换"); return }
        if reading { toggleReading(nil); pendingFind = false; return }
        if replaceInSelectionCheck.state == .on {
            guard !replacementScopeInvalidated, let scope = replacementScopeRange, replacementScopeTabID == active?.file.id else {
                updateStatus("原选区已失效，未执行替换；请重新选区或取消勾选")
                return
            }
            guard searchReady else { return }
            let selected = editor.selectedRange()
            let match = searchMatches.first(where: { $0.range == selected && $0.range.location >= scope.location && NSMaxRange($0.range) <= NSMaxRange(scope) })
            guard let match = match else { find(backward: false); return }
            if match.range.length == 0 && match.replacement.isEmpty { find(backward: false); return }
            let delta = match.replacement.utf16.count - match.range.length
            editor.breakUndoCoalescing()
            isReplacingWithinScope = true
            defer { isReplacingWithinScope = false }
            if editor.shouldChangeText(in: match.range, replacementString: match.replacement) {
                editor.replaceCharacters(in: match.range, with: match.replacement); editor.didChangeText()
                let newLength = scope.length + delta
                if newLength <= 0 {
                    replacementScopeInvalidated = true
                    replacementScopeRange = nil
                } else {
                    replacementScopeRange = NSRange(location: scope.location, length: newLength)
                }
                editor.setSelectedRange(NSRange(location: match.range.location + match.replacement.utf16.count, length: 0))
                pendingFind = false
                updateReplaceScopeUI()
            }
            return
        }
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
        guard !isActiveReadOnly else { updateStatus("只读尾部片段不支持替换"); return }
        if reading { toggleReading(nil); pendingFind = false; return }
        if replaceInSelectionCheck.state == .on {
            guard !replacementScopeInvalidated, let scope = replacementScopeRange,
                  replacementScopeTabID == active?.file.id,
                  NSMaxRange(scope) <= editor.string.utf16.count else {
                updateStatus("原选区已失效，未执行替换；请重新选区或取消勾选")
                return
            }
            guard searchReady, !searchMatches.isEmpty else { return }
            let scopedMatches = searchMatches.filter { $0.range.location >= scope.location && NSMaxRange($0.range) <= NSMaxRange(scope) }
            guard !scopedMatches.isEmpty else { return }
            let count = scopedMatches.count
            if count > 1000 && alert("替换选区内 \(count) 处？", "这会修改当前选中范围内的内容，保存前仍可按 ⌘Z 撤销。", buttons: ["替换", "取消"]) != .alertFirstButtonReturn { return }
            let originalNS = editor.string as NSString
            let scopedOriginal = originalNS.substring(with: scope)
            let localMatches = scopedMatches.map {
                SearchMatch(range: NSRange(location: $0.range.location - scope.location, length: $0.range.length), replacement: $0.replacement)
            }
            let scopedResult = TextSearch.replacingAll(in: scopedOriginal, matches: localMatches)
            if scopedResult.utf8.elementsEqual(scopedOriginal.utf8) { updateStatus("选区内替换前后内容相同"); return }
            editor.breakUndoCoalescing()
            isReplacingWithinScope = true
            defer { isReplacingWithinScope = false }
            if editor.shouldChangeText(in: scope, replacementString: scopedResult) {
                editor.replaceCharacters(in: scope, with: scopedResult); editor.didChangeText(); editor.breakUndoCoalescing()
                let newScope = NSRange(location: scope.location, length: scopedResult.utf16.count)
                replacementScopeRange = newScope.length > 0 ? newScope : nil
                replacementScopeInvalidated = newScope.length == 0
                editor.setSelectedRange(newScope)
                active?.undo.setActionName("替换选区内内容")
                window?.makeFirstResponder(editor)
                updateReplaceScopeUI()
                updateStatus("已替换选区内 \(count) 处 · ⌘Z 撤销")
            }
            return
        }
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
            window?.makeFirstResponder(editor)
            updateStatus("已替换 \(count) 处 · ⌘Z 撤销")
        }
    }
    @objc func goToLine(_ sender: Any?) {
        guard active != nil else { return }
        let a = NSAlert(); a.messageText = "跳转到行"; a.addButton(withTitle: "跳转"); a.addButton(withTitle: "取消")
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 26)); input.placeholderString = "行号，如 42"; a.accessoryView = input
        a.window.initialFirstResponder = input
        guard runDocumentModal({ a.runModal() }) == .alertFirstButtonReturn, let number = Int(input.stringValue.trimmingCharacters(in: .whitespaces)), number > 0 else { return }
        let starts = ruler.starts
        let index = min(number - 1, max(0, starts.count - 1))
        let targetOffset = starts.indices.contains(index) ? starts[index] : 0
        if reading {
            pushNavigation()
            scrollToSource(targetOffset)
            window?.makeFirstResponder(preview)
            updateStatus("已跳转到第 \(index + 1) 行")
        } else {
            let clamped = min(max(0, targetOffset), editor.string.utf16.count)
            editor.setSelectedRange(NSRange(location: clamped, length: 0))
            editor.scrollRangeToVisible(editor.selectedRange())
            window?.makeFirstResponder(editor)
            updateStatus("已跳转到第 \(index + 1) 行")
        }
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
    @objc func jumpHeading(_ item: NSMenuItem) {
        guard let location = item.representedObject as? Int else { return }
        pushNavigation(); scrollToSource(location); window?.makeFirstResponder(displayedTextView); updateStatus()
    }

    func selectedTextForWebSearch(in view: NSTextView? = nil) -> String? {
        let target = view ?? displayedTextView
        let sel = target.selectedRange()
        let ns = target.string as NSString
        guard sel.length > 0, sel.location >= 0, NSMaxRange(sel) <= ns.length else { return nil }
        let raw = ns.substring(with: sel)
        return raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : raw
    }

    func webSearchMenuItems(for view: NSTextView? = nil) -> [NSMenuItem] {
        guard let rawQuery = selectedTextForWebSearch(in: view) else { return [] }
        let config = webSearchConfig
        let primary = config.defaultEngine
        let primaryItem = NSMenuItem(
            title: "使用“\(primary.name)”搜索",
            action: #selector(performWebSearch(_:)),
            keyEquivalent: ""
        )
        primaryItem.target = self
        primaryItem.representedObject = WebSearchMenuPayload(engineID: primary.id, rawQuery: rawQuery)

        let moreItem = NSMenuItem(title: "使用其他搜索", action: nil, keyEquivalent: "")
        let submenu = NSMenu(title: "使用其他搜索")
        for engine in config.enabledEngines {
            let title = engine.id == primary.id ? "\(engine.name)（默认）" : engine.name
            let entry = NSMenuItem(title: title, action: #selector(performWebSearch(_:)), keyEquivalent: "")
            entry.target = self
            entry.representedObject = WebSearchMenuPayload(engineID: engine.id, rawQuery: rawQuery)
            submenu.addItem(entry)
        }
        submenu.addItem(.separator())
        let manage = NSMenuItem(title: "管理搜索引擎…", action: #selector(openWebSearchPreferences(_:)), keyEquivalent: "")
        manage.target = self
        submenu.addItem(manage)
        moreItem.submenu = submenu
        return [primaryItem, moreItem]
    }

    @objc func performWebSearch(_ sender: NSMenuItem) {
        let payload = sender.representedObject as? WebSearchMenuPayload
        guard let query = payload?.rawQuery ?? selectedTextForWebSearch() else {
            updateStatus("请先选中要搜索的文本")
            return
        }
        let config = webSearchConfig
        let engineID = payload?.engineID ?? (sender.representedObject as? String) ?? config.defaultEngine.id
        let engine = config.enabledEngines.first(where: { $0.id == engineID }) ?? config.defaultEngine
        guard let built = engine.buildSearchURL(for: query) else {
            updateStatus("搜索链接配置无效，请在设置中检查“\(engine.name)”")
            return
        }
        if let clipboardText = built.copiedQueryForClipboard {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(clipboardText, forType: .string)
            NSWorkspace.shared.open(built.url)
            updateStatus("已复制选区并打开 \(engine.name)")
        } else {
            NSWorkspace.shared.open(built.url)
            updateStatus("正在使用 \(engine.name) 搜索")
        }
    }

    @objc func openWebSearchPreferences(_ sender: Any?) {
        showPreferences(section: 3)
    }
}

final class WebSearchMenuPayload: NSObject {
    let engineID: String
    let rawQuery: String
    init(engineID: String, rawQuery: String) {
        self.engineID = engineID
        self.rawQuery = rawQuery
    }
}
