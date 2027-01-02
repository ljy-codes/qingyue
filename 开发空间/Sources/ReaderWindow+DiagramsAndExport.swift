import AppKit
import CoreGraphics
import CryptoKit
import Foundation
import UniformTypeIdentifiers

enum MermaidDiagramCache {
    private static let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 64
        return c
    }()

    static func key(isFlowchart: Bool, source: String, fontSize: CGFloat, dark: Bool) -> NSString {
        let payload = "\(isFlowchart ? "flow" : "seq")|\(Int(fontSize.rounded()))|\(dark ? "d" : "l")|\(source)"
        let digest = SHA256.hash(data: Data(payload.utf8)).map { String(format: "%02x", $0) }.joined()
        return digest as NSString
    }

    static func image(forKey key: NSString) -> NSImage? { cache.object(forKey: key) }
    static func store(_ image: NSImage, forKey key: NSString) { cache.setObject(image, forKey: key) }
    static func clear() { cache.removeAllObjects() }
}

extension ReaderWindow {
    private struct MermaidFenceMatch {
        let range: NSRange
        let body: String
    }

    /// Scans fenced Mermaid blocks using the same line-oriented fence rules as the
    /// primary Markdown parser: outer fences isolate nested literal examples, closing
    /// fences may be longer than the opening fence, and the language token must be
    /// exactly `mermaid` (case-insensitive).
    private static func scanMermaidFences(in source: String) -> [MermaidFenceMatch] {
        let ns = source as NSString
        let totalLength = ns.length
        var results: [MermaidFenceMatch] = []
        var offset = 0

        var inFence = false
        var fenceChar: Character = "`"
        var fenceLen = 0
        var fenceIsMermaid = false
        var fenceStartLocation = 0
        var bodyStartLocation = 0

        while offset < totalLength {
            var lineStart = 0
            var lineEnd = 0
            var contentEnd = 0
            ns.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentEnd, for: NSRange(location: offset, length: 0))
            let line = ns.substring(with: NSRange(location: lineStart, length: contentEnd - lineStart))

            let leadingSpaces = line.prefix { $0 == " " }.count
            if leadingSpaces <= 3 {
                let rest = line.dropFirst(leadingSpaces)
                if let first = rest.first, first == "`" || first == "~" {
                    let count = rest.prefix { $0 == first }.count
                    if count >= 3 {
                        let afterMarker = rest.dropFirst(count)
                        if !inFence {
                            // Backtick info strings cannot contain backticks per CommonMark.
                            if first == "~" || !afterMarker.contains("`") {
                                let info = afterMarker.trimmingCharacters(in: .whitespacesAndNewlines)
                                let firstToken = info.split(whereSeparator: { $0 == " " || $0 == "\t" }).first.map(String.init) ?? ""
                                inFence = true
                                fenceChar = first
                                fenceLen = count
                                fenceIsMermaid = firstToken.lowercased() == "mermaid"
                                fenceStartLocation = lineStart
                                bodyStartLocation = lineEnd
                                offset = lineEnd
                                continue
                            }
                        } else if first == fenceChar, count >= fenceLen,
                                  afterMarker.trimmingCharacters(in: .whitespaces).isEmpty {
                            if fenceIsMermaid {
                                let bodyLen = max(0, lineStart - bodyStartLocation)
                                let body = ns.substring(with: NSRange(location: bodyStartLocation, length: bodyLen))
                                results.append(MermaidFenceMatch(
                                    range: NSRange(location: fenceStartLocation, length: lineEnd - fenceStartLocation),
                                    body: body
                                ))
                            }
                            inFence = false
                            fenceIsMermaid = false
                            offset = lineEnd
                            continue
                        }
                    }
                }
            }
            offset = lineEnd
        }
        return results
    }

    static func renderDiagramsInto(_ text: NSAttributedString, source: String, fontSize: CGFloat, dark: Bool, lineSpacing: CGFloat, paragraphSpacing: CGFloat, mutedColor: NSColor) -> (attributed: NSAttributedString, notices: [String]) {
        guard source.utf16.count <= 500_000 else { return (text, []) }
        let output = NSMutableAttributedString(attributedString: text)
        let matches = scanMermaidFences(in: source)
        struct EditOp {
            let range: NSRange
            let replacement: NSAttributedString
        }
        var operations: [EditOp] = []
        var notices: [String] = []
        var total = 0, events = 0
        for match in matches.prefix(12) {
            let body = match.body; total += body.utf16.count
            if total > 64_000 { break }
            let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
            let isFlowchart = trimmedBody.range(of: #"^(?i)(flowchart|graph)\b"#, options: .regularExpression) != nil
            var matchedDisplayRange: NSRange?
            text.enumerateAttribute(ReadingDocument.sourceRangeAttribute, in: NSRange(location: 0, length: text.length)) { value, range, _ in
                guard let sourceRange = (value as? NSValue)?.rangeValue,
                      NSIntersectionRange(sourceRange, match.range).length > 0 else { return }
                if let current = matchedDisplayRange {
                    matchedDisplayRange = NSUnionRange(current, range)
                } else {
                    matchedDisplayRange = range
                }
            }
            guard let targetRange = matchedDisplayRange else { continue }
            do {
                let cacheKey = MermaidDiagramCache.key(isFlowchart: isFlowchart, source: body, fontSize: fontSize + 1, dark: dark)
                let image: NSImage
                if let cached = MermaidDiagramCache.image(forKey: cacheKey) {
                    image = cached
                } else if isFlowchart {
                    let diagram = try MermaidFlowchart.parse(body); events += diagram.edges.count
                    if events > 400 { break }
                    image = try MermaidFlowchart.render(body, fontSize: fontSize + 1, dark: dark)
                    MermaidDiagramCache.store(image, forKey: cacheKey)
                } else {
                    let diagram = try MermaidSequence.parse(body); events += diagram.events.count
                    if events > 400 { break }
                    image = try MermaidSequence.render(body, fontSize: fontSize + 1, dark: dark)
                    MermaidDiagramCache.store(image, forKey: cacheKey)
                }
                let attachment = NSTextAttachment(); attachment.image = image
                let width = min(680, image.size.width)
                attachment.bounds = NSRect(x: 0, y: 0, width: width, height: image.size.height * width / max(1, image.size.width))
                let label = NSMutableAttributedString(attachment: attachment)
                let baseParagraph = NSMutableParagraphStyle()
                baseParagraph.alignment = .center
                baseParagraph.lineSpacing = lineSpacing
                baseParagraph.paragraphSpacingBefore = round(fontSize * 0.5)
                baseParagraph.paragraphSpacing = paragraphSpacing
                label.addAttribute(.paragraphStyle, value: baseParagraph, range: NSRange(location: 0, length: label.length))
                label.append(NSAttributedString(string: "\n", attributes: [.paragraphStyle: baseParagraph]))
                label.addAttributes([
                    ReadingDocument.sourceRangeAttribute: NSValue(range: match.range),
                    NSAttributedString.Key("qingyue.blockKind"): "diagram",
                    NSAttributedString.Key("qingyue.mermaidSource"): body,
                    ReadingMediaLoader.altAttribute: isFlowchart ? "Mermaid 流程图" : "Mermaid 时序图"
                ], range: NSRange(location: 0, length: label.length))
                // Hide raw Mermaid fenced source in reading view when diagram renders cleanly.
                operations.append(EditOp(range: targetRange, replacement: label))
            } catch {
                let prefix = isFlowchart ? "流程图保留源码：" : "时序图保留源码："
                let reason = prefix + error.localizedDescription
                notices.append(reason)
                let notice = NSAttributedString(string: reason + "\n", attributes: [
                    .foregroundColor: mutedColor,
                    .font: NSFont.systemFont(ofSize: fontSize),
                    ReadingDocument.sourceRangeAttribute: NSValue(range: NSRange(location: match.range.location, length: 0))
                ])
                operations.append(EditOp(range: NSRange(location: targetRange.location, length: 0), replacement: notice))
            }
        }
        for op in operations.reversed() {
            output.replaceCharacters(in: op.range, with: op.replacement)
        }
        return (output, notices)
    }

    func addSequenceDiagrams(_ text: NSAttributedString, source: String, forceLightForPrint: Bool = false) -> NSAttributedString {
        let useDark = forceLightForPrint ? false : dark
        let result = Self.renderDiagramsInto(text, source: source, fontSize: fontSize, dark: useDark, lineSpacing: readingLineSpacing, paragraphSpacing: readingParagraphSpacing, mutedColor: forceLightForPrint ? .darkGray : theme.muted)
        if !forceLightForPrint { active?.mediaNotices.append(contentsOf: result.notices) }
        return result.attributed
    }

    func showAttachment(_ attachment: NSTextAttachment) {
        let displayImage: NSImage?
        let title: String
        if let readingImg = attachment as? ReadingImageAttachment {
            displayImage = NSImage(data: readingImg.originalData) ?? readingImg.image
            let alt = readingImg.alternativeText.trimmingCharacters(in: .whitespacesAndNewlines)
            title = (alt.isEmpty ? "图片预览" : alt) + " · 双击切换比例 · ⌘/Ctrl+滚轮缩放"
        } else {
            displayImage = attachment.image
            title = "图片 / 图表 · 双击切换比例 · ⌘/Ctrl+滚轮缩放"
        }
        guard let image = displayImage else { return }
        let controller = ReaderResourceWindow(image: image, title: title)
        retainResource(controller); controller.showWindow(nil)
    }

    func readingContextMenu(offset: Int) -> NSMenu {
        contextualOffset = offset
        let menu = NSMenu()
        if isActiveReadOnly {
            let dup = NSMenuItem(title: "复制为可编辑副本", action: #selector(duplicateReadOnlyAsEditableCopy(_:)), keyEquivalent: "")
            dup.target = self
            menu.addItem(dup)
            menu.addItem(.separator())
        } else {
            let hasSelection = preview.selectedRange().length > 0
            let editItem = NSMenuItem(
                title: hasSelection ? "编辑所选" : "在此处编辑",
                action: hasSelection ? #selector(editSelectionFromPreview(_:)) : #selector(editAtContextOffsetFromPreview(_:)),
                keyEquivalent: ""
            )
            editItem.target = self
            menu.addItem(editItem)
            menu.addItem(.separator())
        }
        let searchItems = webSearchMenuItems(for: preview)
        if !searchItems.isEmpty {
            for item in searchItems { menu.addItem(item) }
            menu.addItem(.separator())
        }
        for (title, action) in [
            ("复制选中图文", #selector(copyReadingSelection(_:))),
            ("复制全文（含图片）", #selector(copyReadingFull(_:))),
            ("复制全文纯文本", #selector(copyReadingPlain(_:))),
            ("复制 Markdown 源文", #selector(copyMarkdownSource(_:))),
            ("复制当前代码 / 图表源码", #selector(copyCodeBlock(_:))),
            ("复制当前表格", #selector(copyTableBlock(_:))),
            ("展开表格（横向滚动）", #selector(expandTable(_:))),
            ("查看图片 / 图表", #selector(openContextAttachment(_:))),
            ("导出 PDF…", #selector(exportReadingPDF(_:)))
        ] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: ""); item.target = self; menu.addItem(item)
        }
        return menu
    }

    @objc func openContextAttachment(_ sender: Any?) {
        guard let text = preview.textStorage, text.length > 0 else { return }
        let index = min(contextualOffset, text.length - 1)
        if let attachment = text.attribute(.attachment, at: index, effectiveRange: nil) as? NSTextAttachment { showAttachment(attachment) }
    }

    func readingBlock(_ kind: String) -> NSRange? {
        guard let text = preview.textStorage, text.length > 0 else { return nil }
        let index = min(max(0, contextualOffset), text.length - 1)
        var range = NSRange()
        guard text.attribute(NSAttributedString.Key("qingyue.blockKind"), at: index, longestEffectiveRange: &range, in: NSRange(location: 0, length: text.length)) as? String == kind else { return nil }
        return range
    }

    @objc func copyCodeBlock(_ sender: Any?) {
        if let text = preview.textStorage, text.length > 0 {
            let index = min(max(0, contextualOffset), text.length - 1)
            if let mermaid = text.attribute(NSAttributedString.Key("qingyue.mermaidSource"), at: index, effectiveRange: nil) as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(mermaid, forType: .string)
                updateStatus("已复制 Mermaid 图表源码")
                return
            }
            if let svg = text.attribute(NSAttributedString.Key("qingyue.svgSource"), at: index, effectiveRange: nil) as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(svg, forType: .string)
                updateStatus("已复制 SVG 图表源码")
                return
            }
        }
        if let range = readingBlock("code") {
            copyReadingRange(range)
        } else {
            updateStatus("请先在代码块或图表上右键操作")
        }
    }

    @objc func copyTableBlock(_ sender: Any?) {
        if let range = readingBlock("table") { copyReadingRange(range) }
        else { updateStatus("请先在表格内右键操作") }
    }

    @objc func expandTable(_ sender: Any?) {
        guard let range = readingBlock("table"), let text = preview.textStorage else { updateStatus("请先在表格内右键操作"); return }
        let controller = ReaderResourceWindow(text: text.attributedSubstring(from: range), title: "展开表格 · 横向滚动")
        retainResource(controller); controller.showWindow(nil)
    }

    @objc func copyReadingSelection(_ sender: Any?) { copyReadingRange(preview.selectedRange()) }

    func copyReadingRange(_ range: NSRange) {
        guard let text = preview.textStorage, range.length > 0, range.location <= text.length, range.length <= text.length - range.location else { updateStatus("请先选择阅读内容"); return }
        do {
            let data = try ReadingShare.clipboard(text.attributedSubstring(from: range))
            NSPasteboard.general.declareTypes(Array(data.keys), owner: nil)
            for (kind, value) in data { NSPasteboard.general.setData(value, forType: kind) }
            updateStatus("已复制选中图文，接收应用支持程度可能不同")
        } catch { showError(error) }
    }

    func preparedReading(_ action: @escaping (NSAttributedString) -> Void) {
        guard let tab = active else { return }
        let oldSelection = preview.selectedRange(), oldOrigin = previewScroll.contentView.bounds.origin
        let oldPresentation = tab.rendered?.attributedText
        stashCurrent(); renderReading()
        if oldPresentation === tab.rendered?.attributedText {
            preview.setSelectedRange(oldSelection); scrollDocument(previewScroll, to: oldOrigin)
        }
        let id = tab.file.id, text = tab.file.text
        let wait = ReaderOperation(title: "准备图片与图文", parent: window); wait.stage("正在等待图片，最多5秒…")
        let deadline = Date(timeIntervalSinceNow: 5)
        func poll() {
            guard !wait.cancelled, self.active?.file.id == id, self.active?.file.text == text else { wait.finish(); return }
            if tab.mediaTask?.isFinished == true || tab.kind != .markdown || Date() >= deadline {
                wait.finish()
                if Date() >= deadline || !tab.mediaNotices.isEmpty {
                    guard self.alert("部分图片未准备完成", "可继续复制当前内容，或取消后重试。\n" + tab.mediaNotices.joined(separator: "\n"), buttons: ["继续", "取消"]) == .alertFirstButtonReturn else { return }
                }
                if let attributed = tab.rendered?.attributedText { action(attributed) }
            } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { poll() } }
        }
        poll()
    }

    @objc func copyReadingFull(_ sender: Any?) {
        preparedReading { text in
            do { let values = try ReadingShare.clipboard(text); NSPasteboard.general.declareTypes(Array(values.keys), owner: nil); for (type, data) in values { NSPasteboard.general.setData(data, forType: type) }; self.updateStatus("已复制全文图文") }
            catch { self.showError(error) }
        }
    }

    @objc func copyReadingPlain(_ sender: Any?) {
        preparedReading { text in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(ReadingShare.plainText(text), forType: .string); self.updateStatus("已复制全文纯文本") }
    }

    @objc func copyMarkdownSource(_ sender: Any?) {
        if let source = active?.file.text { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(source, forType: .string); updateStatus("已复制源文") }
    }

    @objc func exportReadingHTML(_ sender: Any?) {
        preparedReading { text in
            let identity = self.active?.file.id
            let source = self.active?.file.text
            let title = self.active?.file.title ?? "轻阅文档"
            let panel = NSSavePanel(); panel.nameFieldStringValue = (self.active?.file.title ?? "文档") + ".html"
            guard self.runDocumentModal({ panel.runModal() }) == .OK, let url = panel.url else { return }
            guard self.active?.file.id == identity, self.active?.file.text == source else { self.updateStatus("文档已变化，请重新导出"); return }
            guard !self.tabs.contains(where: { $0.file.url?.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL }) else { self.updateStatus("导出不能覆盖正在打开的源文件，请使用新的.html文件名"); return }
            do { try ReadingShare.exportHTML(text, title: title).write(to: url, options: .atomic); self.updateStatus("已导出自包含HTML") } catch { self.showError(error) }
        }
    }

    /// Builds a print-ready light-paper attributed string for the active document.
    func buildPrintableAttributedString(for tab: ReaderTab, contentWidth: CGFloat) -> NSAttributedString {
        let printTheme = ReaderTheme(id: .paper, dark: false)
        var doc = ReadingDocument.build(
            text: tab.file.text,
            kind: tab.kind,
            palette: printTheme.palette,
            fontSize: min(16, max(11, fontSize)),
            readingFontName: readingFontName,
            lineSpacing: readingLineSpacing,
            paragraphSpacing: readingParagraphSpacing,
            autoHeadingStyling: autoHeadingStyling
        )
        if tab.kind == .markdown {
            let withDiagrams = addSequenceDiagrams(doc.attributedText, source: tab.file.text, forceLightForPrint: true)
            doc = doc.replacingPresentation(withDiagrams)
        }
        let mutable = NSMutableAttributedString(attributedString: doc.attributedText)
        if tab.kind == .markdown, let existingRendered = tab.rendered?.attributedText {
            // Carry over any already-decoded local images into the print copy.
            var loadedByRef: [String: ReadingImageAttachment] = [:]
            existingRendered.enumerateAttribute(.attachment, in: NSRange(location: 0, length: existingRendered.length)) { val, _, _ in
                if let img = val as? ReadingImageAttachment {
                    loadedByRef[img.reference] = img
                }
            }
            if !loadedByRef.isEmpty {
                var replacements: [(NSRange, ReadingImageAttachment)] = []
                mutable.enumerateAttribute(ReadingMediaLoader.referenceAttribute, in: NSRange(location: 0, length: mutable.length)) { refVal, range, _ in
                    if let ref = refVal as? String, let loaded = loadedByRef[ref] {
                        let clone = ReadingImageAttachment(
                            pngData: loaded.pngData,
                            originalData: loaded.originalData,
                            pixelSize: loaded.pixelSize,
                            reference: loaded.reference,
                            alt: loaded.alternativeText,
                            width: contentWidth - 16
                        )
                        replacements.append((range, clone))
                    }
                }
                for (range, att) in replacements.reversed() {
                    mutable.replaceCharacters(in: range, with: NSAttributedString(attachment: att))
                }
            }
        }
        mutable.enumerateAttribute(.attachment, in: NSRange(location: 0, length: mutable.length)) { value, _, _ in
            if let att = value as? NSTextAttachment, let image = att.image {
                let w = min(contentWidth - 16, image.size.width)
                att.bounds = NSRect(x: 0, y: 0, width: w, height: image.size.height * w / max(1, image.size.width))
            }
        }
        return mutable
    }

    /// Generates a paginated, printer-independent vector PDF for the active document.
    func exportPDFData() throws -> Data {
        guard let tab = active else {
            throw NSError(domain: "Qingyue.PDF", code: 1, userInfo: [NSLocalizedDescriptionKey: "当前没有可导出的文档。"])
        }
        stashCurrent()
        let pageSize = NSSize(width: 595.28, height: 841.89) // A4
        let marginX: CGFloat = 44
        let marginTop: CGFloat = 48
        let marginBottom: CGFloat = 48
        let contentWidth = pageSize.width - marginX * 2
        let pageBodyHeight = pageSize.height - marginTop - marginBottom

        let printable = buildPrintableAttributedString(for: tab, contentWidth: contentWidth)
        let storage = NSTextStorage(attributedString: printable.length > 0 ? printable : NSAttributedString(string: " "))
        let layoutManager = NSLayoutManager()
        let container = NSTextContainer(containerSize: NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        storage.addLayoutManager(layoutManager)
        layoutManager.addTextContainer(container)
        layoutManager.ensureLayout(for: container)

        let totalGlyphs = layoutManager.numberOfGlyphs
        var pageSlices: [(glyphRange: NSRange, topY: CGFloat, bottomY: CGFloat)] = []
        if totalGlyphs == 0 {
            pageSlices.append((NSRange(location: 0, length: 0), 0, pageBodyHeight))
        } else {
            var glyphIndex = 0
            var sliceStartGlyph = 0
            var sliceTopY: CGFloat = 0
            while glyphIndex < totalGlyphs {
                var lineRange = NSRange(location: 0, length: 0)
                let rect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: &lineRange)
                let lineBottom = rect.maxY
                if lineBottom - sliceTopY > pageBodyHeight && glyphIndex > sliceStartGlyph {
                    pageSlices.append((NSRange(location: sliceStartGlyph, length: glyphIndex - sliceStartGlyph), sliceTopY, rect.minY))
                    sliceStartGlyph = glyphIndex
                    sliceTopY = rect.minY
                }
                glyphIndex = max(glyphIndex + 1, NSMaxRange(lineRange))
                if pageSlices.count >= 1000 { break }
            }
            if sliceStartGlyph < totalGlyphs {
                let usedMaxY = layoutManager.usedRect(for: container).maxY
                pageSlices.append((NSRange(location: sliceStartGlyph, length: totalGlyphs - sliceStartGlyph), sliceTopY, max(sliceTopY + 20, usedMaxY)))
            }
        }

        let pdfData = NSMutableData()
        var mediaBox = CGRect(origin: .zero, size: pageSize)
        guard let consumer = CGDataConsumer(data: pdfData as CFMutableData),
              let cgContext = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
            throw NSError(domain: "Qingyue.PDF", code: 2, userInfo: [NSLocalizedDescriptionKey: "无法创建 PDF 绘图上下文。"])
        }
        let headerFont = NSFont.systemFont(ofSize: 9)
        let headerColor = NSColor(calibratedWhite: 0.45, alpha: 1)
        let docTitle = tab.file.title

        for (pageIdx, slice) in pageSlices.enumerated() {
            cgContext.beginPDFPage(nil)
            // Transform to flipped top-left coordinate system AND declare NSGraphicsContext
            // as flipped=true so AppKit draws glyphs, strings, and image attachments upright.
            cgContext.saveGState()
            cgContext.translateBy(x: 0, y: pageSize.height)
            cgContext.scaleBy(x: 1, y: -1)

            let nsContext = NSGraphicsContext(cgContext: cgContext, flipped: true)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = nsContext

            NSColor.white.setFill()
            NSRect(origin: .zero, size: pageSize).fill()

            let headerAttrs: [NSAttributedString.Key: Any] = [.font: headerFont, .foregroundColor: headerColor]
            (docTitle as NSString).draw(at: NSPoint(x: marginX, y: 20), withAttributes: headerAttrs)
            let pageNum = "第 \(pageIdx + 1) / \(pageSlices.count) 页" as NSString
            let numWidth = pageNum.size(withAttributes: headerAttrs).width
            pageNum.draw(at: NSPoint(x: pageSize.width - marginX - numWidth, y: pageSize.height - 28), withAttributes: headerAttrs)

            let clipRect = CGRect(x: marginX - 4, y: marginTop, width: contentWidth + 8, height: max(20, min(pageBodyHeight, slice.bottomY - slice.topY + 4)))
            cgContext.clip(to: clipRect)
            let drawOrigin = NSPoint(x: marginX, y: marginTop - slice.topY)
            if slice.glyphRange.length > 0 {
                layoutManager.drawBackground(forGlyphRange: slice.glyphRange, at: drawOrigin)
                let charRange = layoutManager.characterRange(forGlyphRange: slice.glyphRange, actualGlyphRange: nil)
                storage.enumerateAttribute(TextFeatures.quoteDepthAttribute, in: charRange) { value, range, _ in
                    guard let depth = value as? Int, depth > 0 else { return }
                    let gRange = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
                    guard gRange.length > 0 else { return }
                    let box = layoutManager.boundingRect(forGlyphRange: gRange, in: container).offsetBy(dx: drawOrigin.x, dy: drawOrigin.y)
                    let lastG = max(gRange.location, NSMaxRange(gRange) - 1)
                    let lastUsed = layoutManager.lineFragmentUsedRect(forGlyphAt: lastG, effectiveRange: nil).offsetBy(dx: drawOrigin.x, dy: drawOrigin.y)
                    let h = max(12, lastUsed.maxY - box.minY - 2)
                    let barColor = (storage.attribute(TextFeatures.quoteBarColorAttribute, at: range.location, effectiveRange: nil) as? NSColor) ?? NSColor(calibratedRed: 0.18, green: 0.36, blue: 0.60, alpha: 0.40)
                    barColor.setFill()
                    for level in 0..<min(6, depth) {
                        NSBezierPath(roundedRect: NSRect(x: floor(drawOrigin.x + CGFloat(level) * 16 + 4), y: floor(box.minY + 1), width: 2, height: h), xRadius: 1, yRadius: 1).fill()
                    }
                }
                layoutManager.drawGlyphs(forGlyphRange: slice.glyphRange, at: drawOrigin)
            }
            NSGraphicsContext.restoreGraphicsState()
            cgContext.restoreGState()
            cgContext.endPDFPage()
        }
        cgContext.closePDF()
        return pdfData as Data
    }

    @objc func exportReadingPDF(_ sender: Any?) {
        guard active != nil else { return }
        preparedReading { _ in
            guard let tab = self.active else { return }
            let identity = tab.file.id, source = tab.file.text
            let baseName = (tab.file.title as NSString).deletingPathExtension
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.pdf]
            panel.nameFieldStringValue = (baseName.isEmpty ? "轻阅文档" : baseName) + ".pdf"
            panel.canCreateDirectories = true
            panel.prompt = "导出 PDF"
            guard self.runDocumentModal({ panel.runModal() }) == .OK, let url = panel.url else { return }
            guard self.active?.file.id == identity, self.active?.file.text == source else {
                self.updateStatus("文档已变化，请重新导出"); return
            }
            guard !self.tabs.contains(where: { $0.file.url?.resolvingSymlinksInPath().standardizedFileURL == url.resolvingSymlinksInPath().standardizedFileURL }) else {
                self.updateStatus("导出不能覆盖正在打开的源文件"); return
            }
            do {
                let data = try self.exportPDFData()
                try data.write(to: url, options: .atomic)
                self.updateStatus("已导出 PDF · \(url.lastPathComponent)")
            } catch {
                self.showError(error)
            }
        }
    }

    @objc func printCurrentDocument(_ sender: Any?) {
        guard let tab = active else { return }
        stashCurrent()
        let contentWidth: CGFloat = 507
        let printable = buildPrintableAttributedString(for: tab, contentWidth: contentWidth)
        let printView = NSTextView(frame: NSRect(x: 0, y: 0, width: contentWidth, height: 720))
        printView.backgroundColor = .white
        printView.drawsBackground = true
        printView.isVerticallyResizable = true
        printView.isHorizontallyResizable = false
        printView.textContainer?.widthTracksTextView = true
        printView.textContainer?.containerSize = NSSize(width: contentWidth, height: CGFloat.greatestFiniteMagnitude)
        printView.textStorage?.setAttributedString(printable)
        printView.layoutManager?.ensureLayout(for: printView.textContainer!)
        let used = printView.layoutManager?.usedRect(for: printView.textContainer!).height ?? 720
        printView.setFrameSize(NSSize(width: contentWidth, height: max(200, ceil(used + 24))))
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.topMargin = 42; info.bottomMargin = 42; info.leftMargin = 44; info.rightMargin = 44
        let op = NSPrintOperation(view: printView, printInfo: info)
        op.jobTitle = tab.file.title
        if let window {
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            _ = op.run()
        }
    }

    func collectWorkspaceQuickItems(excluding excludedPaths: Set<String>) -> [QuickOpenItem] {
        guard let root = workspaceRoot, FileManager.default.fileExists(atPath: root.path) else { return [] }
        var options = WorkspaceScanOptions()
        options.maximumFiles = 600
        options.maximumBytes = 64 * 1024 * 1024
        guard let files = try? WorkspaceScanner.scan(root: root, options: options) else { return [] }
        return files.compactMap { file in
            let std = URL(fileURLWithPath: file.path).standardizedFileURL.path
            guard !excludedPaths.contains(std) else { return nil }
            return QuickOpenItem(id: "workspace:" + std, title: URL(fileURLWithPath: std).lastPathComponent,
                                 subtitle: "工作区 · " + file.relativePath, isOpen: false, badge: "工作区")
        }
    }

    func readerCommandQuickItems() -> [QuickOpenItem] {
        var cmds: [QuickOpenItem] = [
            QuickOpenItem(id: "command:toggle-reading", title: reading ? "编辑原文" : "切换至阅读预览", subtitle: "命令 · 阅读 / 编辑 (⌘R)", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:toggle-dark", title: dark ? "切换为浅色外观" : "切换为深色外观", subtitle: "命令 · 明暗主题 (⌘⇧T)", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:focus", title: focused ? "退出专注模式" : "进入专注阅读", subtitle: "命令 · 视图 (⌘⇧F)", isOpen: false, badge: "命令")
        ]
        if active?.kind == .markdown {
            cmds.append(QuickOpenItem(id: "command:split", title: active?.splitPreview == true ? "关闭 Markdown 分屏" : "开启 Markdown 分屏编辑", subtitle: "命令 · 左右同步滚动", isOpen: false, badge: "命令"))
        }
        if !reading {
            cmds.append(QuickOpenItem(id: "command:format", title: "格式化 / 整理当前文档", subtitle: "命令 · 编辑 (⌘⌥F)", isOpen: false, badge: "命令"))
            if editor.selectedRange().length > 0 {
                cmds.append(QuickOpenItem(id: "command:format-selection", title: "格式化当前选区", subtitle: "命令 · 局部排版 (⌘⇧⌥F)", isOpen: false, badge: "命令"))
            }
        }
        for candidate in ReaderThemeID.allCases {
            cmds.append(QuickOpenItem(id: "command:theme-\(candidate.rawValue)", title: "主题：\(candidate.label)", subtitle: "命令 · \(candidate.detail)", isOpen: false, badge: "命令"))
        }
        cmds += [
            QuickOpenItem(id: "command:annotations", title: "查看当前文档批注", subtitle: "命令 · 摘录与备注", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:writing-stats", title: "写作统计与章节字数…", subtitle: "命令 · 今日目标与分章统计", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:local-history", title: "本地历史版本…", subtitle: "命令 · 对比并恢复历史快照", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:typewriter", title: typewriterScrolling ? "关闭打字机滚动" : "开启打字机滚动", subtitle: "命令 · 光标行保持居中", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:export-pdf", title: "导出 PDF…", subtitle: "命令 · 矢量分页文档", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:export-html", title: "导出自包含 HTML…", subtitle: "命令 · 图文单文件", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:settings", title: "打开阅读与外观设置…", subtitle: "命令 · 偏好设置 (⌘,)", isOpen: false, badge: "命令"),
            QuickOpenItem(id: "command:home", title: "返回书房首页", subtitle: "命令 · 书房", isOpen: false, badge: "命令")
        ]
        return cmds
    }

    func currentDocumentHeadingQuickItems() -> [QuickOpenItem] {
        guard let tab = active else { return [] }
        if tab.rendered == nil {
            tab.rendered = ReadingDocument.build(text: tab.file.text, kind: tab.kind, palette: theme.palette,
                                                 fontSize: tab.kind == .plain ? fontSize : fontSize + 1,
                                                 readingFontName: readingFontName, lineSpacing: readingLineSpacing,
                                                 paragraphSpacing: readingParagraphSpacing,
                                                 autoHeadingStyling: autoHeadingStyling)
        }
        let headings = (tab.rendered?.headings.isEmpty == false ? tab.rendered!.headings : activeOutlineHeadings())
        return headings.prefix(400).map { h in
            let line = sourceLine(at: h.sourceRange.location)
            return QuickOpenItem(id: "heading:\(h.sourceRange.location)", title: h.title,
                                 subtitle: "跳转章节 · 第 \(line) 行", isOpen: false, badge: "章节")
        }
    }

    @objc func quickOpen(_ sender: Any?) {
        if isEPUBPresented?() == true { onEPUBQuickOpen?(); return }
        guard !restoringWorkspace else { return }
        let opened = tabs.map { tab in
            QuickOpenItem(id: "tab:" + tab.file.id.uuidString, title: tab.file.title, subtitle: tab.file.url?.path ?? "未保存的文本", isOpen: true)
        }
        var seenPaths = Set(tabs.compactMap { $0.file.url?.standardizedFileURL.path })
        let recentItems = recent.compactMap { raw -> QuickOpenItem? in
            let std = URL(fileURLWithPath: raw).standardizedFileURL.path
            guard seenPaths.insert(std).inserted else { return nil }
            return QuickOpenItem(id: "path:" + std, title: URL(fileURLWithPath: std).lastPathComponent, subtitle: std, isOpen: false)
        }
        let workspaceItems = collectWorkspaceQuickItems(excluding: seenPaths)
        let commandItems = readerCommandQuickItems()
        let headingItems = currentDocumentHeadingQuickItems()
        let palette = QuickOpenPalette(window: theme.window, editor: theme.editor, text: theme.text, muted: theme.muted, accent: theme.accent, selection: theme.selection, dark: theme.dark)
        quickOpenController?.close()
        quickOpenController = QuickOpenController(items: opened + recentItems + workspaceItems + commandItems + headingItems, palette: palette) { [weak self] id in
            guard let self else { return }
            self.handleQuickOpenSelection(id)
        }
        quickOpenController?.present(relativeTo: window)
    }

    func handleQuickOpenSelection(_ id: String) {
        if id.hasPrefix("tab:") {
            homeActivateQuickItem(id)
            window?.makeKeyAndOrderFront(nil)
        } else if id.hasPrefix("path:") {
            openURLs([URL(fileURLWithPath: String(id.dropFirst(5)))])
            if isEPUBPresented?() != true { window?.makeKeyAndOrderFront(nil) }
        } else if id.hasPrefix("workspace:") {
            openURLs([URL(fileURLWithPath: String(id.dropFirst("workspace:".count)))])
            if isEPUBPresented?() != true { window?.makeKeyAndOrderFront(nil) }
        } else if id.hasPrefix("heading:"), let offset = Int(id.dropFirst("heading:".count)) {
            pushNavigation()
            scrollToSource(offset)
            window?.makeKeyAndOrderFront(nil)
            window?.makeFirstResponder(displayedTextView)
            updateStatus("已跳转至章节")
        } else if id.hasPrefix("command:theme-") {
            let raw = String(id.dropFirst("command:theme-".count))
            if let targetTheme = ReaderThemeID(rawValue: raw) {
                switchReaderTheme(targetTheme)
            }
        } else {
            switch id {
            case "command:toggle-reading": toggleReading(nil)
            case "command:toggle-dark": toggleTheme(nil)
            case "command:focus": toggleFocus(nil)
            case "command:split": toggleSplitPreview(nil)
            case "command:format": formatDocument(nil)
            case "command:format-selection": formatSelection(nil)
            case "command:annotations": showAnnotations(nil)
            case "command:writing-stats": showWritingStats(nil)
            case "command:local-history": showLocalHistory(nil)
            case "command:typewriter": toggleTypewriterScrolling(nil)
            case "command:export-pdf": exportReadingPDF(nil)
            case "command:export-html": exportReadingHTML(nil)
            case "command:settings": showPreferences(nil)
            case "command:home": onReturnHome?()
            default: break
            }
        }
    }
}
