import AppKit
import Foundation
import PDFKit

@main
struct StrictSafetyProbe {
    static func runLoop(until condition: () -> Bool, timeout: TimeInterval = 30) throws {
        let deadline = Date(timeIntervalSinceNow: timeout)
        while !condition() {
            guard Date() < deadline else { throw NSError(domain: "StrictSafetyProbe", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timed out"]) }
            _ = RunLoop.current.run(mode: .default, before: Date(timeIntervalSinceNow: 0.02))
        }
    }
    static func labels(_ view: NSView) -> [String] {
        (view as? NSTextField).map { [$0.stringValue] } ?? [] + view.subviews.flatMap(labels)
    }
    static func allLabels(_ view: NSView) -> [String] {
        var result = (view as? NSTextField).map { [$0.stringValue] } ?? []
        for child in view.subviews { result += allLabels(child) }
        return result
    }
    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        setbuf(stdout, nil)
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("开发空间/build/strict-probes/safety/isolated-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let defaults = ReaderDefaults.make(supportDirectory: root)
        defaults.set(false, forKey: "restoreSession")
        defaults.set(false, forKey: "followSystemAppearance")
        defaults.set(false, forKey: "recoveryEnabled")
        let reader = ReaderWindow(supportDirectory: root, defaults: defaults, createsInitialDocument: false)
        reader.window?.orderOut(nil)
        defer { reader.window?.orderOut(nil); reader.writingStatsController?.window?.orderOut(nil); ReaderDefaults.removeIsolatedDomain(for: root) }
        print("Isolated support directory: \(root.path)")

        // Actual panel update path, with a rendered Markdown range that is not a raw-source range.
        let raw = "[甲](https://example.org/this/is/a/very/long/link)\n\n乙丙丁戊\n"
        let selectionTab = ReaderTab(TextFile(text: raw, url: root.appendingPathComponent("selection.md")))
        reader.tabs = [selectionTab]
        reader.selectTab(0, stash: false)
        let displayRange = (reader.preview.string as NSString).range(of: "乙丙丁戊")
        reader.preview.setSelectedRange(displayRange)
        reader.writingStatsController = WritingStatsWindowController()
        reader.refreshWritingStatsPanel()
        let summary = allLabels(reader.writingStatsController!.window!.contentView!).first { $0.hasPrefix("全文 ") } ?? "<missing>"
        print("SELECTION display=\(String(reflecting: reader.preview.string)), selected=\(displayRange), visibleSelected=乙丙丁戊, expectedWords=4")
        print("SELECTION rawSliceAtDisplayRange=\(String(reflecting: (raw as NSString).substring(with: displayRange))), panel=\(summary)")

        // Only delete one character; crossing the 300,000 UTF-16 threshold must not count existing text as newly written.
        let large = String(repeating: "中", count: 300_001)
        let largeTab = ReaderTab(TextFile(text: large, url: root.appendingPathComponent("threshold.txt")))
        reader.tabs = [largeTab]
        reader.current = 0
        reader.reading = false
        reader.changing = true
        reader.editor.string = String(large.dropLast())
        reader.changing = false
        let before = reader.writingStatsStore.todayWords()
        print("DAILY initialLength=\(large.utf16.count), initialLastTracked=\(largeTab.lastTrackedWordCount), todayBefore=\(before)")
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        let after = reader.writingStatsStore.todayWords()
        print("DAILY afterDeleteLength=\(reader.editor.string.utf16.count), todayAfter=\(after), delta=\(after-before), expectedDelta=0")

        // Hold a pending background render, leave reading and edit, then let the old build finish.
        let gate = DispatchSemaphore(value: 0)
        let blocked = DispatchSemaphore(value: 0)
        reader.renderQueue.async { blocked.signal(); gate.wait() }
        blocked.wait()
        let body = String(repeating: "正文内容。\n\n", count: 4_100)
        let original = "# ORIGINAL\n\n" + body
        let modified = "# MODIFIED\n\n" + body
        let raceTab = ReaderTab(TextFile(text: original, url: root.appendingPathComponent("race.md")))
        reader.tabs = [raceTab]
        reader.selectTab(0, stash: false)
        let queuedGeneration = reader.presentationGeneration
        print("RACE queuedLength=\(original.utf16.count), reading=\(reader.reading), generation=\(queuedGeneration), skeleton=\(reader.preview.string.contains("正在排版"))")
        reader.toggleReading(nil)
        reader.changing = true
        reader.editor.string = modified
        reader.changing = false
        reader.textDidChange(Notification(name: NSText.didChangeNotification, object: reader.editor))
        print("RACE afterEdit reading=\(reader.reading), generation=\(reader.presentationGeneration), sourceHasModified=\(raceTab.file.text.contains("MODIFIED")), cacheEmpty=\(raceTab.rendered == nil)")
        gate.signal()
        try runLoop(until: { raceTab.rendered != nil })
        print("RACE lateCompletion cacheHasOriginal=\(raceTab.rendered!.attributedText.string.contains("ORIGINAL")), cacheHasModified=\(raceTab.rendered!.attributedText.string.contains("MODIFIED")), reading=\(reader.reading)")
        reader.toggleReading(nil)
        print("RACE reopenReading previewHasOriginal=\(reader.preview.string.contains("ORIGINAL")), previewHasModified=\(reader.preview.string.contains("MODIFIED")), sourceHasModified=\(raceTab.file.text.contains("MODIFIED"))")
        // preparedReading calls renderReading before selecting this same cached payload.
        // Call its non-UI data path here; the real operation creates a progress panel.
        reader.renderReading()
        let html = try ReadingShare.exportHTML(raceTab.rendered!.attributedText, title: "race")
        try html.write(to: root.appendingPathComponent("race-export.html"))
        let htmlText = String(data: html, encoding: .utf8)!
        print("RACE htmlDataPath hasOriginal=\(htmlText.contains("ORIGINAL")), hasModified=\(htmlText.contains("MODIFIED")), sourceHasModified=\(raceTab.file.text.contains("MODIFIED"))")
        let pdfData = try reader.exportPDFData()
        try pdfData.write(to: root.appendingPathComponent("race-export.pdf"))
        let pdfText = PDFDocument(data: pdfData)?.string ?? "<PDF extraction failed>"
        print("RACE pdfExport hasOriginal=\(pdfText.contains("ORIGINAL")), hasModified=\(pdfText.contains("MODIFIED")), sourceHasModified=\(raceTab.file.text.contains("MODIFIED"))")
        let saveURL = root.appendingPathComponent("race-saved.md")
        let saveResult = reader.saveCurrent(chosenDestination: saveURL)
        let saved = try String(contentsOf: saveURL, encoding: .utf8)
        print("RACE sourceSave result=\(saveResult), hasOriginal=\(saved.contains("ORIGINAL")), hasModified=\(saved.contains("MODIFIED")), exact=\(saved == modified)")
        print("StrictSafetyProbe complete")
    }
}
