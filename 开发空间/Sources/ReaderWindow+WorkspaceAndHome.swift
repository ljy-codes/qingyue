import AppKit
import Foundation

extension ReaderWindow {
    @objc func showDraftManagement(_ sender: Any?) {
        guard !restoringWorkspace else { return }
        let a = NSAlert(); a.messageText = "会话与恢复草稿"
        a.informativeText = "恢复草稿在本机按文档后台保存，不会自动写回原文件。手动关闭标签会移除对应会话与草稿；退出时可选择保留草稿。"
        let recover = NSButton(checkboxWithTitle: "自动保存恢复草稿", target: nil, action: nil); recover.state = recoveryEnabled ? .on : .off
        let session = NSButton(checkboxWithTitle: "启动时恢复上次标签会话", target: nil, action: nil); session.state = restoreSessionEnabled ? .on : .off
        let currentDraft = NSButton(checkboxWithTitle: "当前文件允许保存草稿", target: nil, action: nil); currentDraft.state = active?.recoverDraft == false ? .off : .on; currentDraft.isEnabled = active != nil && active?.file.isReadOnlyTail != true
        let time = lastDraftSave.map { DateFormatter.localizedString(from: $0, dateStyle: .none, timeStyle: .medium) } ?? "本次尚未保存"
        let detail = label("最近成功写入：" + time)
        let content = NSStackView(views: [recover, session, currentDraft, detail]); content.orientation = .vertical; content.alignment = .leading; content.spacing = 12
        content.frame = NSRect(x: 0, y: 0, width: 400, height: 125); a.accessoryView = content
        a.addButton(withTitle: "应用"); a.addButton(withTitle: "取消"); a.addButton(withTitle: "清除已存草稿")
        let answer = runDocumentModal({ a.runModal() })
        if answer == .alertThirdButtonReturn { clearDraftFiles(); return }
        guard answer == .alertFirstButtonReturn else { return }
        if recoveryEnabled && recover.state == .off {
            guard alert("关闭恢复并清除已存草稿？", "当前编辑内容仍在窗口内，但关闭后无法依靠草稿恢复，请及时保存原文件。", buttons: ["关闭并清除", "取消"]) == .alertFirstButtonReturn else { return }
        }
        recoveryEnabled = recover.state == .on; restoreSessionEnabled = session.state == .on
        preferenceDefaults.set(recoveryEnabled, forKey: "recoveryEnabled"); preferenceDefaults.set(restoreSessionEnabled, forKey: "restoreSession")
        if let tab = active, !tab.file.isReadOnlyTail {
            tab.recoverDraft = currentDraft.state == .on
            if let path = tab.file.url?.standardizedFileURL.path {
                var excluded = excludedDraftPaths
                if tab.recoverDraft { excluded.remove(path) } else { excluded.insert(path) }
                excludedDraftPaths = excluded
            }
        }
        writeRecovery(); updateStatus("会话与草稿设置已更新")
    }

    @objc func toggleCurrentDraftRecovery(_ sender: Any?) {
        guard let tab = active, !tab.file.isReadOnlyTail else { return }
        if tab.recoverDraft && alert("排除此文档的恢复草稿？", "当前内容仍在编辑器中，已存草稿会清除；关闭前请保存原文件。", buttons: ["排除并清除", "取消"]) != .alertFirstButtonReturn { return }
        tab.recoverDraft.toggle()
        if let path = tab.file.url?.standardizedFileURL.path {
            var paths = excludedDraftPaths
            if tab.recoverDraft { paths.remove(path) } else { paths.insert(path) }
            excludedDraftPaths = paths
        }
        writeRecovery(); updateStatus(tab.recoverDraft ? "当前文档允许恢复草稿" : "当前文档已排除恢复草稿")
    }

    func clearDraftFiles() {
        guard alert("清除全部恢复草稿？", "不会删除原文件或窗口内的编辑内容。继续编辑后，已启用恢复的文档会重新生成草稿。", buttons: ["清除", "取消"]) == .alertFirstButtonReturn else { return }
        recoveryTask?.cancel(); persistenceGeneration += 1
        workspace.clearDrafts { [weak self] error in
            if let error = error { self?.showError(error) }
            else { self?.lastDraftSave = nil; self?.updateStatus("已清除草稿 · 继续编辑后按设置重新保存") }
        }
    }

    @objc func showRestoreNotices(_ sender: Any?) {
        _ = alert("会话恢复详情", restoreNotices.isEmpty ? "没有恢复错误。" : restoreNotices.joined(separator: "\n"), buttons: ["关闭"])
    }

    func rememberPosition(_ tab: ReaderTab) {
        guard let path = tab.file.url?.path, !tab.file.isReadOnlyTail else { return }
        var positions = preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
        positions[path] = [Double(tab.selection.location), Double(tab.selection.length), Double(tab.scroll.x), Double(tab.scroll.y), Double(tab.readingScroll.y), tab.isReading ? 1 : 0, Double(tab.sourceAnchor)]
        if positions.count > 100 { positions = positions.filter { recent.prefix(80).contains($0.key) || $0.key == path } }
        preferenceDefaults.set(positions, forKey: "positions")
    }

