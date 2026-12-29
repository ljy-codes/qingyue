import AppKit
import Foundation
import UniformTypeIdentifiers

extension ReaderWindow {
    enum PlainQuickFormatAction: Int {
        case trimTrailingWhitespace = 1
        case joinWrappedLines = 2
        case indentParagraphs = 3
        case renumberContinue = 4
        case renumberFromOne = 5

        var title: String {
            switch self {
            case .trimTrailingWhitespace: return "只清行尾空格"
            case .joinWrappedLines: return "合并复制断行"
            case .indentParagraphs: return "段首缩进"
            case .renumberContinue: return "整理编号（沿用上文）"
            case .renumberFromOne: return "整理编号（从 1 开始）"
            }
        }

        func makeOptions(base: TextFormatting.Options) -> (options: TextFormatting.Options, renumberMode: TextFormatting.SelectionRenumberMode) {
            var opt = TextFormatting.Options()
            opt.trimTrailingWhitespace = false
            opt.collapseBlankLines = false
            opt.expandLeadingTabs = false
            opt.indentParagraphs = false
            opt.joinWrappedLines = false
            opt.appendFinalNewline = false
            opt.outline = false
            opt.outlineWidth = base.outlineWidth
            opt.headingGap = false
            opt.renumber = false
            opt.continueNumbers = base.continueNumbers
            switch self {
            case .trimTrailingWhitespace:
                opt.trimTrailingWhitespace = true
                return (opt, .continueContext)
            case .joinWrappedLines:
                opt.joinWrappedLines = true
                return (opt, .continueContext)
            case .indentParagraphs:
                opt.indentParagraphs = true
                return (opt, .continueContext)
            case .renumberContinue:
                opt.outline = true
                opt.renumber = true
                return (opt, .continueContext)
            case .renumberFromOne:
                opt.outline = true
                opt.renumber = true
                return (opt, .restartFromOne)
            }
        }
    }

    var canEditTable: Bool {
        !reading && !isActiveReadOnly && !restoringWorkspace && !shuttingDown && active?.kind == .markdown
    }

    @objc func formatJSON(_ sender: Any?) {
        guard !isActiveReadOnly, active?.kind == .json else { return }
        formatDocument(sender)
    }

    @objc func showJSONStructure(_ sender: Any?) {
        guard let tab = active, tab.kind == .json || tab.kind == .jsonc else { return }
        do { let controller = try JSONStructureController(text: tab.file.text, allowComments: tab.kind == .jsonc); retainResource(controller); controller.present(relativeTo: window) }
        catch { showError(error) }
    }

