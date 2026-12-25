import AppKit
import Foundation
import PDFKit

@main
struct Build36EnhancementsTests {
    private static var checks = 0

    static func main() throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("qingyue-build36-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let support = root.appendingPathComponent("Support", isDirectory: true)
        let suiteName = "qingyue-build36-defaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.set(false, forKey: "restoreSession")
        defaults.set(true, forKey: "recoveryEnabled")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(true, forKey: "dark")
        defer {
            NSApp.windows.forEach { $0.orderOut(nil) }
            UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
            ReaderDefaults.removeIsolatedDomain(for: support)
            try? fm.removeItem(at: root)
        }

        let reader = ReaderWindow(supportDirectory: support, defaults: defaults, createsInitialDocument: false)
        reader.showWindow(nil)
        try wait("workspace ready") { !reader.isRestoringForTests }
        let window = try require(reader.window, "reader window exists")

        // 1. Mermaid diagram hides raw source in reading view while preserving HTML export source & flowchart error prefix
        let mdURL = root.appendingPathComponent("architecture.md")
        let mdSource = """
        # 第一章 架构概览

        这是一段用于验证字数统计与阅读时长的技术文档正文内容。

        ```mermaid
        flowchart LR
        subgraph 核心管线 [轻阅渲染管线]
        A[读取源码] --> B{语法校验} -->|通过| C((原生排版))
        end
        ```

        ```mermaid
        flowchart TD
        A[/不支持的平行四边形/]
        ```

        ## 第二章 代码与列表

        >> 二级嵌套引用说明

        ```python
        def greet(name):
            return "你好 " + name
        ```
        """
        try Data(mdSource.utf8).write(to: mdURL)
        reader.openURLs([mdURL])
        try wait("open architecture.md") { window.representedURL == mdURL }
        let preview = try require(allViews(in: window).compactMap { $0 as? ReadingTextView }.first, "preview view exists")
        try expect(!preview.isHiddenOrHasHiddenAncestor, "Markdown opens in reading preview")
        try expect(!preview.string.contains("subgraph 核心管线"), "valid Mermaid flowchart hides its raw source block in reading view")
        try expect(preview.string.contains("流程图保留源码：") && preview.string.contains("不支持的平行四边形"), "invalid flowchart displays accurate flowchart fallback notice and retains source")
        let exportedHTML = String(data: try ReadingShare.exportHTML(preview.attributedString(), title: "架构"), encoding: .utf8) ?? ""
        try expect(exportedHTML.contains("subgraph 核心管线"), "HTML export restores hidden Mermaid source cleanly")

        // Footer word count & reading time in reading mode
        let footerLabels = allViews(in: window).compactMap { $0 as? NSTextField }.map(\.stringValue)
        try expect(footerLabels.contains { $0.contains("阅读 ·") && $0.contains("字") && $0.contains("分钟") }, "reading footer displays word count and estimated reading minutes")

        // 2. Native multi-page vector PDF export
        let longMDURL = root.appendingPathComponent("long-export.md")
        let longMD = "# 导出测试\n\n" + (1...95).map { "## 第 \($0) 节\n\n轻阅原生矢量分页 PDF 导出回归样本段落内容，确保跨页断行完整清晰。\n" }.joined(separator: "\n")
        try Data(longMD.utf8).write(to: longMDURL)
        reader.openURLs([longMDURL])
        try wait("open long-export.md") { window.representedURL == longMDURL }
        let pdfBytes = try reader.exportPDFData()
        try expect(pdfBytes.starts(with: Data("%PDF-".utf8)), "exported PDF starts with %PDF- signature")
        let pdfDoc = try require(PDFDocument(data: pdfBytes), "PDFKit parses generated PDF")
        try expect(pdfDoc.pageCount >= 2, "long document paginates across multiple A4 vector PDF pages (\(pdfDoc.pageCount) pages)")

        // 3. Split preview bidirectional scroll sync
        reader.toggleSplitPreview(nil)
        window.setContentSize(NSSize(width: 1180, height: 680))
        window.contentView?.layoutSubtreeIfNeeded()
        pump(0.1)
        let editor = try require(allViews(in: window).compactMap { $0 as? EditorTextView }.first, "editor view exists")
        try expect(!editor.isHiddenOrHasHiddenAncestor && !preview.isHiddenOrHasHiddenAncestor, "split preview shows both editor and preview")
        if let editorScroll = editor.enclosingScrollView, let previewScroll = preview.enclosingScrollView {
            editorScroll.contentView.scroll(to: NSPoint(x: 0, y: 600))
            editorScroll.reflectScrolledClipView(editorScroll.contentView)
            NotificationCenter.default.post(name: NSView.boundsDidChangeNotification, object: editorScroll.contentView)
            pump(0.05)
            try expect(previewScroll.contentView.bounds.origin.y > 50, "scrolling editor in split mode synchronizes preview scroll position")
        }
        reader.toggleSplitPreview(nil)

        // 4. Selection formatting & single Cmd+Z undo
        let snippetDocURL = root.appendingPathComponent("selection-format.md")
        let unformatted = "#   未整理标题\n\n{\"compact\":true,\"items\":[1,2,3]}\n\n#   保持不变的底部标题\n"
        try Data(unformatted.utf8).write(to: snippetDocURL)
        reader.openURLs([snippetDocURL])
        try wait("open selection-format.md") { window.representedURL == snippetDocURL }
        reader.toggleReading(nil) // enter edit mode
        let jsonRange = (editor.string as NSString).range(of: "{\"compact\":true,\"items\":[1,2,3]}")
        editor.setSelectedRange(jsonRange)
        reader.formatSelection(nil)
        try expect(editor.string.contains("\"compact\": true") && editor.string.contains("#   未整理标题") && editor.string.contains("#   保持不变的底部标题"),
                   "formatSelection formats only the selected JSON snippet without touching surrounding unformatted Markdown")
        reader.undoEdit(nil)
        try expect(editor.string == unformatted, "single undo restores exact pre-selection-format text")

        // 5. CSV native table reading preview & source toggle
        let csvURL = root.appendingPathComponent("metrics.csv")
        let csvContent = "指标,数值,状态\n帧率,60,达标\n\"内存,峰值\",42.5,良好\n"
        try Data(csvContent.utf8).write(to: csvURL)
        reader.openURLs([csvURL])
        try wait("open metrics.csv") { window.representedURL == csvURL }
        try expect(!preview.isHiddenOrHasHiddenAncestor && preview.string.contains("内存,峰值"), "CSV opens in native table reading preview by default")
        reader.toggleReading(nil)
        try expect(!editor.isHiddenOrHasHiddenAncestor && editor.string == csvContent, "CSV toggles cleanly to raw source editing")

        // 6. QuickOpen workspace files, theme command & # heading jump
        let wsDir = root.appendingPathComponent("WorkspaceFolder", isDirectory: true)
        try fm.createDirectory(at: wsDir, withIntermediateDirectories: true)
        let wsFile = wsDir.appendingPathComponent("workspace-only.yaml")
        try Data("port: 8080\n".utf8).write(to: wsFile)
        reader.homeSetWorkspaceRoot(wsDir)
        let quickItems = reader.homeQuickItems + reader.readerCommandQuickItems() + reader.currentDocumentHeadingQuickItems()
        try expect(QuickOpenController.filteredItems(quickItems, query: "workspace-only").first?.id == "workspace:" + wsFile.standardizedFileURL.path,
                   "QuickOpen indexes unopened files in the active workspace")
        reader.handleQuickOpenSelection("command:theme-celadon")
        try expect(reader.homeTheme.id == .celadon, "QuickOpen theme command switches active ReaderTheme")

        // 7. Oversized log read-only tail opening in UI
        let hugeLog = root.appendingPathComponent("oversized.log")
        fm.createFile(atPath: hugeLog.path, contents: nil)
        let handle = try FileHandle(forWritingTo: hugeLog)
        let size = TextFile.maximumSize + 32 * 1024
        try handle.truncate(atOffset: UInt64(size))
        let logPayload = Data((String(repeating: "2026-12-25 INFO ok\n", count: 250) + "2026-12-25 WARN TAIL_MARKER_OK\n").utf8)
        try handle.seek(toOffset: UInt64(size - logPayload.count))
        try handle.write(contentsOf: logPayload)
        try handle.close()
        reader.openTailURL(hugeLog, maxBytes: 4096)
        try expect(preview.string.contains("TAIL_MARKER_OK") && !window.isDocumentEdited, "oversized log opens tail slice cleanly in read-only preview")

        print("Build36EnhancementsTests: \(checks) checks passed")
    }

    private static func pump(_ seconds: TimeInterval) {
        _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: seconds))
    }
    private static func allViews(in window: NSWindow) -> [NSView] {
        guard let content = window.contentView else { return [] }
        func walk(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(walk) }
        return walk(content)
    }
    private static func wait(_ label: String, until condition: () -> Bool) throws {
        let deadline = Date(timeIntervalSinceNow: 6)
        while !condition() {
            guard Date() < deadline else {
                throw NSError(domain: "Build36EnhancementsTests", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timeout waiting for \(label)"])
            }
            pump(0.02)
        }
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw NSError(domain: "Build36EnhancementsTests", code: 2, userInfo: [NSLocalizedDescriptionKey: message]) }
        return value
    }
    private static func expect(_ value: @autoclosure () -> Bool, _ message: String) throws {
        guard value() else { throw NSError(domain: "Build36EnhancementsTests", code: 3, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}