    func restorePosition(_ tab: ReaderTab) {
        guard let path = tab.file.url?.path, !tab.file.isReadOnlyTail else { return }
        do {
            if try readingListStore.reconcileIdentity(path: path) || readingListStore.invalidatedPaths.contains(path) {
                tab.sourceAnchor = 0; tab.selection = NSRange(location: 0, length: 0)
                tab.hasWorkspacePosition = true
                pendingFileOffsets[path] = 0
                return
            }
        } catch { updateStatus("文件身份无法读取 · \(error.localizedDescription)") }
        if let item = readingListStore.item(for: path) {
            tab.sourceAnchor = min(item.sourceAnchor, tab.file.text.utf16.count)
            tab.selection = NSRange(location: tab.sourceAnchor, length: 0)
            tab.hasWorkspacePosition = true
            return
        }
        guard let p = (preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]])?[path], p.count >= 5,
              p.allSatisfy({ $0.isFinite && $0 >= 0 && $0 < 100_000_000 }) else { return }
        tab.selection = NSRange(location: Int(p[0]), length: Int(p[1]))
        tab.scroll = NSPoint(x: p[2], y: p[3]); tab.readingScroll = NSPoint(x: 0, y: p[4])
        if p.count >= 7 { tab.isReading = p[5] == 1; tab.sourceAnchor = min(Int(p[6]), tab.file.text.utf16.count) }
    }

    func recordReadingPosition(explicitSelection: Bool = false) throws {
        guard !restoringWorkspace, !changing, let tab = active, !tab.file.isReadOnlyTail, let path = tab.file.url?.path else { return }
        if explicitSelection { suppressedReadingPaths.remove(path) }
        guard !suppressedReadingPaths.contains(path), explicitSelection || readingListStore.item(for: path) != nil else { return }
        let anchor = min(max(0, tab.sourceAnchor), tab.file.text.utf16.count)
        let progress = min(1, max(0, Double(anchor) / Double(max(1, tab.file.text.utf16.count))))
        let line = sourceLine(at: anchor)
        if !explicitSelection, let previous = readingListStore.item(for: path),
           previous.sourceAnchor == anchor, previous.lastLine == line,
           previous.progress == (previous.completed ? 1 : progress) { return }
        _ = try readingListStore.upsert(path: path, progress: progress, sourceAnchor: anchor,
                                       lastLine: line, lastOpenedAt: explicitSelection ? Date() : nil)
    }

    func updateReadingListProgress() {
        guard !restoringWorkspace, !changing, !restoringLocation else { return }
        do { try recordReadingPosition() } catch { updateStatus("阅读清单更新失败 · \(error.localizedDescription)"); return }
        readingListSaveTask?.cancel()
        let task = DispatchWorkItem { [weak self] in
            guard let self else { return }
            do { try self.readingListStore.save(); self.onHomeStateChange?() }
            catch { self.updateStatus("阅读清单写入失败 · \(error.localizedDescription)") }
        }
        readingListSaveTask = task; DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: task)
    }

    func confirmDocumentsClosure(allowKeep: Bool = false, skipUntitled: Bool = false) -> (confirmed: Bool, discarded: Set<UUID>) {
        stashCurrent()
        let selectedID = active?.file.id
        defer { if let index = tabs.firstIndex(where: { $0.file.id == selectedID }) { selectTab(index) } }
        var discarded = Set<UUID>()
        for index in tabs.indices where !tabs[index].file.isReadOnlyTail && tabs[index].file.isDirty && (!tabs[index].file.text.isEmpty || tabs[index].file.url != nil || tabs[index].file.suggestedName != nil && !tabs[index].automaticallyNamed) {
            selectTab(index)
            let tab = tabs[index]
            if skipUntitled && tab.file.url == nil && recoveryEnabled && tab.recoverDraft { continue }
            let canKeep = allowKeep && recoveryEnabled && tab.recoverDraft
            let choices = canKeep ? ["保存", "取消", "保留草稿", "不保存"] : ["保存", "取消", "不保存"]
            let detail = canKeep ? "可保存原文件，或保留本机草稿供下次恢复。" : "此文档没有启用恢复草稿，退出前请保存或明确放弃修改。"
            let result = alert("如何处理“\(tab.file.title)”的修改？", detail, buttons: choices)
            let choice = result.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            guard (0..<choices.count).contains(choice) else { return (false, []) }
            if result == .alertSecondButtonReturn { return (false, []) }
            if result == .alertFirstButtonReturn && !saveCurrent() { return (false, []) }
            if (!canKeep && result == .alertThirdButtonReturn) || (canKeep && result.rawValue == NSApplication.ModalResponse.alertFirstButtonReturn.rawValue + 3) { discarded.insert(tab.file.id) }
        }
        return (true, discarded)
    }

    func confirmQuit() -> Bool {
        if shuttingDown { return true }
        guard modalDepth == 0 else { return false }
        if restoringWorkspace { updateStatus("正在恢复上次会话，请稍候再退出"); return false }
        let outcome = confirmDocumentsClosure(allowKeep: true, skipUntitled: recoveryEnabled)
        guard outcome.confirmed else { return false }
        do { try homeRecordCurrentReading() } catch { updateStatus("阅读清单保存失败 · \(error.localizedDescription)"); return false }
        recoveryTask?.cancel()
        if !tabs.isEmpty {
            stashCurrent()
            let snapshot = workspaceSnapshot(discarding: outcome.discarded)
            let result = workspace.saveAndWait(session: snapshot.0, drafts: snapshot.1)
            if !result.errors.isEmpty { updateStatus("会话或草稿保存失败"); showPersistenceErrors(result.errors); return false }
        } else { workspace.flush() }
        automaticSaveTimer?.invalidate(); automaticSaveTimer = nil
        shuttingDown = true
        return true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !restoringWorkspace, modalDepth == 0 else { return false }
        let outcome = confirmDocumentsClosure(skipUntitled: recoveryEnabled)
        guard outcome.confirmed else { return false }
        do { try homeRecordCurrentReading() } catch { updateStatus("阅读清单保存失败 · \(error.localizedDescription)"); return false }
        recoveryTask?.cancel(); searchTask?.cancel(); searchCancellation?.cancel(); searchCancellation = nil; searchVersion += 1
        let snapshot = workspaceSnapshot(discarding: outcome.discarded)
        let result = workspace.saveAndWait(session: snapshot.0, drafts: snapshot.1)
        if !result.errors.isEmpty {
            updateStatus("关闭前的会话或草稿保存失败")
            showPersistenceErrors(result.errors)
            return false
        }
        return true
    }

    @objc func keepExternalEdits(_ sender: Any?) {
        externalConflictID = nil
        for control in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { control.isHidden = true }
        updateContextToolbar(); updateStatus("当前修改已保留，保存时仍会检查磁盘冲突")
    }
    @objc func acceptExternalVersion(_ sender: Any?) {
        reloadDocument(sender)
        if active?.file.id != externalConflictID {
            externalConflictID = nil
            for control in [keepExternalButton!, acceptExternalButton!, recheckExternalButton!] { control.isHidden = true }
            updateContextToolbar(); updateStatus("已接纳磁盘版本")
        }
    }
    @objc func recheckExternalVersion(_ sender: Any?) { if let tab = active { checkExternalFile(tab) } }

    func scheduleRecovery() {
        guard !restoringWorkspace && !shuttingDown else { return }
        recoveryTask?.cancel()
        let task = DispatchWorkItem { [weak self] in self?.writeRecovery() }; recoveryTask = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: task)
    }

    func startAutomaticSaveTimer() {
        automaticSaveTimer?.invalidate()
        automaticSaveTimer = Timer.scheduledTimer(withTimeInterval: Self.automaticSaveInterval, repeats: true) { [weak self] _ in
            self?.automaticSaveUntitledDocuments()
            self?.recordAutomaticHistorySnapshots()
        }
    }

    func automaticSaveUntitledDocuments() {
        guard recoveryEnabled, !restoringWorkspace, !shuttingDown else { return }
        stashCurrent()
        let drafts = tabs.filter { tab in
            !tab.file.isReadOnlyTail && tab.file.url == nil && tab.recoverDraft && tab.file.isDirty
                && (!tab.file.text.isEmpty || (tab.file.suggestedName != nil && !tab.automaticallyNamed))
        }.map { $0.file.recoverySnapshot() }
        guard !drafts.isEmpty else { return }
        persistenceGeneration += 1
        let generation = persistenceGeneration
        workspace.saveDraftsOnly(drafts) { [weak self] result in
            guard let self, generation == self.persistenceGeneration, !self.shuttingDown else { return }
            if result.errors.isEmpty {
                self.lastDraftSave = result.savedAt
                self.updateStatus("临时草稿已自动保存")
                self.statusLeft.toolTip = "最近自动保存：" + DateFormatter.localizedString(from: result.savedAt, dateStyle: .none, timeStyle: .medium)
            } else {
                self.updateStatus("自动保存草稿失败 · 请手动保存")
                self.statusLeft.toolTip = result.errors.joined(separator: "\n")
            }
        }
    }

    func automaticSaveUntitledDocumentsForTests() { automaticSaveUntitledDocuments() }

    func workspaceSnapshot(discarding ids: Set<UUID> = []) -> (WorkspaceSession, [TextFile.RecoverySnapshot]) {
        let visible = tabs.filter { !$0.file.isReadOnlyTail && (!ids.contains($0.file.id) || $0.file.url != nil) }
        let entries = visible.map { tab in
            WorkspaceEntry(id: tab.file.id, path: tab.file.url?.path, isReading: tab.isReading, sourceAnchor: tab.sourceAnchor,
                           selectionLocation: tab.selection.location, selectionLength: tab.selection.length,
                           automaticKind: tab.automaticKind, kindRaw: tab.kind.rawValue, recoverDraft: tab.recoverDraft)
        }
        let drafts = recoveryEnabled ? visible.filter { !ids.contains($0.file.id) && $0.recoverDraft && $0.file.isDirty && (!$0.file.text.isEmpty || $0.file.url != nil || $0.file.suggestedName != nil && !$0.automaticallyNamed) }.map { $0.file.recoverySnapshot() } : []
        let draftIDs = Set(drafts.map { $0.id })
        let storedEntries = restoreSessionEnabled ? entries : entries.filter { draftIDs.contains($0.id) }
        return (WorkspaceSession(version: 1, entries: storedEntries, activeID: storedEntries.contains(where: { $0.id == active?.file.id }) ? active?.file.id : nil), drafts)
    }

    func writeRecovery() {
        guard !shuttingDown && !restoringWorkspace else { return }
        stashCurrent()
        let value = workspaceSnapshot()
        persistenceGeneration += 1; let generation = persistenceGeneration
        workspace.save(session: value.0, drafts: value.1) { [weak self] result in
            guard let self = self, generation == self.persistenceGeneration, !self.shuttingDown else { return }
            if result.errors.isEmpty { self.lastDraftSave = result.savedAt }
            else { self.updateStatus("本机会话/草稿部分保存失败 · 请保存原文件"); self.statusLeft.toolTip = result.errors.joined(separator: "\n") }
        }
    }

    func writeRecoveryAndWait() {
        guard !shuttingDown && !restoringWorkspace else { return }
        let result = persistRecoveryAndWait()
        if !result.errors.isEmpty {
            updateStatus("原文件已保存，但临时草稿清理失败")
            statusLeft.toolTip = result.errors.joined(separator: "\n")
        }
    }

    func persistRecoveryAndWait() -> WorkspaceSaveResult {
        recoveryTask?.cancel()
        stashCurrent()
        let value = workspaceSnapshot()
        persistenceGeneration += 1
        let result = workspace.saveAndWait(session: value.0, drafts: value.1)
        if result.errors.isEmpty { lastDraftSave = result.savedAt }
        return result
    }

    func restoreWorkspace() {
        restoringWorkspace = true; editor.isEditable = false; updateStatus("正在恢复上次会话…")
        workspace.load(invalidatedPaths: readingListStore.invalidatedPaths) { [weak self] result in
            guard let self = self else { return }
            let loaded = result.entries.filter { self.restoreSessionEnabled || $0.file.isDirty }
            if !loaded.isEmpty {
                self.tabs = loaded.map { loaded in
                    let tab = ReaderTab(loaded.file), entry = loaded.entry
                    if let path = tab.file.url?.path { _ = try? self.readingListStore.reconcileIdentity(path: path) }
                    tab.isReading = entry.isReading; tab.sourceAnchor = max(0, min(entry.sourceAnchor, tab.file.text.utf16.count)); tab.hasWorkspacePosition = true
                    tab.selection = NSRange(location: max(0, entry.selectionLocation), length: max(0, entry.selectionLength))
                    if let path = tab.file.url?.path, let item = self.readingListStore.item(for: path) {
                        tab.sourceAnchor = min(max(0, item.sourceAnchor), tab.file.text.utf16.count)
                        if tab.selection.location != tab.sourceAnchor { tab.selection = NSRange(location: tab.sourceAnchor, length: 0) }
                    }
                    if let path = tab.file.url?.path, self.readingListStore.invalidatedPaths.contains(path) {
                        tab.sourceAnchor = 0; tab.selection = NSRange(location: 0, length: 0)
                    }
                    tab.automaticKind = entry.automaticKind
                    if !entry.automaticKind { tab.kind = TextKind(rawValue: entry.kindRaw) ?? tab.kind }
                    tab.recoverDraft = entry.recoverDraft && !(tab.file.url.map { self.excludedDraftPaths.contains($0.path) } ?? false)
                    return tab
                }
                if let index = loaded.firstIndex(where: { $0.entry.id == result.activeID }) { self.current = index }
                else {
                    let recent = self.readingListStore.items.sorted { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }
                    self.current = recent.compactMap { item in self.tabs.firstIndex { $0.file.url?.path == item.path } }.first ?? 0
                }
            }
            self.restoringWorkspace = false; self.editor.isEditable = true
            if self.tabs.isEmpty {
                if self.createsInitialDocument { self.newDocument(nil) }
            } else { self.selectTab(min(self.current, self.tabs.count - 1), stash: false) }
            self.restoreNotices.append(contentsOf: result.warnings)
            if self.restoreSessionEnabled, result.activeWasInvalidated, self.deferredOpenURLs.isEmpty {
                for item in self.readingListStore.items.sorted(by: { ($0.lastOpenedAt ?? $0.updatedAt) > ($1.lastOpenedAt ?? $1.updatedAt) }) {
                    guard FileManager.default.isReadableFile(atPath: item.path) else { continue }
                    if let index = self.tabs.firstIndex(where: { $0.file.url?.path == item.path }) {
                        self.selectTab(index, stash: false); break
                    }
                    do {
                        let file = try TextFile.open(URL(fileURLWithPath: item.path))
                        let tab = ReaderTab(file); self.restorePosition(tab); self.tabs.append(tab)
                        self.selectTab(self.tabs.count - 1, stash: false); break
                    } catch {
                        self.unavailableReadingPaths.insert(item.path)
                        self.restoreNotices.append("未能重新打开 \(URL(fileURLWithPath: item.path).lastPathComponent)：\(error.localizedDescription)")
                    }
                }
            }
            do { try self.homeRecordCurrentReading() }
            catch { self.restoreNotices.append("阅读清单保存失败：\(error.localizedDescription)") }
            var positions = self.preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
            for tab in self.tabs {
                guard let path = tab.file.url?.path, self.readingListStore.invalidatedPaths.contains(path) else { continue }
                positions.removeValue(forKey: path)
                if self.pendingFileOffsets[path] != nil { self.pendingFileOffsets[path] = 0 }
                self.readingListStore.acknowledgeInvalidation(path: path)
            }
            self.preferenceDefaults.set(positions, forKey: "positions")
            if !result.warnings.isEmpty { self.updateStatus("部分会话未能恢复 · 文件菜单可查看详情") }
            else if !loaded.isEmpty { self.updateStatus("已恢复 \(loaded.count) 个标签") }
            let urls = self.deferredOpenURLs; self.deferredOpenURLs = []
            if !urls.isEmpty { self.openURLs(urls, fromHome: false) }
            if self.pendingNewDocument { self.pendingNewDocument = false; self.newDocument(nil) }
            self.onHomeStateChange?()
        }
    }

    func showPersistenceErrors(_ messages: [String]) {
        _ = alert("本机状态未完整保存", messages.joined(separator: "\n"), buttons: ["知道了"])
    }

    func checkExternalFile(_ tab: ReaderTab) {
        guard !externalCheckRunning, !restoringWorkspace, modalDepth == 0, !tab.file.isReadOnlyTail, let url = tab.file.url else { return }
        externalCheckRunning = true
        let id = tab.file.id, snapshot = tab.file.recoverySnapshot(), wasDirty = tab.file.isDirty, oldText = tab.file.text
        fileOpenQueue.async { [weak self] in
            let result = Result { () -> TextFile? in
                let captured = try TextFile.restore(snapshot: snapshot)
                guard try captured.diskChanged() else { return nil }
                if wasDirty { return captured }
                return try TextFile.open(url)
            }
            DispatchQueue.main.async {
                guard let self = self else { return }; self.externalCheckRunning = false
                self.performDocumentMutation {
                    guard self.active?.file.id == id, tab.file.text == oldText,
                          tab.file.url?.standardizedFileURL == url.standardizedFileURL else { return }
                    switch result {
                    case .success(nil): break
                    case .success(let updated?):
                        if wasDirty || tab.file.isDirty {
                            self.externalConflictID = tab.file.id
                            for control in [self.keepExternalButton!, self.acceptExternalButton!, self.recheckExternalButton!] { control.isHidden = false }
                            self.updateContextToolbar(); self.updateStatus("磁盘文件已变化 · 当前修改已保留，保存时需处理冲突"); return
                        }
                        self.stashCurrent()
                        let replacement = ReaderTab(updated); replacement.isReading = tab.isReading; replacement.splitPreview = tab.splitPreview
                        let identityChanged = (try? self.readingListStore.reconcileIdentity(path: url.path)) ?? false
                        replacement.sourceAnchor = identityChanged ? 0 : TextAnchorMapper.map(oldText: oldText, newText: updated.text, oldAnchor: tab.sourceAnchor)
                        let selectionStart = TextAnchorMapper.map(oldText: oldText, newText: updated.text, oldAnchor: tab.selection.location)
                        let selectionEnd = TextAnchorMapper.map(oldText: oldText, newText: updated.text,
                                                                 oldAnchor: tab.selection.location + tab.selection.length)
                        replacement.selection = identityChanged ? NSRange(location: 0, length: 0) : NSRange(location: selectionStart, length: max(0, selectionEnd - selectionStart))
                        replacement.hasWorkspacePosition = true; replacement.recoverDraft = tab.recoverDraft
                        replacement.automaticKind = tab.automaticKind; if !tab.automaticKind { replacement.kind = tab.kind }
                        self.tabs[self.current] = replacement; self.selectTab(self.current, stash: false)
                        self.readingListStore.acknowledgeInvalidation(path: url.path)
                        self.updateReadingListProgress(); self.updateStatus("已读取磁盘最新内容")
                    case .failure: self.updateStatus("磁盘文件暂不可读 · 窗口正文已保留，可重试")
                    }
                }
            }
        }
    }
}

