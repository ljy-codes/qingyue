import AppKit

/// Regression coverage for the default homepage. Fixtures and preferences live
/// under a temporary root; tests exercise actual controls and callbacks.
@main
struct ReadingHomeWindowTests {
    private static var checks = 0

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-home-\(UUID().uuidString)")
        let suite = "qingyue-home-tests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer {
            NSApplication.shared.windows.forEach { $0.orderOut(nil) }
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: directory)
        }
        try verifyRhythmRestoration(directory: directory)
        try verifyPresentation(directory: directory, defaults: defaults)
        try verifyReadingSelection(directory: directory, defaults: defaults)
        try verifyHeroAppearanceMatrix(directory: directory, defaults: defaults)
        try verifyRecoveryWarnings(directory: directory, defaults: defaults)
        try verifyMetadataRetry(directory: directory, defaults: defaults)
        print("ReadingHomeWindowTests: \(checks) checks passed")
    }

    private static func verifyRhythmRestoration(directory: URL) throws {
        let suite = "qingyue-home-rhythm-tests-" + UUID().uuidString
        let defaults = HomeRhythmTestDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let support = directory.appendingPathComponent("RhythmSupport")
        let cases: [(Any?, String)] = [(nil, "still"), ("unknown", "still"), (17, "still"), ("still", "still"), ("loom", "loom"), ("ink", "ink")]
        for (stored, expected) in cases {
            defaults.set(stored, forKey: ReadingRhythm.preferenceKey)
            let before = defaults.persistentDomain(forName: suite) ?? [:]
            defaults.writes = 0
            let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
            var callbacks: [String] = []
            home.onChangeRhythm = { callbacks.append($0) }
            let root = try require(home.window?.contentView, "restored rhythm has a homepage")
            home.reload()
            home.apply(snapshot: ReadingHomeSnapshot())
            home.showWindow(nil)
            try expect(home.rhythm == expected, "homepage restores valid rhythms and falls back for missing or invalid values")
            try expect((try region("HomeRhythm-" + expected, root) as? NSButton)?.state == .on, "restored rhythm is visibly selected")
            try expect((try region("HomeQuotes", root)).isHiddenOrHasHiddenAncestor == (expected == "still"), "restored rhythm controls the excerpt collection")
            try expect(callbacks.isEmpty && defaults.writes == 0, "construction, reload, snapshot refresh and showing never callback or write a rhythm")
            try expect(NSDictionary(dictionary: before).isEqual(to: defaults.persistentDomain(forName: suite) ?? [:]), "restoration leaves missing and invalid stored preferences unchanged")
            home.window?.orderOut(nil)
        }

        defaults.set("still", forKey: ReadingRhythm.preferenceKey)
        let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        let root = try require(home.window?.contentView, "rhythm interactions have native controls")
        defer { home.window?.orderOut(nil) }
        var callbacks: [String] = []
        // The reader also requests persistence when applying the selection.
        // Both components use the same idempotent preference operation.
        home.onChangeRhythm = {
            callbacks.append($0)
            ReadingRhythm(rawValue: $0)?.persist(in: defaults)
        }
        defaults.writes = 0
        try button("编织", root).performClick(nil)
        try button("编织", root).performClick(nil)
        home.reload()
        home.setRhythm("invalid")
        try expect(home.rhythm == "loom" && defaults.string(forKey: ReadingRhythm.preferenceKey) == "loom", "an explicit native selection persists and survives refresh")
        try expect(callbacks == ["loom"] && defaults.writes == 1, "selection invokes the reader once and repeated selection or refresh cannot duplicate writes")

        defaults.set("ink", forKey: ReadingRhythm.preferenceKey)
        defaults.writes = 0
        home.reload()
        try expect(home.rhythm == "ink" && (try button("纸感", root)).state == .on, "refresh observes a changed preference from the same defaults")
        try expect(callbacks == ["loom"] && defaults.writes == 0, "observing an external preference change is read-only")
    }

    private static func verifyPresentation(directory: URL, defaults: UserDefaults) throws {
        let documentURL = directory.appendingPathComponent("阅读札记.md")
        let otherURL = directory.appendingPathComponent("另一份文档.txt")
        let source = "# 阅读札记\n\n第一段，记录慢下来的片刻。\n\n## 茶与留白\n\n留白是下一段文字的起点。\n"
        try Data(source.utf8).write(to: documentURL)
        try Data("其他文件的引文\n".utf8).write(to: otherURL)
        let store = ReadingListStore(root: directory.appendingPathComponent("Support"))
        let item = try store.upsert(path: documentURL.path, progress: 0.42, sourceAnchor: 18)
        try store.save()
        let annotations = AnnotationStore(root: directory.appendingPathComponent("Support"))
        let annotation = try annotations.add(AnnotationDraft(documentID: UUID(), path: documentURL.path, sourceStart: 18, sourceEnd: 22, quote: "慢下来的片刻"))
        let crossDocument = try annotations.add(AnnotationDraft(documentID: UUID(), path: otherURL.path, sourceStart: 0, sourceEnd: 4, quote: "其他文件的引文"))
        let document = ReadingHomeDocument(path: documentURL.path, excerpt: "第一段，记录慢下来的片刻。", chapters: [
            ReadingHomeChapter(title: "阅读札记", sourceAnchor: 0),
            ReadingHomeChapter(title: "茶与留白", sourceAnchor: 32)
        ], sourceLength: source.utf16.count)
        var snapshot = ReadingHomeSnapshot(items: [item], annotations: [annotation, crossDocument], documents: [documentURL.path: document], theme: ReaderTheme(id: .inkBlue, dark: true), warnings: [])
        let home = ReadingHomeWindow(supportDirectory: directory.appendingPathComponent("Support"), defaults: defaults)
        home.snapshotProvider = { snapshot }
        var openedItems: [ReadingListItem] = []
        var openedLocations: [(String, Int)] = []
        var fileRequests = 0, settingsRequests = 0, workspaceRequests = 0, annotationRequests = 0
        home.onOpenItem = { openedItems.append($0) }
        home.onOpenLocation = { openedLocations.append(($0, $1)) }
        home.onOpenFile = { fileRequests += 1 }
        home.onOpenSettings = { settingsRequests += 1 }
        home.onOpenWorkspace = { workspaceRequests += 1 }
        home.onOpenAnnotations = { annotationRequests += 1 }
        home.showWindow(nil)
        let window = try require(home.window, "homepage has a native window")
        let root = try require(window.contentView, "homepage has native content")
        defer { window.orderOut(nil) }
        root.layoutSubtreeIfNeeded()
        try expect(text(root).contains("阅读札记"), "hero title is supplied by a real file record")
        try expect(text(root).contains("42%"), "homepage displays actual whole-document progress")
        let progress = try region("HomeProgress", root)
        try expect(progress.accessibilityLabel()?.contains("整本") == true, "progress has a descriptive accessible name")
        try expect((try region("HomeQuotes", root)).isHiddenOrHasHiddenAncestor, "default quiet rhythm hides the complete excerpt list")
        try button("继续阅读", root).performClick(nil)
        try expect(openedItems.last?.id == item.id && openedItems.last?.sourceAnchor == 18, "continue preserves the list record identity and source anchor")

        for size in [NSSize(width: 860, height: 620), NSSize(width: 1180, height: 760)] {
            window.setContentSize(size)
            root.layoutSubtreeIfNeeded()
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
            root.layoutSubtreeIfNeeded()
            try expect(abs(root.bounds.width - size.width) <= 1 && abs(root.bounds.height - size.height) <= 1, "homepage honors the requested \(Int(size.width))×\(Int(size.height)) viewport instead of expanding to fit content")
            let header = try region("HomeHeader", root), rail = try region("HomeRail", root)
            let headerFrame = header.convert(header.bounds, to: root), railFrame = rail.convert(rail.bounds, to: root)
            try expect(!headerFrame.intersects(railFrame), "rail stays below the brand header at \(Int(size.width))×\(Int(size.height))")
            for control in descendants(rail).compactMap({ $0 as? NSButton }).filter({ !$0.isHiddenOrHasHiddenAncestor }) {
                let rect = control.convert(control.bounds, to: root)
                try expect(rect.minX >= railFrame.minX - 1 && rect.maxX <= railFrame.maxX + 1, "rail controls fit their track at \(Int(size.width)) points")
            }
            for regionID in ["HomeHero", "HomeRhythm", "HomeChapters"] {
                let view = try region(regionID, root)
                let rect = view.convert(view.bounds, to: root)
                try expect(rect.minX >= -1 && rect.maxX <= root.bounds.maxX + 1 && rect.width > 0, "\(regionID) fits the available window width")
            }
        }

        try button("编织", root).performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expect(!(try region("HomeQuotes", root)).isHiddenOrHasHiddenAncestor, "weaving rhythm reveals the real excerpt collection")
        let chapterButton = try region("HomeChapter-1", root) as? NSButton
        try require(chapterButton, "real headings create chapter controls").performClick(nil)
        try expect(openedLocations.last?.0 == documentURL.path && openedLocations.last?.1 == 32, "chapter controls open the real document source anchor")
        try expect(text(root).contains("42%"), "chapter navigation never rewrites whole-document progress")
        let quoteButton = try region("HomeQuote-" + crossDocument.id.uuidString, root) as? NSButton
        try require(quoteButton, "cross-document excerpts retain their identity").performClick(nil)
        try expect(openedLocations.last?.0 == otherURL.path && openedLocations.last?.1 == 0, "cross-document excerpts open their own source file and offset")
        try button("纸感", root).performClick(nil)
        root.layoutSubtreeIfNeeded()
        try expect(try button("纸感", root).state == .on, "paper rhythm remains a visible selection")
        let paperExcerpt = descendants(try region("HomeHero", root)).compactMap { $0 as? NSTextField }.first { $0.stringValue.contains("第一段，记录慢下来的片刻") }
        try expect(paperExcerpt?.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont != nil && (paperExcerpt?.attributedStringValue.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)?.pointSize == 18, "paper rhythm uses the larger reading typography")

        snapshot = ReadingHomeSnapshot(items: [item], annotations: [annotation, crossDocument], documents: [documentURL.path: document], theme: ReaderTheme(id: .coffee, dark: false), warnings: [])
        home.reload()
        root.layoutSubtreeIfNeeded()
        let hero = try region("HomeHero", root)
        let stage = ReaderTheme(id: .coffee, dark: false)
        for field in descendants(hero).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
            guard let color = field.textColor else { throw failure("hero text has an explicit theme color") }
            try expect(color.readerContrastRatio(with: stage.editor) >= 4.5, "hero text remains legible after switching to the light theme")
        }
        let lightTheme = ReaderTheme(id: .coffee, dark: false)
        for field in descendants(try region("HomeQuotes", root)).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
            guard let color = field.textColor else { throw failure("excerpt text has an explicit theme color") }
            try expect(color.readerContrastRatio(with: lightTheme.panel) >= 4.5, "side-panel text uses readable light-theme foregrounds")
        }
        try button("打开文件", root).performClick(nil)
        try buttonWithLabel("设置", root).performClick(nil)
        try buttonWithLabel("书库", root).performClick(nil)
        try buttonWithLabel("摘录", root).performClick(nil)
        try expect(fileRequests == 1 && settingsRequests == 1 && workspaceRequests == 1 && annotationRequests == 1, "visible navigation delegates real actions exactly once")

        let missing = ReadingListItem(id: UUID(), path: directory.appendingPathComponent("已移动.md").path, pinned: false, completed: false, progress: 0.5, sourceAnchor: 14, updatedAt: Date())
        snapshot = ReadingHomeSnapshot(items: [missing], annotations: [], documents: [:], theme: ReaderTheme(id: .classic, dark: false), warnings: [])
        home.reload()
        root.layoutSubtreeIfNeeded()
        try expect(text(try region("HomeHero", root)).contains("从一份好文字开始"), "unreadable records are not selected automatically")
        try expect(!visibleButtons(root).contains { $0.title == "重新定位" || $0.title == "移除记录" }, "startup silently skips missing records without presenting recovery actions")
        try require(try region("HomeRecent-" + missing.id.uuidString, root) as? NSButton, "missing record remains in recent reading").performClick(nil)
        try expect(text(root).contains("不存在") || text(root).contains("已移动"), "missing source gets an explicit visible explanation")
        var relocated: ReadingListItem?, removed: ReadingListItem?
        home.onRelocateItem = { relocated = $0 }; home.onRemoveItem = { removed = $0 }
        try button("重新定位", root).performClick(nil)
        try button("移除记录", root).performClick(nil)
        try expect(relocated?.id == missing.id && removed?.id == missing.id, "missing-file recovery actions preserve the list item identity")

        snapshot = ReadingHomeSnapshot(items: [], annotations: [], documents: [:], theme: ReaderTheme(id: .classic, dark: false), warnings: [])
        home.reload()
        root.layoutSubtreeIfNeeded()
        try expect(text(root).contains("还没有") || text(root).contains("打开"), "empty homepage explains the next step")
        try expect(visibleButtons(root).contains { $0.title == "打开文件" || $0.title == "选择工作区" }, "empty homepage retains an actionable file or workspace entry")
        try expect(try Data(contentsOf: documentURL) == Data(source.utf8), "homepage actions never rewrite original documents")
    }

    private static func verifyReadingSelection(directory: URL, defaults: UserDefaults) throws {
        let oldURL = directory.appendingPathComponent("固定旧文档.txt")
        let recentURL = directory.appendingPathComponent("最后选择.txt")
        let missingURL = directory.appendingPathComponent("更新但已删除.txt")
        try Data("旧文档\n".utf8).write(to: oldURL)
        try Data("最近阅读\n".utf8).write(to: recentURL)
        var old = ReadingListItem(id: UUID(), path: oldURL.path, pinned: true, completed: false, progress: 0.2, sourceAnchor: 0, updatedAt: Date(timeIntervalSince1970: 900))
        old.lastOpenedAt = Date(timeIntervalSince1970: 100)
        var recent = ReadingListItem(id: UUID(), path: recentURL.path, pinned: false, completed: false, progress: 0.42, sourceAnchor: 10, updatedAt: Date(timeIntervalSince1970: 10))
        recent.lastOpenedAt = Date(timeIntervalSince1970: 200); recent.lastLine = 18
        var missing = ReadingListItem(id: UUID(), path: missingURL.path, pinned: false, completed: false, progress: 0.8, sourceAnchor: 30, updatedAt: Date(timeIntervalSince1970: 300))
        missing.lastOpenedAt = Date(timeIntervalSince1970: 300)
        var snapshot = ReadingHomeSnapshot(items: [old])
        let home = ReadingHomeWindow(supportDirectory: directory.appendingPathComponent("SelectionSupport"), defaults: defaults, snapshotProvider: { snapshot })
        home.showWindow(nil)
        let root = try require(home.window?.contentView, "selection regression has native home content")
        defer { home.window?.orderOut(nil) }
        try expect(text(try region("HomeHero", root)).contains("固定旧文档"), "initial automatic selection can be provisional before restore finishes")

        snapshot.items = [old, recent, missing]
        home.reload()
        let hero = try region("HomeHero", root)
        try expect(text(hero).contains("最后选择") && !text(hero).contains("固定旧文档"), "restored recent selection replaces the earlier automatic choice and ignores pinning")
        try expect(text(hero).contains("上次读到第 18 行"), "home exposes the stored source line without inferring a display line")
        try expect(!text(hero).contains("不存在"), "a newer missing record is skipped by automatic selection")
        let recentRows = descendants(root).compactMap { $0 as? NSButton }.filter { $0.identifier?.rawValue.hasPrefix("HomeRecent-") == true }
        try expect(recentRows.map(\.title) == [missingURL.lastPathComponent, recentURL.lastPathComponent, oldURL.lastPathComponent], "recent reading follows selection time while missing records remain accessible")

        var opened: [UUID] = []
        home.onOpenItem = { opened.append($0.id) }
        try require(try region("HomeRecent-" + old.id.uuidString, root) as? NSButton, "old recent row exists").performClick(nil)
        try expect(opened == [old.id], "a deliberate valid recent selection opens the selected document")
        recent.lastOpenedAt = Date(timeIntervalSince1970: 400)
        snapshot.items = [old, recent, missing]
        home.reload()
        try expect(text(hero).contains("固定旧文档"), "background restore refresh cannot override a deliberate home choice")
        home.followLatestReading()
        try expect(text(hero).contains("最后选择"), "a later reader activation releases an earlier home selection")

        try require(try region("HomeRecent-" + missing.id.uuidString, root) as? NSButton, "missing recent row exists").performClick(nil)
        home.reload()
        try expect(text(hero).contains("更新但已删除") && text(hero).contains("不存在"), "a deliberate missing selection survives refresh with its recovery explanation")
        try expect(opened == [old.id], "a deliberate missing selection never invokes the document opener")
        try expect(visibleButtons(root).contains { $0.title == "重新定位" }, "a deliberate missing selection offers relocation")
        try expect(!(try button("继续阅读", root)).isEnabled, "a missing selection cannot continue reading")

        snapshot.items = [old, recent]
        home.reload()
        try expect(text(hero).contains("最后选择"), "removing the deliberate record returns home to the latest readable document")
        snapshot.items = [missing]
        home.reload()
        try expect(text(hero).contains("从一份好文字开始") && !text(hero).contains("不存在"), "all unreadable records produce the silent initial home state")
        try expect(!(try button("继续阅读", root)).isEnabled, "the initial state has no phantom continuation target")

        snapshot.items = [old, recent]
        snapshot.unavailablePaths = [recent.path]
        home.reload()
        try expect(text(hero).contains("固定旧文档"), "a physically readable source rejected by decoding is excluded from automatic continuation")
        try require(try region("HomeRecent-" + recent.id.uuidString, root) as? NSButton, "unavailable recent row remains accessible").performClick(nil)
        try expect(text(hero).contains("最后选择") && text(hero).contains("无法读取"), "a deliberate unavailable record exposes its recovery explanation")
        try expect(visibleButtons(root).contains { $0.title == "重新定位" }, "a deliberate unavailable record retains relocation and removal")
        snapshot.unavailablePaths = []
        home.reload()
        try expect(text(hero).contains("最后选择") && (try button("继续阅读", root)).isEnabled, "a source becoming available again restores continuation without losing the deliberate selection")

        // An active home choice can become unavailable while its record stays.
        snapshot.items = [old, recent]
        home.reload()
        try require(try region("HomeRecent-" + old.id.uuidString, root) as? NSButton, "old recent row remains").performClick(nil)
        try FileManager.default.removeItem(at: oldURL)
        home.reload()
        try expect(text(hero).contains("固定旧文档") && visibleButtons(root).contains { $0.title == "重新定位" }, "a selected file disappearing exposes recovery rather than silently opening a different file")
        home.followLatestReading()
        try expect(text(hero).contains("最后选择"), "automatic mode skips a formerly selected file after it disappears")
    }

    private static func verifyHeroAppearanceMatrix(directory: URL, defaults: UserDefaults) throws {
        let documentURL = directory.appendingPathComponent("自有主题验收夹具.txt")
        let source = "主题测试专用正文。\n\n浅色和深色应使用当前主题的阅读底与文字。\n"
        try Data(source.utf8).write(to: documentURL)
        var item = ReadingListItem(id: UUID(), path: documentURL.path, pinned: false, completed: false, progress: 0.42, sourceAnchor: 0, updatedAt: Date(timeIntervalSince1970: 100))
        item.lastLine = 1
        let document = ReadingHomeDocument(path: documentURL.path, excerpt: source, chapters: [], sourceLength: source.utf16.count)
        var snapshot = ReadingHomeSnapshot(items: [item], documents: [item.path: document])
        let home = ReadingHomeWindow(supportDirectory: directory.appendingPathComponent("AppearanceSupport"), defaults: defaults, snapshotProvider: { snapshot })
        home.showWindow(nil)
        let window = try require(home.window, "appearance matrix has an actual home window")
        let root = try require(window.contentView, "appearance matrix has native content")
        defer { window.orderOut(nil) }
        window.setContentSize(NSSize(width: 1180, height: 760))
        let appearance = try require(try region("HomeAppearance", root) as? NSButton, "home appearance toggle is a native control")
        let output = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL.deletingLastPathComponent().appendingPathComponent("appearance-screenshots", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

        // Each theme/rhythm checks both populated and empty homes, including
        // the real button's dark -> light -> dark path in the same window.
        for populated in [true, false] {
            snapshot.items = populated ? [item] : []
            snapshot.documents = populated ? [item.path: document] : [:]
            for id in ReaderThemeID.allCases {
                for rhythm in ReadingRhythm.allCases {
                    snapshot.theme = ReaderTheme(id: id, dark: true)
                    home.apply(snapshot: snapshot)
                    home.setRhythm(rhythm.rawValue, persist: false)
                    for (step, dark) in [true, false, true].enumerated() {
                        if step > 0 { appearance.performClick(nil) }
                        let theme = ReaderTheme(id: id, dark: dark)
                        let context = "\(id.rawValue) / \(dark ? "dark" : "light") / \(rhythm.rawValue) / \(populated ? "populated" : "empty") / toggle \(step)"
                        root.layoutSubtreeIfNeeded()
                        try verifyHeroColors(root, theme: theme, populated: populated, context: context)
                        if id == .classic && rhythm == .still {
                            let name = "classic-\(populated ? "populated" : "empty")-\(step)-\(dark ? "dark" : "light").png"
                            let bitmap = try rendered(root, context: context)
                            try require(bitmap.representation(using: .png, properties: [:]), "screenshot has PNG data").write(to: output.appendingPathComponent(name))
                        }
                    }
                }
            }
        }
        try expect(try Data(contentsOf: documentURL) == Data(source.utf8), "theme switching only uses the generated fixture and preserves its bytes")
        print("Home appearance screenshots: \(output.path)")
    }

    private static func verifyHeroColors(_ root: NSView, theme: ReaderTheme, populated: Bool, context: String) throws {
        let hero = try region("HomeHero", root)
        let background = try require(hero.layer?.backgroundColor.flatMap(NSColor.init(cgColor:)), "hero has a painted layer: " + context)
        try expect(sameColor(background, theme.editor), "actual hero surface follows the current theme editor token: " + context)
        let surfaceBitmap = try rendered(hero, context: context)
        let surfacePixel = try bitmapColor(surfaceBitmap, view: hero, point: NSPoint(x: hero.bounds.midX, y: 12), over: theme.editor)
        let expectedSurfacePixel = try referencePixel(theme.editor, in: root, context: context)
        try expect(sameColor(surfacePixel, expectedSurfacePixel, tolerance: 2.0 / 255), "rendered hero matches an independent current-theme swatch in the same display color space: " + context)
        try expect(theme.dark ? surfacePixel.readerRelativeLuminance < 0.25 : surfacePixel.readerRelativeLuminance > 0.5, "actual bitmap changes between a dark and a light hero surface: " + context)
        for field in descendants(hero).compactMap({ $0 as? NSTextField }).filter({ !$0.isHiddenOrHasHiddenAncestor && !$0.stringValue.isEmpty }) {
            let color = try require(field.textColor, "hero text has an explicit foreground: " + context)
            try expect(sameColor(color, theme.text), "hero text follows the current theme foreground: " + context)
            try expect(color.readerContrastRatio(with: background) >= 4.5, "actual hero text meets body contrast on its actual surface: " + context)
            var foregroundColors: [NSColor] = []
            let attributed = field.attributedStringValue
            attributed.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: attributed.length)) { value, _, _ in
                if let color = value as? NSColor { foregroundColors.append(color) }
            }
            for foreground in foregroundColors {
                try expect(sameColor(foreground, theme.text), "attributed hero text also refreshes through the real appearance toggle: " + context)
            }
        }
        let primary = try require(try region("HomeContinue", hero) as? ActionButton, "hero has a styled continue button: " + context)
        let open = try require(try region("HomeOpenFile", hero) as? ActionButton, "hero has a styled open-file button: " + context)
        let primaryHover = try require(primary.hoverFill, "primary button has a themed hover surface: " + context)
        let openHover = try require(open.hoverFill, "secondary button has a themed hover surface: " + context)
        try expect(primary.isEnabled == populated, "empty home disables continuation while retaining its theme: " + context)
        try expect(sameColor(primary.fill, theme.accent) && sameColor(primary.ink, theme.accentForeground), "primary button uses the current accent and foreground: " + context)
        try expect(!sameColor(primaryHover, primary.fill), "primary hover remains visibly distinct from its themed resting color: " + context)
        try expect(primary.ink.readerContrastRatio(with: primary.fill) >= 4.5 && primary.ink.readerContrastRatio(with: primaryHover) >= 4.5, "primary button text remains readable at rest and on hover: " + context)
        try expect(primary.fill.readerContrastRatio(with: background) >= 3, "primary button remains distinguishable from the current reading surface: " + context)
        try expect(sameColor(open.fill, theme.button) && sameColor(open.ink, theme.text) && sameColor(openHover, theme.hover) && sameColor(open.borderColor, theme.border), "secondary button surface, text, hover and border all refresh: " + context)
        try expect(open.ink.readerContrastRatio(with: open.fill) >= 4.5 && open.ink.readerContrastRatio(with: openHover) >= 4.5, "secondary button text is readable on its actual surfaces: " + context)

        let progress = try region("HomeProgress", hero)
        // These are the actual private view's drawing colors. Pixel checks
        // below also ensure the draw result uses those colors.
        let drawing = Dictionary(uniqueKeysWithValues: Mirror(reflecting: progress).children.compactMap { child -> (String, NSColor)? in
            guard let name = child.label, let value = child.value as? NSColor else { return nil }
            return (name, value)
        })
        let ink = try require(drawing["ink"], "real progress view exposes a drawing foreground: " + context)
        let accent = try require(drawing["accent"], "real progress view exposes a drawing accent: " + context)
        let track = try require(drawing["track"], "real progress view exposes a drawing track: " + context)
        let expectedTrack = theme.panel.readerMixed(with: theme.text, fraction: 0.14)
        try expect(sameColor(ink, theme.text) && sameColor(accent, theme.accent) && sameColor(track, expectedTrack), "progress text, arc and track use current theme tokens: " + context)
        try expect(ink.readerContrastRatio(with: background) >= 4.5 && accent.readerContrastRatio(with: background) >= 3, "progress text and active arc contrast with the actual hero surface: " + context)
        let bitmap = try rendered(progress, context: context)
        let right = try bitmapColor(bitmap, view: progress, point: NSPoint(x: progress.bounds.maxX - 7, y: progress.bounds.midY), over: background)
        let left = try bitmapColor(bitmap, view: progress, point: NSPoint(x: 7, y: progress.bounds.midY), over: background)
        let expectedArcPixel = try referencePixel(populated ? theme.accent : expectedTrack, in: root, context: context)
        let expectedTrackPixel = try referencePixel(expectedTrack, in: root, context: context)
        try expect(sameColor(right, expectedArcPixel, tolerance: 3.0 / 255), "rendered progress arc follows the current theme, including zero progress in empty state: " + context)
        try expect(sameColor(left, expectedTrackPixel, tolerance: 3.0 / 255), "rendered progress track updates after appearance switches: " + context)
    }

    private static func referencePixel(_ color: NSColor, in root: NSView, context: String) throws -> NSColor {
        // AppKit cacheDisplay bitmaps may be tagged Generic RGB. Draw an
        // independent swatch through that same native window/pixel pipeline;
        // compare converted colors to converted colors, not to raw sRGB tokens.
        let swatch = HomeTestColorSwatch(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        swatch.color = color
        root.addSubview(swatch)
        defer { swatch.removeFromSuperview() }
        return try bitmapColor(try rendered(swatch, context: context), view: swatch, point: NSPoint(x: 4, y: 4), over: color)
    }

    private static func rendered(_ view: NSView, context: String) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        let bitmap = try require(view.bitmapImageRepForCachingDisplay(in: view.bounds), "native view can render a bitmap: " + context)
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }
    private static func bitmapColor(_ bitmap: NSBitmapImageRep, view: NSView, point: NSPoint, over background: NSColor) throws -> NSColor {
        let x = min(bitmap.pixelsWide - 1, max(0, Int((point.x - view.bounds.minX) * CGFloat(bitmap.pixelsWide) / view.bounds.width)))
        let y = min(bitmap.pixelsHigh - 1, max(0, Int((view.bounds.maxY - point.y) * CGFloat(bitmap.pixelsHigh) / view.bounds.height)))
        let foreground = try require(bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), "rendered pixel has an sRGB color")
        let base = try require(background.usingColorSpace(.sRGB), "pixel background has an sRGB color")
        let alpha = foreground.alphaComponent
        return NSColor(srgbRed: foreground.redComponent * alpha + base.redComponent * (1 - alpha), green: foreground.greenComponent * alpha + base.greenComponent * (1 - alpha), blue: foreground.blueComponent * alpha + base.blueComponent * (1 - alpha), alpha: 1)
    }
    private static func sameColor(_ first: NSColor, _ second: NSColor, tolerance: CGFloat = 0.0001) -> Bool {
        guard let a = first.usingColorSpace(.sRGB), let b = second.usingColorSpace(.sRGB) else { return false }
        return abs(a.redComponent - b.redComponent) <= tolerance && abs(a.greenComponent - b.greenComponent) <= tolerance && abs(a.blueComponent - b.blueComponent) <= tolerance && abs(a.alphaComponent - b.alphaComponent) <= tolerance
    }

    private static func verifyRecoveryWarnings(directory: URL, defaults: UserDefaults) throws {
        let support = directory.appendingPathComponent("BrokenSupport")
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data("{ malformed reading records".utf8).write(to: support.appendingPathComponent("ReadingList.json"))
        let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        home.showWindow(nil)
        let content = try require(home.window?.contentView, "malformed reading list still creates a homepage")
        defer { home.window?.orderOut(nil) }
        try expect(text(content).contains("无法读取"), "corrupt reading-list warning survives initial construction and showing")
        home.reload()
        try expect(text(content).contains("无法读取"), "reload does not silently erase a quarantined-data warning")
        try expect(try FileManager.default.contentsOfDirectory(atPath: support.path).contains { $0.contains("corrupt") }, "damaged metadata is retained for recovery instead of overwritten")
    }

    private static func verifyMetadataRetry(directory: URL, defaults: UserDefaults) throws {
        let support = directory.appendingPathComponent("RetrySupport")
        let missingPath = directory.appendingPathComponent("缺失但有阅读记录.md").path
        let initial = ReadingListStore(root: support)
        _ = try initial.upsert(path: missingPath, progress: 0.5, sourceAnchor: 23)
        try initial.save()
        let listURL = support.appendingPathComponent("ReadingList.json")
        let preserved = support.appendingPathComponent("ReadingList.preserved.json")
        let home = ReadingHomeWindow(supportDirectory: support, defaults: defaults)
        home.showWindow(nil)
        let root = try require(home.window?.contentView, "metadata retry fixture has a homepage")
        defer { home.window?.orderOut(nil) }
        // Preserve the valid file and block only its destination so saving
        // fails deterministically even under a privileged test account.
        try FileManager.default.moveItem(at: listURL, to: preserved)
        try FileManager.default.createDirectory(at: listURL, withIntermediateDirectories: false)
        try button("缺失但有阅读记录.md", root).performClick(nil)
        try button("移除记录", root).performClick(nil)
        try expect(text(root).contains("保存失败") && text(root).contains("保留"), "failed metadata save explains that pending changes are retained")
        try expect(try button("重试保存", root).isEnabled, "metadata save failure exposes an enabled retry action")
        let oldBytes = try Data(contentsOf: preserved)
        try expect(!oldBytes.isEmpty, "the previous valid reading-list snapshot survives a failed write")
        try FileManager.default.removeItem(at: listURL)
        try FileManager.default.moveItem(at: preserved, to: listURL)
        try button("重试保存", root).performClick(nil)
        let reloaded = ReadingListStore(root: support)
        _ = reloaded.load()
        try expect(reloaded.items.isEmpty, "retry persists the pending removal after storage recovers")
        try expect(!text(root).contains("保存失败"), "successful retry clears the persistent failure state")
    }

    private static func descendants(_ root: NSView) -> [NSView] { [root] + root.subviews.flatMap(descendants) }
    private static func visibleButtons(_ root: NSView) -> [NSButton] { descendants(root).compactMap { $0 as? NSButton }.filter { !$0.isHiddenOrHasHiddenAncestor } }
    private static func text(_ root: NSView) -> String { descendants(root).compactMap { $0 as? NSTextField }.filter { !$0.isHiddenOrHasHiddenAncestor }.map(\.stringValue).joined(separator: "\n") }
    private static func region(_ id: String, _ root: NSView) throws -> NSView { try require(descendants(root).first { $0.identifier?.rawValue == id }, "region \(id) exists") }
    private static func button(_ title: String, _ root: NSView) throws -> NSButton { try require(visibleButtons(root).first { $0.title == title }, "button \(title) exists") }
    private static func buttonWithLabel(_ label: String, _ root: NSView) throws -> NSButton { try require(visibleButtons(root).first { $0.accessibilityLabel()?.contains(label) == true || $0.title == label }, "navigation \(label) exists") }
    private static func require<T>(_ value: T?, _ message: String) throws -> T { guard let value else { throw failure(message) }; return value }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) throws { guard try condition() else { throw failure(message) }; checks += 1 }
    private static func failure(_ message: String) -> NSError { NSError(domain: "ReadingHomeWindowTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
}

private final class HomeRhythmTestDefaults: UserDefaults {
    var writes = 0
    override func set(_ value: Any?, forKey defaultName: String) {
        writes += 1
        super.set(value, forKey: defaultName)
    }
}

private final class HomeTestColorSwatch: NSView {
    var color = NSColor.clear
    override func draw(_ dirtyRect: NSRect) { color.setFill(); bounds.fill() }
}
