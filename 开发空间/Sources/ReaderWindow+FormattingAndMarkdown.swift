import AppKit
import Foundation
import UniformTypeIdentifiers

extension ReaderWindow {
    var canEditTable: Bool {
        !reading && !restoringWorkspace && !shuttingDown && active?.kind == .markdown
    }

    @objc func formatJSON(_ sender: Any?) {
        guard active?.kind == .json else { return }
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
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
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

    @objc func formatSelection(_ sender: Any?) {
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再格式化选区"); return }
        let selected = editor.selectedRange()
        let ns = editor.string as NSString
        guard selected.length > 0, selected.location >= 0, NSMaxRange(selected) <= ns.length else {
            updateStatus("请先选中需要整理的文本范围")
            return
        }
        guard selected.length <= TextFormatting.maximumLength else {
            updateStatus("选区超过处理上限（50 万文本单元）")
            return
        }
        let snippet = ns.substring(with: selected)
        let hadTrailingNewline = snippet.hasSuffix("\n") || snippet.hasSuffix("\r")
        var options = ReaderFormattingSettings.load(from: preferenceDefaults)
        options.appendFinalNewline = false
        var effectiveKind = tab.kind.rawValue
        let trimmed = snippet.trimmingCharacters(in: .whitespacesAndNewlines)
        if (tab.kind == .markdown || tab.kind == .plain) && (trimmed.hasPrefix("{") || trimmed.hasPrefix("[")) {
            if (try? JSONTokenParser(snippet, allowComments: true).parse()) != nil {
                effectiveKind = "jsonc"
            }
        }
        do {
            let analysis = try TextFormatting.analyze(snippet, kind: effectiveKind, options: options)
            var formatted = analysis.text
            if !hadTrailingNewline && formatted.hasSuffix("\n") {
                formatted.removeLast()
            } else if hadTrailingNewline && !formatted.hasSuffix("\n") {
                formatted.append("\n")
            }
            guard !formatted.utf8.elementsEqual(snippet.utf8) else {
                updateStatus("所选范围已符合排版规则")
                return
            }
            editor.breakUndoCoalescing()
            if editor.shouldChangeText(in: selected, replacementString: formatted) {
                editor.replaceCharacters(in: selected, with: formatted)
                editor.didChangeText()
                editor.breakUndoCoalescing()
                editor.setSelectedRange(NSRange(location: selected.location, length: formatted.utf16.count))
                tab.undo.setActionName("格式化选区")
                lastFormattingSkips = analysis.skipped.map { $0.reason }
                updateStatus("已整理选区（\(analysis.changedCount) 处更改） · ⌘Z 撤销")
            }
        } catch {
            showError(error)
        }
    }

    private func beginFormatting(previewChanges: Bool) {
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0, let tab = active else { return }
        guard !editor.hasMarkedText() else { updateStatus("请先完成当前输入，再整理文本"); return }
        stashCurrent()
        formattingGeneration += 1
        let token = formattingGeneration
        let source = tab.file.text, kind = tab.kind.rawValue, id = tab.file.id
        guard source.utf16.count <= TextFormatting.maximumLength else { updateStatus("超过当前全文处理上限（50万文本单元，可选中局部使用“格式化选区”）"); return }
        let options = ReaderFormattingSettings.load(from: preferenceDefaults)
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
                        let preview = FormattingPreviewController(source: source, result: analysis, theme: self.theme)
                        guard self.runDocumentModal({ preview.run(relativeTo: self.window) }) else { self.updateStatus("已取消格式化"); return }
                    }
                    guard self.canApplyFormatting(id: id, source: source, kind: kind, token: token) else { self.updateStatus("内容已变化，本次结果未应用"); return }
                    self.applyFormatting(analysis, source: source)
                }
            }
        }
    }

    private func applyFormatting(_ result: TextFormatting.Analysis, source: String) {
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
            active?.undo.setActionName("格式化")
            lastFormattingSkips = result.skipped.map { $0.reason }
            updateStatus("已整理 \(result.changedCount) 处 · 可撤销" + (result.skipped.isEmpty ? "" : " · 保留 \(result.skipped.count) 处复杂区块（格式化菜单可查看原因）"))
        }
    }

    private func canApplyFormatting(id: UUID, source: String, kind: String, token: Int) -> Bool {
        guard !reading, !restoringWorkspace, !shuttingDown, modalDepth == 0,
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
}