// Home uses the reader's existing stores and settings. Auxiliary panels can be
// presented relative to Home without showing or creating a document window.
extension ReaderWindow {
    var homeCurrentTitle: String? { active?.file.title }
    func homeSetWorkspaceRoot(_ root: URL) {
        let canonical = root.standardizedFileURL
        workspaceRoot = canonical
        preferenceDefaults.set(canonical.path, forKey: "workspaceRoot")
    }
    func homeSetPinned(_ item: ReadingListItem, pinned: Bool) throws {
        try readingListStore.upsert(path: item.path, pinned: pinned)
        try readingListStore.save(); onHomeStateChange?()
    }
    var homeTheme: ReaderTheme { theme }
    var homeReadings: [ReadingListItem] { readingListStore.items }
    var homeUnavailablePaths: Set<String> { unavailableReadingPaths }
    var homeHasPendingMetadata: Bool { readingListStore.hasUnsavedChanges || annotationStore.hasUnsavedChanges || relocationNeedsSave }
    var homeAnnotations: [DocumentAnnotation] { annotationStore.items }
    var homeOpenDocumentText: [String: String] {
        Dictionary(tabs.compactMap { tab in tab.file.url.map { ($0.standardizedFileURL.path, tab.file.text) } },
                   uniquingKeysWith: { first, _ in first })
    }
    var homeWarnings: [String] {
        Array(Set(restoreNotices + [readingListStore.lastWarning, annotationStore.lastWarning].compactMap { $0 })).sorted()
    }
    var homeQuickItems: [QuickOpenItem] {
        let openItems = tabs.map { QuickOpenItem(id: "tab:" + $0.file.id.uuidString, title: $0.file.title, subtitle: $0.file.url?.path ?? "未保存文档", isOpen: true) }
        var seen = Set(tabs.compactMap { $0.file.url?.standardizedFileURL.path })
        let recentItems = recent.compactMap { raw -> QuickOpenItem? in
            let std = URL(fileURLWithPath: raw).standardizedFileURL.path
            guard seen.insert(std).inserted else { return nil }
            return QuickOpenItem(id: "path:" + std, title: URL(fileURLWithPath: std).lastPathComponent, subtitle: std, isOpen: false)
        }
        let workspaceItems = collectWorkspaceQuickItems(excluding: seen)
        let themeCommands = ReaderThemeID.allCases.map { candidate in
            QuickOpenItem(id: "command:theme-\(candidate.rawValue)", title: "主题：\(candidate.label)", subtitle: "命令 · \(candidate.detail)", isOpen: false, badge: "命令")
        }
        return openItems + recentItems + workspaceItems + themeCommands
    }
    func homeOpenLocation(path: String, sourceAnchor: Int) {
        let url = URL(fileURLWithPath: path).standardizedFileURL
        pendingFileOffsets[url.path] = max(0, sourceAnchor)
        pendingHomePaths.insert(url.path)
        openURLs([url])
    }
    func homeActivateQuickItem(_ id: String) {
        if id.hasPrefix("tab:"), let index = tabs.firstIndex(where: { $0.file.id.uuidString == String(id.dropFirst(4)) }) {
            if isHomePresented?() == true, tabs[index].file.url != nil {
                stashCurrent(); prepareHomeOpening(tabs[index])
                selectTab(index, stash: false, userInitiated: true)
            } else { selectTab(index, userInitiated: true) }
            onDocumentActivated?()
        } else if id.hasPrefix("path:") {
            openURLs([URL(fileURLWithPath: String(id.dropFirst(5)))])
        } else if id.hasPrefix("workspace:") {
            openURLs([URL(fileURLWithPath: String(id.dropFirst("workspace:".count)))])
        } else if id.hasPrefix("command:theme-") {
            let raw = String(id.dropFirst("command:theme-".count))
            if let targetTheme = ReaderThemeID(rawValue: raw) {
                switchReaderTheme(targetTheme)
            }
        }
    }
    func prepareHomeOpening(_ tab: ReaderTab) {
        if let path = tab.file.url?.standardizedFileURL.path, pendingFileOffsets[path] == nil {
            pendingFileOffsets[path] = tab.sourceAnchor
        }
        tab.isReading = tab.opensForReadingFromHome
    }
    func homeRecordCurrentReading() throws {
        guard !restoringWorkspace else { return }
        stashCurrent()
        try recordReadingPosition()
        readingListSaveTask?.cancel()
        try readingListStore.save()
    }
    func homeRemoveReading(_ item: ReadingListItem) throws {
        suppressedReadingPaths.insert(item.path)
        _ = readingListStore.remove(path: item.path)
        try readingListStore.save()
    }
    func homeRelocateReading(_ item: ReadingListItem, to url: URL) throws {
        let old = URL(fileURLWithPath: item.path).standardizedFileURL.path
        let new = url.standardizedFileURL.path
        guard old != new else { return }
        func invalid(_ message: String) -> NSError {
            NSError(domain: "Qingyue.Home", code: 2, userInfo: [NSLocalizedDescriptionKey: message])
        }
        guard !restoringWorkspace, !shuttingDown, modalDepth == 0 else { throw invalid("请等待当前操作完成后重新定位。") }
        guard url.isFileURL, new.hasPrefix("/"), !new.contains("\0"), new.utf8.count <= 4096,
              readingListStore.item(for: old)?.id == item.id else { throw invalid("这条阅读记录已变化或目标路径无效，请刷新后重试。") }
        let oldResolved = TextFile.locationIdentity(URL(fileURLWithPath: old))
        let destination = TextFile.locationIdentity(url)
        guard !FileManager.default.fileExists(atPath: old) || oldResolved == destination else {
            throw invalid("原位置仍有文件，或链接目标已改变。请先检查原位置，避免迁移其他文件的阅读记录。")
        }
        let sourceTabs = tabs.filter { tab in
            guard let location = tab.file.url else { return false }
            return location.standardizedFileURL.path == old || TextFile.locationIdentity(location) == oldResolved
                || tab.file.loadedFileURLForIdentity == oldResolved
        }
        guard sourceTabs.count <= 1 else { throw invalid("原位置存在多份缓冲区，请先分别保存后重试。") }
        guard !readingListStore.items.contains(where: {
            $0.id != item.id && TextFile.locationIdentity(URL(fileURLWithPath: $0.path)) == oldResolved
        }) else { throw invalid("原文件存在多条别名阅读记录，请先保留一条记录再重新定位；正文和批注仍保留。") }
        guard !tabs.contains(where: { tab in
            !sourceTabs.contains(where: { $0 === tab }) && (tab.file.url.map(TextFile.locationIdentity) == destination
                || tab.file.loadedFileURLForIdentity == destination)
        }), !readingListStore.items.contains(where: {
            $0.id != item.id && TextFile.locationIdentity(URL(fileURLWithPath: $0.path)) == destination
        }) else { throw invalid("目标文件已有标签或阅读记录，请先处理该文档，避免覆盖其他编辑内容或阅读进度。") }
        guard !openingPaths.contains(where: {
            let identity = TextFile.locationIdentity(URL(fileURLWithPath: $0))
            return identity == oldResolved || identity == destination
        }) else { throw invalid("文件正在打开，请完成后再重新定位。") }
        try sourceTabs.first?.file.validateRelocation(to: url)
        if sourceTabs.isEmpty { _ = try TextFile.open(url) }
        let sourcePath = sourceTabs.first?.file.url?.standardizedFileURL.path
        let knownPaths = recent + Array((preferenceDefaults.dictionary(forKey: "positions") ?? [:]).keys)
            + Array(excludedDraftPaths) + Array(pendingFileOffsets.keys) + Array(pendingHomePaths)
            + annotationStore.items.compactMap(\.path) + bookmarkStore.items.compactMap(\.path)
        let oldPaths = Set([old] + sourceTabs.compactMap { $0.file.url?.standardizedFileURL.path }
            + knownPaths.filter { TextFile.locationIdentity(URL(fileURLWithPath: $0)) == oldResolved })

        stashCurrent()
        try sourceTabs.first?.file.relocate(to: url)
        try readingListStore.relocate(path: old, to: new)
        for tab in sourceTabs { tab.sourceAnchor = 0; tab.selection = NSRange(location: 0, length: 0); tab.scroll = .zero; tab.readingScroll = .zero; tab.hasWorkspacePosition = true }
        let documentID = sourceTabs.first?.file.id
            ?? annotationStore.items.first(where: { $0.path == old })?.documentID
            ?? bookmarkStore.items.first(where: { $0.path == old })?.documentID ?? UUID()
        for path in oldPaths {
            _ = annotationStore.migratePath(documentID: documentID, oldPath: path, newPath: new)
            _ = bookmarkStore.migratePath(documentID: documentID, oldPath: path, newPath: new)
        }
        recent = Array(NSOrderedSet(array: recent.map { oldPaths.contains($0) ? new : $0 })) as? [String] ?? recent
        var positions = preferenceDefaults.dictionary(forKey: "positions") as? [String: [Double]] ?? [:]
        let position = sourcePath.flatMap { positions[$0] } ?? positions[old]
        for path in oldPaths { positions.removeValue(forKey: path) }
        if position != nil { positions[new] = [0, 0, 0, 0, 0, 1, 0] }
        preferenceDefaults.set(positions, forKey: "positions")
        var excluded = excludedDraftPaths
        if !excluded.isDisjoint(with: oldPaths) { excluded.subtract(oldPaths); excluded.insert(new) }; excludedDraftPaths = excluded
        for path in oldPaths {
            if pendingFileOffsets.removeValue(forKey: path) != nil { pendingFileOffsets[new] = 0 }
            if pendingHomePaths.remove(path) != nil { pendingHomePaths.insert(new) }
        }
        let invalidatedPaths = Set(oldPaths.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().standardizedFileURL.path })
            .union([oldResolved.path, destination.path])
        for path in invalidatedPaths { openPathRevisions[path, default: 0] += 1 }
        readingListSaveTask?.cancel()
        for tab in sourceTabs { tab.releasePresentation(); tab.updateKindAfterPathChange() }
        if sourceTabs.contains(where: { $0 === active }) {
            installedPresentation = nil
            selectTab(current, stash: false)
        }
        readingListStore.acknowledgeInvalidation(path: new)
        refreshTabs(); refreshRecent(); refreshRecentMenu()
        relocationNeedsSave = true
        try homeRetrySave()
    }
    func homeRetrySave() throws {
        var errors: [String] = []
        errors += annotationStore.save().errors
        let wasRelocating = relocationNeedsSave
        if wasRelocating {
            do { try bookmarkStore.save() } catch { errors.append(error.localizedDescription) }
            errors += persistRecoveryAndWait().errors
        }
        readingListSaveTask?.cancel()
        do { try readingListStore.save() } catch { errors.append(error.localizedDescription) }
        if wasRelocating { relocationNeedsSave = !errors.isEmpty }
        if !errors.isEmpty { throw NSError(domain: "Qingyue.Home", code: 3, userInfo: [NSLocalizedDescriptionKey: errors.joined(separator: "；")]) }
    }
    func homePresentPreferences(relativeTo parent: NSWindow?) {
        if preferencesController == nil { preferencesController = PreferencesWindowController(state: preferencesState) }
        preferencesController?.onChange = { [weak self] state in self?.applyPreferences(state) }
        preferencesController?.update(state: preferencesState)
        preferencesController?.present(relativeTo: parent)
    }
    func homePresentReadingList(relativeTo parent: NSWindow?) {
        let controller = ReadingListWindow(store: readingListStore)
        controller.sourceLengthProvider = { [weak self] item in self?.homeOpenDocumentText[item.path]?.utf16.count }
        controller.onChange = { [weak self] in self?.onHomeStateChange?() }
        controller.openItem = { [weak self] item in self?.homeOpenLocation(path: item.path, sourceAnchor: item.sourceAnchor) }
        retainResource(controller); controller.present(relativeTo: parent)
    }
    func homePresentAnnotations(relativeTo parent: NSWindow?) {
        let controller = AnnotationPanelWindow(store: annotationStore, documentID: nil, path: nil, theme: theme)
        controller.jump = { [weak self] annotation in
            guard let self else { return }
            if let path = annotation.path { self.homeOpenLocation(path: path, sourceAnchor: annotation.sourceStart) }
            else if let index = self.tabs.firstIndex(where: { $0.file.id == annotation.documentID }) {
                self.selectTab(index, userInitiated: true); self.scrollToSource(annotation.sourceStart); self.onDocumentActivated?()
            }
        }
        controller.onChange = { [weak self] in self?.onHomeStateChange?() }
        retainResource(controller); controller.present(relativeTo: parent)
    }
    func homePresentWorkspace(root: URL, relativeTo parent: NSWindow?) {
        workspaceRoot = root.standardizedFileURL
        preferenceDefaults.set(workspaceRoot?.path, forKey: "workspaceRoot")
        let controller = WorkspaceBrowserWindow(rootURL: root, defaults: preferenceDefaults)
        controller.openFile = { [weak self] url in self?.openURLs([url]) }
        controller.rootChanged = { [weak self] root in
            self?.workspaceRoot = root
            self?.preferenceDefaults.set(root.path, forKey: "workspaceRoot")
        }
        controller.window?.appearance = parent?.appearance
        retainResource(controller); controller.showWindow(nil)
    }
    func homePrepareForReturn() { stashCurrent() }
    func homeApplyRhythm(_ rhythm: String) {
        guard let mode = ReadingRhythm(rawValue: rhythm) else { return }
        let anchor = active?.sourceAnchor ?? 0
        mode.persist(in: preferenceDefaults)
        let typography = mode.typography(in: preferenceDefaults)
        readingFontName = typography.fontName
        readingLineSpacing = CGFloat(typography.lineSpacing)
        readingParagraphSpacing = CGFloat(typography.paragraphSpacing)
        readingWidth = CGFloat(typography.width)
        for tab in tabs { tab.releasePresentation() }
        if reading || active?.splitPreview == true { renderReading(); scrollToSource(anchor) }
    }
}
