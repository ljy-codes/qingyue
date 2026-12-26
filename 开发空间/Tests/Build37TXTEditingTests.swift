import AppKit
import Foundation

@main
struct Build37TXTEditingTests {
    private static var checks = 0

    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("qingyue-build37-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let support = root.appendingPathComponent("Support", isDirectory: true)
        let suiteName = "qingyue-build37-defaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(true, forKey: "restoreSession")
        defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            ReaderDefaults.removeIsolatedDomain(for: support)
            try? fm.removeItem(at: root)
        }

        try testContextualHeadingAndPerformance()
        try testLineEditingUnit()

        let reader = ReaderWindow(supportDirectory: support, defaults: defaults, createsInitialDocument: false)
        reader.showWindow(nil)
        try wait("workspace ready") { !reader.isRestoringForTests }
        let window = try require(reader.window, "reader window exists")

        try testReadOnlyTailProtectionAndEditableCopy(reader: reader, window: window, root: root)
        try testContextAwareSelectionFormatting(reader: reader, window: window, root: root, defaults: defaults)
        try testPreviewEditSelectionAndViewportPreservation(reader: reader, window: window, root: root)
        try testReplaceInSelection(reader: reader, window: window, root: root)
        try testQuickPlainFormattingDoesNotMutateGlobalOptions(reader: reader, window: window, root: root, defaults: defaults)
        try testLineOperationsAndInvisiblesInUI(reader: reader, window: window, root: root)