    func updateFormattingControl() {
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
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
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

    @objc func quickFormatPlain(_ sender: NSMenuItem) {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0,
              let tab = active, tab.kind == .plain,
              let action = PlainQuickFormatAction(rawValue: sender.tag) else { return }
        let base = ReaderFormattingSettings.load(from: preferenceDefaults)
        let config = action.makeOptions(base: base)
        let forceSelection = (sender.representedObject as? String) == "selection"
        let forceDocument = (sender.representedObject as? String) == "document"
        let hasSelection = editor.selectedRange().length > 0
        if forceSelection || (!forceDocument && hasSelection) {
            runSelectionFormatting(options: config.options, renumberMode: config.renumberMode,
                                   previewChanges: false, actionTitle: action.title)
        } else {
            beginFormatting(previewChanges: false, overrideOptions: config.options, actionTitle: action.title)
        }
    }

    func refreshFormattingOptionsMenu(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.addItem(NSMenuItem(title: "▾", action: nil, keyEquivalent: ""))
        let isPlain = active?.kind == .plain
        let hasSelection = !reading && !isActiveReadOnly && editor.selectedRange().length > 0
        if isPlain {
            let selTitle = hasSelection ? "整理所选范围（按规则）" : "整理所选范围（请先选中）"
            let selItem = NSMenuItem(title: selTitle, action: #selector(formatSelection(_:)), keyEquivalent: "")
            selItem.target = self; menu.addItem(selItem)
            let docItem = NSMenuItem(title: "整理全文（按规则）", action: #selector(formatDocument(_:)), keyEquivalent: "")
            docItem.target = self; menu.addItem(docItem)
            menu.addItem(.separator())
            let scopePrefix = hasSelection ? "所选 · " : "全文 · "
            let scopeTag = hasSelection ? "selection" : "document"
            for action in [PlainQuickFormatAction.trimTrailingWhitespace, .joinWrappedLines, .indentParagraphs, .renumberContinue, .renumberFromOne] {
                let item = NSMenuItem(title: scopePrefix + action.title, action: #selector(quickFormatPlain(_:)), keyEquivalent: "")
                item.target = self; item.tag = action.rawValue; item.representedObject = scopeTag
                menu.addItem(item)
            }
            menu.addItem(.separator())
        } else {
            let selItem = NSMenuItem(title: hasSelection ? "格式化所选内容" : "格式化选区", action: #selector(formatSelection(_:)), keyEquivalent: "")
            selItem.target = self; menu.addItem(selItem)
        }
        for (title, action) in [("预览全文更改…", #selector(previewFormatting(_:))), ("格式化选项…", #selector(showFormattingOptions(_:))), ("查看保留原因…", #selector(showFormattingSkips(_:)))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item)
        }
    }

    func plainSelectionContextMenu() -> NSMenu? {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown,
              active?.kind == .plain, editor.selectedRange().length > 0 else { return nil }
        let menu = NSMenu(title: "整理所选 TXT")
        for action in [PlainQuickFormatAction.trimTrailingWhitespace, .joinWrappedLines, .indentParagraphs, .renumberContinue, .renumberFromOne] {
            let item = NSMenuItem(title: action.title, action: #selector(quickFormatPlain(_:)), keyEquivalent: "")
            item.target = self; item.tag = action.rawValue; item.representedObject = "selection"
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let fullRule = NSMenuItem(title: "按选项整理所选…", action: #selector(formatSelection(_:)), keyEquivalent: "")
        fullRule.target = self
        menu.addItem(fullRule)
        return menu
    }

    @objc func formatSelection(_ sender: Any?) {
        let options = ReaderFormattingSettings.load(from: preferenceDefaults)
        runSelectionFormatting(options: options, renumberMode: .continueContext, previewChanges: false, actionTitle: "格式化选区")
    }

    func runSelectionFormatting(options: TextFormatting.Options, renumberMode: TextFormatting.SelectionRenumberMode,
                                previewChanges: Bool, actionTitle: String) {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再整理选区"); return }
        let selected = editor.selectedRange()
        let fullText = editor.string
        let ns = fullText as NSString
        guard selected.length > 0, selected.location >= 0, NSMaxRange(selected) <= ns.length else {
            updateStatus("请先选中需要整理的文本范围")
            return
        }
        guard selected.length <= TextFormatting.maximumLength else {
            updateStatus("选区超过处理上限（50 万文本单元）")
            return
        }
        let snippet = ns.substring(with: selected)
        var effectiveKind = tab.kind.rawValue
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        if (tab.kind == .markdown || tab.kind == .plain) && (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")) {
            if (try? JSONTokenParser(snippet, allowComments: true).parse()) != nil {
                effectiveKind = "jsonc"
            }
        }
        do {
            let selectionResult = try TextFormatting.analyzeSelection(
                in: fullText, range: selected, kind: effectiveKind,
                options: options, renumberMode: renumberMode
            )
            let analysis = selectionResult.analysis
            let formatted = analysis.text
            guard !formatted.utf8.elementsEqual(snippet.utf8) else {
                updateStatus(selectionResult.warning ?? "所选范围已符合排版规则")
                return
            }
            if previewChanges || selectionResult.structuralChange {
                let preview = FormattingPreviewController(
                    source: snippet, result: analysis, theme: theme,
                    startingLine: selectionResult.startingLine, scopeTitle: "所选范围"
                )
                guard runDocumentModal({ preview.run(relativeTo: window) }) else {
                    editor.setSelectedRange(selected)
                    updateStatus("已取消选区整理")
                    return
                }
                guard !reading, !isActiveReadOnly, active === tab,
                      editor.string.utf8.elementsEqual(fullText.utf8) else {
                    updateStatus("内容已变化，本次结果未应用")
                    return
                }
            }
            editor.breakUndoCoalescing()
            if editor.shouldChangeText(in: selected, replacementString: formatted) {
                editor.replaceCharacters(in: selected, with: formatted)
                editor.didChangeText()
                editor.breakUndoCoalescing()
                editor.setSelectedRange(NSRange(location: selected.location, length: formatted.utf16.count))
                tab.undo.setActionName(actionTitle)
                lastFormattingSkips = analysis.skipped.map { $0.reason }
                if let warning = selectionResult.warning {
                    updateStatus("已整理选区（\(analysis.changedCount) 处）· \(warning)")
                } else {
                    updateStatus("已整理选区（\(analysis.changedCount) 处更改） · ⌘Z 撤销")
                }
            }
        } catch {
            showError(error)
        }
    }

    private func beginFormatting(previewChanges: Bool, overrideOptions: TextFormatting.Options? = nil, actionTitle: String = "格式化") {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再整理文本"); return }
        stashCurrent()
        formattingGeneration += 1
        let token = formattingGeneration
        let source = tab.file.text, kind = tab.kind.rawValue, id = tab.file.id
        guard source.utf16.count <= TextFormatting.maximumLength else { updateStatus("超过当前全文处理上限（50万文本单元，可选中局部使用“格式化选区”）"); return }
        let options = overrideOptions ?? ReaderFormattingSettings.load(from: preferenceDefaults)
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
                        let preview = FormattingPreviewController(source: source, result: analysis, theme: self.theme, startingLine: 1, scopeTitle: "全文")
                        guard self.runDocumentModal({ preview.run(relativeTo: self.window) }) else { self.updateStatus("已取消格式化"); return }
                    }
                    guard self.canApplyFormatting(id: id, source: source, kind: kind, token: token) else { self.updateStatus("内容已变化，本次结果未应用"); return }
                    self.applyFormatting(analysis, source: source, actionTitle: actionTitle)
                }
            }
        }
    }

    private func applyFormatting(_ result: TextFormatting.Analysis, source: String, actionTitle: String = "格式化") {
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
            active?.undo.setActionName(actionTitle)
            lastFormattingSkips = result.skipped.map { $0.reason }
            updateStatus("已整理 \(result.changedCount) 处 · 可撤销" + (result.skipped.isEmpty ? "" : " · 保留 \(result.skipped.count) 处复杂区块（格式化菜单可查看原因）"))
        }
    }

    private func canApplyFormatting(id: UUID, source: String, kind: String, token: Int) -> Bool {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0,
              formattingGeneration == token, let tab = active, tab.file.id == id, tab.kind.rawValue == kind,
              !editor.hasMarkedText(), tab.file.text.utf8.elementsEqual(source.utf8),
              editor.string.utf8.elementsEqual(source.utf8) else { return false }
        return true
    }

    @objc func insertBlock(_ sender: NSMenuItem) {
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

    @objc func openGridTableEditor(_ sender: Any?) {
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

    @objc func normalizeCurrentTable(_ sender: Any?) {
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

    func pasteTable(explicit: Bool) -> Bool {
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

    func insertMarkdownImages(_ urls: [URL]) -> Bool {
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

    func pasteMarkdownImage() -> Bool {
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

    @objc func toggleMarkdownBold(_ sender: Any?) {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0 else { return }
        guard active?.kind == .markdown else {
            updateStatus("选中加粗仅用于 Markdown 文档，以免改写纯文本内容")
            return
        }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再执行加粗"); return }
        let selected = editor.selectedRange()
        guard selected.length > 0 else { updateStatus("请先选中需要加粗的文本"); return }
        guard let edit = MarkdownInlineStyling.toggleBold(in: editor.string, selection: selected) else {
            updateStatus("请先选中包含可见文字的范围")
            return
        }
        if editor.applyExternalEdit(edit) {
            active?.undo.setActionName("切换加粗")
            scheduleSplitRender()
            scheduleHighlight(immediate: true)
            updateStatus("已更新选中文字加粗状态 · ⌘Z 撤销")
        }
    }

    @objc func chooseMarkdownTextColor(_ sender: Any?) {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        guard tab.kind == .markdown else {
            updateStatus("字体颜色修改仅用于 Markdown 文档，以免改写纯文本内容")
            return
        }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再修改颜色"); return }
        let selected = editor.selectedRange()
        let ns = editor.string as NSString
        guard selected.length > 0, selected.location >= 0, NSMaxRange(selected) <= ns.length else {
            updateStatus("请先选中需要修改字体颜色的文本")
            return
        }
        let snippet = ns.substring(with: selected)
        guard !snippet.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            updateStatus("请先选中包含可见文字的范围")
            return
        }
        let panel = MarkdownColorPickerPanel(sampleText: snippet, initialHex: lastMarkdownTextColorHex, theme: theme)
        guard runDocumentModal({ panel.run(relativeTo: window) }) else { return }
        guard !reading, !isActiveReadOnly, active === tab else { return }
        applyMarkdownTextColor(panel.selectedHex, in: selected)
    }

    func applyMarkdownTextColor(_ hex: String?, in selection: NSRange? = nil) {
        guard !reading, !isActiveReadOnly, active?.kind == .markdown else { return }
        let targetRange = selection ?? editor.selectedRange()
        guard let edit = MarkdownInlineStyling.applyColor(hex, in: editor.string, selection: targetRange) else {
            updateStatus(hex == nil ? "所选文本未设置字体颜色" : "无法修改当前选区颜色")
            return
        }
        if let hex { lastMarkdownTextColorHex = hex }
        if editor.applyExternalEdit(edit) {
            active?.undo.setActionName(hex == nil ? "恢复默认字体颜色" : "修改字体颜色")
            scheduleSplitRender()
            scheduleHighlight(immediate: true)
            updateStatus(hex == nil ? "已恢复默认字体颜色 · ⌘Z 撤销" : "已修改选中文字颜色 · ⌘Z 撤销")
        }
    }

    func markdownSelectionStyleMenu() -> [NSMenuItem] {
        guard !reading, !isActiveReadOnly, !restoringWorkspace, !shuttingDown,
              active?.kind == .markdown, editor.selectedRange().length > 0 else { return [] }
        let boldItem = NSMenuItem(title: "加粗选中文字", action: #selector(toggleMarkdownBold(_:)), keyEquivalent: "")
        boldItem.target = self
        let colorItem = NSMenuItem(title: "修改字体颜色…", action: #selector(chooseMarkdownTextColor(_:)), keyEquivalent: "")
        colorItem.target = self
        return [boldItem, colorItem]
    }
}