        print("Build37TXTEditingTests: \(checks) checks passed")
    }

    // MARK: - 1. Contextual Heading Continuation & Long Document Performance

    private static func testContextualHeadingAndPerformance() throws {
        // Isolated quantity sentence must NOT auto-continue numbering.
        let isolated = "3  分钟后出发"
        try expect(TextFormatting.headingEdit(isolated, selection: NSRange(location: isolated.utf16.count, length: 0), action: .newline, width: 2) == nil,
                   "isolated quantity line '3  分钟后出发' does not auto-continue")

        // Explicit outline mode allows single-line top-level heading continuation.
        let explicit = TextFormatting.headingEdit("1  项目目标", selection: NSRange(location: "1  项目目标".utf16.count, length: 0),
                                                  action: .newline, width: 2, explicitOutlineMode: true)
        try expect(explicit?.replacement == "1  项目目标\n2  ", "explicit outline mode continues single-level heading")

        // Consecutive headings and parent/child hierarchies continue and exit on empty heading.
        let emptySub = "1  讨论事项\n  1.1  进度\n  1.2  "
        try expect(TextFormatting.headingEdit(emptySub, selection: NSRange(location: emptySub.utf16.count, length: 0), action: .newline, width: 2)?.replacement == "",
                   "pressing Enter on empty subheading exits numbering")
        let titledSub = "1  讨论事项\n  1.1  进度\n  1.2  风险"
        try expect(TextFormatting.headingEdit(titledSub, selection: NSRange(location: titledSub.utf16.count, length: 0), action: .newline, width: 2)?.replacement == "  1.2  风险\n  1.3  ",
                   "pressing Enter on titled subheading continues sibling number")

        // Fence protection.
        let fenced = "```\n1  代码一\n2  代码二"
        try expect(TextFormatting.headingEdit(fenced, selection: NSRange(location: fenced.utf16.count, length: 0), action: .newline, width: 2) == nil,
                   "headings inside code fence do not auto-continue")

        // Consistency between short and >500k UTF-16 long document.
        let shortDoc = "正文。\n1  项目目标\n2  当前进度"
        let shortEdit = TextFormatting.headingEdit(shortDoc, selection: NSRange(location: shortDoc.utf16.count, length: 0), action: .newline, width: 2)
        let row = "这是用于测试的会议纪要正文，记录项目背景、进度及注意事项。\n"
        let longDoc = String(repeating: row, count: 510_000 / row.utf16.count) + "1  项目目标\n2  当前进度"
        try expect(longDoc.utf16.count > 500_000, "long fixture exceeds 500k UTF-16 units")
        let start = DispatchTime.now().uptimeNanoseconds
        let longEdit = TextFormatting.headingEdit(longDoc, selection: NSRange(location: longDoc.utf16.count, length: 0), action: .newline, width: 2)
        let elapsedMs = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
        try expect(shortEdit?.replacement == "2  当前进度\n3  " && longEdit?.replacement == shortEdit?.replacement,
                   "heading continuation behaves identically on short and >500k UTF-16 documents")
        try expect(elapsedMs < 100, "long document heading continuation stays fast even in debug build (\(String(format: "%.1f", elapsedMs)) ms)")
    }

    // MARK: - 2. Pure Line Editing (Move / Duplicate / Delete)

    private static func testLineEditingUnit() throws {
        // EOF without trailing newline preserved across move up/down.
        let noTrailingLF = "alpha\nbeta\ngamma"
        let gammaSel = (noTrailingLF as NSString).range(of: "gam")
        let movedUp = try require(TextEditing.moveLines(text: noTrailingLF, selection: gammaSel, direction: .up), "move last line up")
        let afterUp = (noTrailingLF as NSString).replacingCharacters(in: movedUp.range, with: movedUp.replacement)
        try expect(afterUp == "alpha\ngamma\nbeta", "moving EOF line without LF up preserves no trailing LF")
        try expect((afterUp as NSString).substring(with: movedUp.selection) == "gam", "selection follows moved line")

        let movedDown = try require(TextEditing.moveLines(text: afterUp, selection: movedUp.selection, direction: .down), "move line back down to EOF")
        let afterDown = (afterUp as NSString).replacingCharacters(in: movedDown.range, with: movedDown.replacement)
        try expect(afterDown == noTrailingLF, "moving line back down to EOF restores exact original text")
        try expect((afterDown as NSString).substring(with: movedDown.selection) == "gam", "selection stays exact after move down")

        // Duplicate EOF line without trailing LF.
        let dup = try require(TextEditing.duplicateLines(text: noTrailingLF, selection: gammaSel), "duplicate EOF line")
        let afterDup = (noTrailingLF as NSString).replacingCharacters(in: dup.range, with: dup.replacement)
        try expect(afterDup == "alpha\nbeta\ngamma\ngamma", "duplicating EOF line inserts newline only between copies")
        try expect((afterDup as NSString).substring(with: dup.selection) == "gam", "selection targets duplicated line")

        // Delete EOF line without leaving stray trailing LF.
        let del = try require(TextEditing.deleteLines(text: noTrailingLF, selection: gammaSel), "delete EOF line")
        let afterDel = (noTrailingLF as NSString).replacingCharacters(in: del.range, with: del.replacement)
        try expect(afterDel == "alpha\nbeta", "deleting EOF line removes preceding newline cleanly")
    }

    // MARK: - 3. Read-Only Tail Protection & Editable Copy

    private static func testReadOnlyTailProtectionAndEditableCopy(reader: ReaderWindow, window: NSWindow, root: URL) throws {
        let fm = FileManager.default
        let logURL = root.appendingPathComponent("oversized-tail.txt")
        let size = TextFile.maximumSize + 65_536
        fm.createFile(atPath: logURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: logURL)
        try handle.truncate(atOffset: UInt64(size))
        let payload = String(repeating: "LINE-CONTENT-OK\n", count: 512) + "TAIL_END_MARKER\n"
        let payloadData = Data(payload.utf8)
        try handle.seek(toOffset: UInt64(size - payloadData.count))
        try handle.write(contentsOf: payloadData)
        try handle.close()
        let baseline = try Data(contentsOf: logURL)

        reader.openTailURL(logURL, maxBytes: 4096)
        let tailTab = try require(reader.active, "tail tab active")
        try expect(tailTab.file.isReadOnlyTail && reader.reading, "tail opens in read-only preview")

        let toggleItem = NSMenuItem(title: "阅读 / 编辑", action: #selector(ReaderWindow.toggleReading(_:)), keyEquivalent: "r")
        let replaceItem = NSMenuItem(title: "替换…", action: #selector(ReaderWindow.showReplace(_:)), keyEquivalent: "h")
        let saveItem = NSMenuItem(title: "保存", action: #selector(ReaderWindow.saveDocument(_:)), keyEquivalent: "s")
        let dupItem = NSMenuItem(title: "复制为可编辑副本", action: #selector(ReaderWindow.duplicateReadOnlyAsEditableCopy(_:)), keyEquivalent: "")
        try expect(!reader.validateMenuItem(toggleItem), "toggleReading menu disabled for read-only tail")
        try expect(!reader.validateMenuItem(replaceItem), "showReplace menu disabled for read-only tail")
        try expect(!reader.validateMenuItem(saveItem), "saveDocument menu disabled for read-only tail")
        try expect(reader.validateMenuItem(dupItem), "duplicateReadOnlyAsEditableCopy menu enabled for read-only tail")

        reader.toggleReading(nil)
        try expect(reader.reading && !reader.editor.isEditable && reader.editor.isHiddenOrHasHiddenAncestor,
                   "calling toggleReading on read-only tail cannot enter editor")
        reader.showReplace(nil)
        try expect(reader.reading && reader.replaceBar.isHidden, "showReplace cannot open replace bar or leave read-only preview")

        // Direct text mutation attempt must be rejected by shouldChangeText.
        let allowed = reader.textView(reader.editor, shouldChangeTextIn: NSRange(location: 0, length: 0), replacementString: "HACK")
        try expect(!allowed && !tailTab.file.isDirty, "read-only tail rejects direct editor mutation")

        // Create editable copy.
        reader.duplicateReadOnlyAsEditableCopy(nil)
        let copyTab = try require(reader.active, "editable copy tab active")
        try expect(copyTab !== tailTab && !copyTab.file.isReadOnlyTail && copyTab.file.url == nil,
                   "editable copy is a normal untitled document")
        try expect(!reader.reading && reader.editor.isEditable && !reader.editor.isHiddenOrHasHiddenAncestor,
                   "editable copy opens directly in editable mode")
        try expect(copyTab.recoverDraft, "editable copy enables draft recovery")

        reader.editor.setSelectedRange(NSRange(location: 0, length: 0))
        reader.editor.insertText("EDITED-", replacementRange: NSRange(location: 0, length: 0))
        reader.editor.breakUndoCoalescing()
        try expect(copyTab.file.text.hasPrefix("EDITED-") && copyTab.file.isDirty, "editable copy accepts edits cleanly")

        let snapshot = reader.workspaceSnapshot()
        try expect(snapshot.0.entries.contains { $0.id == copyTab.file.id } && snapshot.1.contains { $0.id == copyTab.file.id },
                   "editable copy is included in session and recovery drafts")
        let saveRes = reader.workspace.saveAndWait(session: snapshot.0, drafts: snapshot.1)
        try expect(saveRes.errors.isEmpty, "editable copy draft saves without error")
        var loaded: WorkspaceLoadResult?
        reader.workspace.load { loaded = $0 }
        try wait("reload saved copy draft") { loaded != nil }
        try expect(loaded?.entries.contains { $0.file.id == copyTab.file.id && $0.file.text.hasPrefix("EDITED-") } == true,
                   "editable copy edits survive workspace reload")
        try expect(try Data(contentsOf: logURL) == baseline, "original oversized file remains byte-for-byte untouched")

        // Clean up copy and tail tabs.
        reader.tabs.removeAll()
        reader.current = 0
    }

    // MARK: - 4. Context-Aware Selection Formatting

    private static func testContextAwareSelectionFormatting(reader: ReaderWindow, window: NSWindow, root: URL, defaults: UserDefaults) throws {
        let url = root.appendingPathComponent("selection-ctx.txt")
        let source = "首段\nalpha beta gamma\n段落一没有句号\n段落二另起一行。\n3  进度\n4  风险\n5  总结\n"
        try Data(source.utf8).write(to: url)
        reader.openURLs([url])
        try wait("open selection-ctx.txt") { window.representedURL == url }
        if reader.reading { reader.toggleReading(nil) }
        let editor = reader.editor

        // Mid-line selection [alpha ] must NOT swallow the space between words.
        let midLine = (editor.string as NSString).range(of: "alpha ")
        editor.setSelectedRange(midLine)
        reader.formatSelection(nil)
        try expect(editor.string == source, "mid-line selection formatting does not swallow space between words")

        // Joining wrapped lines in selection must show preview; cancel leaves text & selection untouched.
        var opts = ReaderFormattingSettings.load(from: defaults)
        opts.joinWrappedLines = true
        opts.renumber = true
        ReaderFormattingSettings.save(opts, to: defaults)

        let joinRange = (editor.string as NSString).range(of: "段落一没有句号\n段落二另起一行。")
        editor.setSelectedRange(joinRange)
        var sawPreview = false
        try interactWithModal(identifier: "FormattingPreview", apply: false, invoke: {
            reader.formatSelection(nil)
        }, inspect: { panel in
            sawPreview = true
            let textView = try require(allViews(in: panel).compactMap { $0 as? NSTextView }.first, "preview text view")
            try expect(textView.string.contains("段落一没有句号段落二另起一行。"), "preview shows merged lines before applying")
        })
        try expect(sawPreview && editor.string == source && editor.selectedRange() == joinRange,
                   "cancelling selection join preview keeps text and selection unchanged")

        // Applying preview merges lines and supports single undo.
        try interactWithModal(identifier: "FormattingPreview", apply: true, invoke: {
            reader.formatSelection(nil)
        })
        try expect(editor.string.contains("段落一没有句号段落二另起一行。"), "confirming selection join preview merges lines")
        reader.undoEdit(nil)
        try expect(editor.string == source, "single undo restores pre-join text")

        // Renumbering 4, 5 with preceding 3: with headingGap on, previews gap while keeping 4, 5 (never resetting to 1, 2).
        let headingRange = (editor.string as NSString).range(of: "4  风险\n5  总结")
        editor.setSelectedRange(headingRange)
        var headingPreviewOK = false
        try interactWithModal(identifier: "FormattingPreview", apply: false, invoke: {
            reader.formatSelection(nil)
        }, inspect: { panel in
            let textView = try require(allViews(in: panel).compactMap { $0 as? NSTextView }.first, "heading preview text view")
            headingPreviewOK = textView.string.contains("4  风险") && textView.string.contains("5  总结") && !textView.string.contains("1  风险")
        })
        try expect(headingPreviewOK && editor.string == source,
                   "renumbering selection 4,5 after 3 previews gap without resetting numbers to 1,2")

        // With headingGap off, 4,5 already continues 3 -> no change and no modal.
        opts.headingGap = false
        ReaderFormattingSettings.save(opts, to: defaults)
        editor.setSelectedRange(headingRange)
        reader.formatSelection(nil)
        try expect(editor.string == source, "renumbering already-sequential 4,5 after 3 with headingGap off makes no unwanted edits")

        // Out-of-order 9,12 after 3 renumbers to 4,5 by continuing context from 3.
        let brokenSource = "3  进度\n9  风险\n12  总结\n"
        let brokenRange = (brokenSource as NSString).range(of: "9  风险\n12  总结")
        let continuedAnalysis = try TextFormatting.analyzeSelection(
            in: brokenSource, range: brokenRange, kind: "plain",
            options: opts, renumberMode: .continueContext
        )
        try expect(continuedAnalysis.structuralChange && continuedAnalysis.analysis.text == "4  风险\n5  总结",
                   "out-of-order headings after 3 continue numbering as 4, 5")

        // Explicit restart-from-one mode resets 4, 5 to 1, 2.
        let analysisRestart = try TextFormatting.analyzeSelection(
            in: source, range: headingRange, kind: "plain",
            options: opts, renumberMode: .restartFromOne
        )
        try expect(analysisRestart.structuralChange && analysisRestart.analysis.text == "1  风险\n2  总结",
                   "explicit restart-from-one renumbers selection to 1, 2")

        // Selection without preceding context preserves original numbers and reports warning.
        let noContextSource = "普通正文\n4  风险\n5  总结\n"
        let noContextRange = (noContextSource as NSString).range(of: "4  风险\n5  总结")
        let noCtxAnalysis = try TextFormatting.analyzeSelection(
            in: noContextSource, range: noContextRange, kind: "plain",
            options: opts, renumberMode: .continueContext
        )
        try expect(noCtxAnalysis.analysis.text == "4  风险\n5  总结" && noCtxAnalysis.warning != nil,
                   "selection without preceding heading preserves numbers and emits warning")

        // Reset defaults back to clean state.
        opts.headingGap = true
        opts.joinWrappedLines = false
        opts.renumber = false
        ReaderFormattingSettings.save(opts, to: defaults)
    }

    // MARK: - 5. Preview <-> Edit Selection & Viewport Preservation

    private static func testPreviewEditSelectionAndViewportPreservation(reader: ReaderWindow, window: NSWindow, root: URL) throws {
        let url = root.appendingPathComponent("viewport-preserve.txt")
        let prefix = (1...40).map { "第 \($0) 行：一段较长的中文测试正文，用于验证自动折行与滚动视口位置。\n" }.joined()
        let targetBody = "第一处 重复词 在这里\n第二处 重复词 跨行中文 😀👨‍👩‍👧‍👦\n结束行\n"
        let suffix = (41...80).map { "第 \($0) 行：后续正文内容。\n" }.joined()
        let content = prefix + targetBody + suffix
        try Data(content.utf8).write(to: url)
        reader.openURLs([url])
        try wait("open viewport-preserve.txt") { window.representedURL == url }
        if !reader.reading { reader.toggleReading(nil) }

        let ns = reader.preview.string as NSString
        let targetRange = ns.range(of: "第二处 重复词 跨行中文 😀👨‍👩‍👧‍👦\n结束")
        try expect(targetRange.location != NSNotFound, "found multiline emoji target in preview")
        reader.preview.setSelectedRange(targetRange)
        reader.preview.scrollRangeToVisible(targetRange)
        pump(0.05)

        // Context menu in preview offers "编辑所选".
        let ctxMenu = reader.readingContextMenu(offset: targetRange.location)
        try expect(ctxMenu.items.first?.title == "编辑所选", "preview context menu offers '编辑所选' when selection is active")

        reader.editSelectionFromPreview(nil)
        try expect(!reader.reading && reader.editor.selectedRange() == targetRange,
                   "preview -> edit preserves exact multiline/Chinese/emoji selection without collapsing or re-searching")
        try expect((reader.editor.string as NSString).substring(with: reader.editor.selectedRange()) == "第二处 重复词 跨行中文 😀👨‍👩‍👧‍👦\n结束",
                   "selected text matches exact second occurrence")

        // Round-trip edit -> preview also retains exact selection.
        reader.toggleReading(nil)
        try expect(reader.reading && reader.preview.selectedRange() == targetRange,
                   "edit -> preview also preserves exact selection")
        reader.toggleReading(nil)
    }

    // MARK: - 6. Replace In Selection

    private static func testReplaceInSelection(reader: ReaderWindow, window: NSWindow, root: URL) throws {
        let url = root.appendingPathComponent("replace-scope.txt")
        let content = "头部 foo 保留\n---开始---\n第一 foo\n第二 foo\n第三 foo\n---结束---\n尾部 foo 保留\n"
        try Data(content.utf8).write(to: url)
        reader.openURLs([url])
        try wait("open replace-scope.txt") { window.representedURL == url }
        if reader.reading { reader.toggleReading(nil) }

        let editor = reader.editor
        let scopeRange = (editor.string as NSString).range(of: "---开始---\n第一 foo\n第二 foo\n第三 foo\n---结束---")
        editor.setSelectedRange(scopeRange)
        reader.showReplace(nil)

        try expect(reader.replaceInSelectionCheck.state == .on && reader.replacementScopeRange == scopeRange,
                   "opening replace with multiline selection locks replacement scope automatically")
        try expect(reader.searchField.stringValue != (editor.string as NSString).substring(with: scopeRange),
                   "multiline selection is not dumped into searchField")

        reader.searchField.stringValue = "foo"
        reader.replaceField.stringValue = "BAR"
        reader.scheduleSearch()
        try wait("scoped search completes") { reader.searchReady && reader.searchMatches.count == 3 }
        try expect(reader.replacementButtons[1].title == "替换选区内 3 处",
                   "replace-all button displays exact scoped count")

        // Navigating matches must NOT alter locked scope.
        reader.findNext(nil)
        try expect(reader.replacementScopeRange == scopeRange, "findNext does not change locked scope")

        // Replace all inside scope only; single undo restores.
        reader.replaceAll(nil)
        let expected = "头部 foo 保留\n---开始---\n第一 BAR\n第二 BAR\n第三 BAR\n---结束---\n尾部 foo 保留\n"
        try expect(editor.string == expected, "replaceAll only replaces the 3 matches inside locked selection")
        reader.undoEdit(nil)
        try expect(editor.string == content, "single undo restores exact text after scoped replaceAll")

        // Invalidating scope by crossing boundary edit must NOT fall back to full-document replace.
        editor.setSelectedRange(scopeRange)
        reader.lockReplacementScope(scopeRange)
        reader.searchField.stringValue = "foo"
        reader.replaceField.stringValue = "ZZZ"
        reader.scheduleSearch()
        try wait("re-search in scope") { reader.searchReady && reader.searchMatches.count == 3 }

        // Mutate across scope start boundary.
        let crossBoundary = NSRange(location: max(0, scopeRange.location - 3), length: 8)
        _ = reader.textView(editor, shouldChangeTextIn: crossBoundary, replacementString: "X")
        try expect(reader.replacementScopeInvalidated && !reader.replacementButtons[1].isEnabled,
                   "boundary-crossing edit invalidates locked scope and disables scoped replace")
        let beforeBlocked = editor.string
        reader.replaceAll(nil)
        try expect(editor.string == beforeBlocked, "invalidated scoped replace never falls back to full document")
        reader.hideFind()
    }

    // MARK: - 7. Quick Single-Action Plain Formatting

    private static func testQuickPlainFormattingDoesNotMutateGlobalOptions(reader: ReaderWindow, window: NSWindow, root: URL, defaults: UserDefaults) throws {
        var opts = ReaderFormattingSettings.load(from: defaults)
        opts.joinWrappedLines = false
        opts.indentParagraphs = false
        opts.renumber = false
        ReaderFormattingSettings.save(opts, to: defaults)

        let url = root.appendingPathComponent("quick-format.txt")
        let content = "首行   \n第二行   \n第三行   \n"
        try Data(content.utf8).write(to: url)
        reader.openURLs([url])
        try wait("open quick-format.txt") { window.representedURL == url }
        if reader.reading { reader.toggleReading(nil) }

        let editor = reader.editor
        let range = (editor.string as NSString).range(of: "首行   \n第二行   \n")
        editor.setSelectedRange(range)

        // Context menu exposes quick TXT actions.
        let quickMenu = try require(reader.plainSelectionContextMenu(), "plain selection context menu available")
        try expect(quickMenu.items.contains { $0.title == "只清行尾空格" } && quickMenu.items.contains { $0.title == "合并复制断行" },
                   "context menu provides single-purpose TXT actions")

        // Invoke trim-trailing-whitespace only on selection.
        let trimItem = NSMenuItem(title: "只清行尾空格", action: #selector(ReaderWindow.quickFormatPlain(_:)), keyEquivalent: "")
        trimItem.tag = ReaderWindow.PlainQuickFormatAction.trimTrailingWhitespace.rawValue
        trimItem.representedObject = "selection"
        reader.quickFormatPlain(trimItem)
        try expect(editor.string == "首行\n第二行\n第三行   \n", "quick trim cleans only selected lines' trailing spaces")
        try expect(ReaderFormattingSettings.load(from: defaults) == opts, "quick formatting never mutates saved global options")
        reader.undoEdit(nil)
        try expect(editor.string == content, "quick formatting undo restores cleanly")
    }

    // MARK: - 8. Line Operations (No Clipboard) & Invisibles Overlay

    private static func testLineOperationsAndInvisiblesInUI(reader: ReaderWindow, window: NSWindow, root: URL) throws {
        let url = root.appendingPathComponent("lines-and-invisibles.txt")
        let content = "A 空格\t制表\n　全角缩进\n末行无换行"
        try Data(content.utf8).write(to: url)
        reader.openURLs([url])
        try wait("open lines-and-invisibles.txt") { window.representedURL == url }
        if reader.reading { reader.toggleReading(nil) }

        let board = NSPasteboard.general
        board.clearContents()
        board.setString("CLIPBOARD_SENTINEL", forType: .string)

        let editor = reader.editor
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        reader.moveLinesDown(nil)
        try expect(editor.string == "　全角缩进\nA 空格\t制表\n末行无换行", "moveLinesDown moves first logical line down")
        try expect(board.string(forType: .string) == "CLIPBOARD_SENTINEL", "line move does not touch pasteboard")
        reader.undoEdit(nil)
        try expect(editor.string == content, "single undo restores line move")

        // Toggle invisibles on, force draw, ensure text storage & copy are completely unaffected.
        reader.toggleInvisibles(nil)
        try expect(reader.showInvisibles && editor.showsInvisibleCharacters, "invisibles toggle enables overlay")
        window.contentView?.layoutSubtreeIfNeeded()
        editor.displayIfNeeded()
        try expect(editor.string == content, "showing invisibles never mutates text storage")
        editor.setSelectedRange(NSRange(location: 0, length: (editor.string as NSString).length))
        editor.copy(nil)
        let copied = board.string(forType: .string) ?? ""
        try expect(copied == content && !copied.contains("·") && !copied.contains("□") && !copied.contains("→") && !copied.contains("↵"),
                   "copied text contains no invisible marker glyphs")
        reader.toggleInvisibles(nil)
        try expect(!reader.showInvisibles && !editor.showsInvisibleCharacters, "invisibles toggle turns off cleanly")
    }

    // MARK: - Helpers

    private static func interactWithModal(identifier: String, apply: Bool, invoke: () -> Void, inspect: @escaping (NSView) throws -> Void = { _ in }) throws {
        var completed = false
        var problem: Error?
        let timer = Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
            guard let panel = NSApp.windows.first(where: { $0.isVisible && $0.contentView?.accessibilityIdentifier() == identifier }),
                  let content = panel.contentView else { return }
            timer.invalidate()
            do {
                try inspect(content)
                let targetID = apply ? "FormattingApply" : "FormattingCancel"
                let btn = try require(allViews(in: content).compactMap { $0 as? NSButton }.first {
                    $0.accessibilityIdentifier() == targetID || $0.identifier?.rawValue == targetID
                }, "modal button \(targetID)")
                btn.performClick(nil)
            } catch {
                problem = error
                NSApp.stopModal()
            }
            completed = true
        }
        RunLoop.main.add(timer, forMode: .modalPanel)
        defer { timer.invalidate() }
        invoke()
        try wait(identifier) { completed }
        if let problem { throw problem }
    }

    private static func allViews(in root: NSView) -> [NSView] { [root] + root.subviews.flatMap(allViews) }
    private static func pump(_ seconds: TimeInterval) { _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: seconds)) }
    private static func wait(_ label: String, until condition: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 8)
        while !condition() {
            guard Date() < deadline else {
                throw NSError(domain: "Build37TXTEditingTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timeout waiting for \(label)"])
            }
            pump(0.02)
        }
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw NSError(domain: "Build37TXTEditingTests", code: 2, userInfo: [NSLocalizedDescriptionKey: message]) }
        return value
    }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try value() else { throw NSError(domain: "Build37TXTEditingTests", code: 3, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}
