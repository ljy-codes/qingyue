import AppKit
import Foundation

/// Exercises the Markdown-facing SVG contract, including the same lower-case
/// attributes and missing-page-CSS pattern as exported documentation diagrams.
/// No customer document is committed as a test fixture. An optional local path
/// can verify a real document and export its diagram PNGs for visual inspection.
@main
struct InlineSVGTests {
    private static var checks = 0
    private static let palette = EditorPalette(background: .black, foreground: .white, muted: .gray,
        accent: .systemBlue, string: .systemGreen, number: .systemOrange, comment: .systemGray, key: .systemPurple)
    private static let graphic = """
    <svg xmlns="http://www.w3.org/2000/svg" width="640" height="180" viewbox="0 0 640 180" role="img" aria-labelledby="chart-title">
      <title id="chart-title">测试流程图</title>
      <desc>仅用于渲染、复制和源位置回归的合成样本。</desc>
      <defs><marker id="arrow" markerwidth="8" markerheight="8" refx="7" refy="4" orient="auto"><path class="diagram-arrow" d="M0,0 L8,4 L0,8 Z"/></marker></defs>
      <rect class="diagram-boundary" x="20" y="45" width="200" height="70" rx="5"/>
      <text x="120" y="85" text-anchor="middle">开始处理</text>
      <path class="diagram-call" d="M220 80 H425" marker-end="url(#arrow)"/>
      <rect class="diagram-note" x="440" y="45" width="180" height="70" rx="5"/>
      <text x="530" y="85" text-anchor="middle">完成</text>
    </svg>
    """

    static func main() throws {
        _ = NSApplication.shared
        let wrapped = "<div class=\"flow-wrap\">\n" + graphic + "\n</div>"
        let source = "# 前文😀\n\n前文不可丢。\n\n" + wrapped + "\n\n1. 后续步骤不可丢。\n\n## 后文😀\n\n尾文不可丢。\n"
        let reading = build(source)
        let rendered = reading.attributedText
        let images = attachments(rendered)
        try expect(images.count == 1, "lower-case attributes, local marker references and namespace render one SVG")
        let attachment = try require(images.first?.value, "SVG attachment exists")
        let image = try require(attachment.image, "SVG attachment has a decoded raster image")
        try expect(image.size.width == 640 && image.size.height == 180, "SVG retains its natural aspect ratio")
        try expect(!rendered.string.contains("<svg") && !rendered.string.contains("<div"), "supported SVG and its wrapper do not leak into reading text")
        for value in ["前文不可丢。", "后续步骤不可丢。", "后文😀", "尾文不可丢。"] {
            try expect(rendered.string.contains(value), "text before and after a graphic survives: \(value)")
        }
        try expect(reading.headings.map(\.title) == ["前文😀", "后文😀"], "SVG does not disrupt the outline")
        let imageLocation = images[0].range.location
        try expect(rendered.attribute(NSAttributedString.Key("qingyue.blockKind"), at: imageLocation, effectiveRange: nil) as? String == "svg", "SVG is not marked as a disposable Mermaid preview")
        let sourcePoint = (source as NSString).range(of: "marker-end").location
        try expect(NSLocationInRange(imageLocation, reading.displayRange(forSourceOffset: sourcePoint)), "an interior SVG source point maps to the attachment block")
        let mappedSource = reading.sourceRange(forDisplayOffset: imageLocation)
        try expect((source as NSString).substring(with: mappedSource).contains(wrapped), "the attachment maps back to the complete original wrapper and SVG")
        for segment in reading.segments {
            try expect(segment.sourceRange.location >= 0 && NSMaxRange(segment.sourceRange) <= (source as NSString).length,
                       "SVG and surrounding source mappings remain in bounds")
        }

        let png = try pngData(image)
        let bitmap = try require(NSBitmapImageRep(data: png), "rendered SVG has valid PNG pixels")
        try expect(bitmap.pixelsWide == 1280 && bitmap.pixelsHigh == 360, "SVG raster is sharp at two times logical size")
        try expect(bitmap.pixelsWide * bitmap.pixelsHigh <= 4_000_000, "SVG raster respects the per-image budget")
        try expect(visibleInk(bitmap) > 400, "missing page stylesheet still produces visible shapes, labels and lines")
        // The source only uses class names. A blue-tinted box and amber-tinted
        // note therefore prove the fallback classes produce distinct fills.
        try expect(hasColor(bitmap, matching: { $0.blueComponent > $0.redComponent + 0.025 && $0.redComponent > 0.65 }), "boundary class receives a readable pale blue fill")
        try expect(hasColor(bitmap, matching: { $0.redComponent > $0.blueComponent + 0.07 && $0.redComponent > 0.8 }), "note class receives a readable pale amber fill")
        let withoutArrow = build(graphic.replacingOccurrences(of: " marker-end=\"url(#arrow)\"", with: "")).attributedText
        let unmarkedImage = try require(attachments(withoutArrow).first?.value.image, "unmarked SVG comparison renders")
        let unmarkedBitmap = try require(NSBitmapImageRep(data: try pngData(unmarkedImage)), "unmarked comparison has pixels")
        try expect(pixelDifferences(bitmap, unmarkedBitmap, in: NSRect(x: 805, y: 130, width: 60, height: 60)) > 12,
                   "a local marker visibly draws an arrowhead instead of an unmarked connector")

        let html = String(data: try ReadingShare.exportHTML(rendered), encoding: .utf8) ?? ""
        try expect(html.contains("data:image/png;base64,") && html.contains("测试流程图"), "HTML export includes PNG and SVG alternate text")
        try expect(!html.contains("<svg") && !html.contains("file://"), "SVG sharing embeds raster bytes without raw executable SVG or local paths")
        let imageOnly = rendered.attributedSubstring(from: images[0].range)
        let selectionHTML = String(data: try ReadingShare.exportHTML(imageOnly), encoding: .utf8) ?? ""
        try expect(selectionHTML.contains("data:image/png;base64,") && !selectionHTML.contains("尾文不可丢"), "selection export includes the selected diagram without widening the range")
        let board = try ReadingShare.clipboard(rendered)
        try expect(board[.html] != nil && board[.rtfd] != nil && board[.string] != nil, "diagram clipboard offers HTML, native rich data and plain text")
        try expect(ReadingShare.plainText(rendered).contains("测试流程图"), "plain text retains the diagram alternate text")

        for literal in ["```html\n" + graphic + "\n```", "~~~svg\n" + graphic + "\n~~~",
                        graphic.split(separator: "\n", omittingEmptySubsequences: false).map { "    " + $0 }.joined(separator: "\n")] {
            let value = build(literal).attributedText
            try expect(attachments(value).isEmpty && value.string.contains("<svg"), "fenced and indented SVG remain literal code")
        }

        let mixed = "<div>\n前置文字不可丢\n" + graphic + "\n后置文字不可丢\n</div>\n"
        let mixedResult = build(mixed).attributedText
        try expect(mixedResult.string.contains("前置文字不可丢") && mixedResult.string.contains("后置文字不可丢"), "a wrapper with real text never swallows its surrounding text")
        let sameLine = "<svg width=\"20\" height=\"20\"><rect width=\"10\" height=\"10\"/></svg>同行尾文不可丢"
        try expect(build(sameLine).attributedText.string.contains("同行尾文不可丢"), "text after a same-line SVG closing tag survives")
        let safeStyle = "<svg width=\"20\" height=\"20\"><rect width=\"10\" height=\"10\" style=\"fill:#aabbcc;stroke:#112233;stroke-width:1\"/></svg>"
        try expect(attachments(build(safeStyle).attributedText).count == 1, "allowlisted inline presentation declarations render")

        let rejected: [(String, String)] = [
            ("bad XML", "<svg width=\"10\" height=\"10\"><rect></svg>"),
            ("unknown element", "<svg width=\"10\" height=\"10\"><foreignObject><p>x</p></foreignObject></svg>"),
            ("unknown attribute", "<svg width=\"10\" height=\"10\" unexpected=\"1\"></svg>"),
            ("event handler", "<svg width=\"10\" height=\"10\" onload=\"alert(1)\"></svg>"),
            ("external image", "<svg width=\"10\" height=\"10\"><image href=\"https://invalid.test/a.png\"/></svg>"),
            ("external marker", "<svg width=\"10\" height=\"10\"><path d=\"M0 0 L10 10\" marker-end=\"url(https://invalid.test/a.svg#x)\"/></svg>"),
            ("CSS import", "<svg width=\"10\" height=\"10\"><style>@import url(https://invalid.test/x);</style></svg>"),
            ("CSS URL", "<svg width=\"10\" height=\"10\"><rect width=\"10\" height=\"10\" style=\"fill:url(https://invalid.test/x)\"/></svg>"),
            ("DOCTYPE and entity", "<svg width=\"10\" height=\"10\"><!DOCTYPE svg [<!ENTITY x SYSTEM 'file:///private/etc/passwd'>]><text>&x;</text></svg>"),
            ("processing instruction", "<svg width=\"10\" height=\"10\"><?xml-stylesheet href='https://invalid.test/x'?><rect/></svg>"),
            ("oversized dimensions", "<svg width=\"999999\" height=\"10\"><rect/></svg>"),
            ("pixel budget", "<svg width=\"3000\" height=\"3000\"><rect/></svg>"),
            ("invalid viewBox", "<svg viewBox=\"0 0 20\"><rect/></svg>"),
            ("nonfinite dimensions", "<svg width=\"NaN\" height=\"10\"><rect/></svg>"),
            ("numeric overflow dimensions", "<svg width=\"1e309\" height=\"10\"><rect/></svg>"),
            ("numeric overflow viewBox", "<svg viewbox=\"0 0 1e309 20\"><rect/></svg>"),
            ("duplicate IDs", "<svg width=\"10\" height=\"10\"><g id=\"a\"/><g id=\"a\"/></svg>"),
            ("nested SVG", "<svg width=\"10\" height=\"10\"><svg width=\"999999\" height=\"999999\"/></svg>"),
            ("node budget", "<svg width=\"10\" height=\"10\">" + String(repeating: "<rect/>", count: 2001) + "</svg>"),
            ("depth budget", "<svg width=\"10\" height=\"10\">" + String(repeating: "<g>", count: 33) + "x" + String(repeating: "</g>", count: 33) + "</svg>")
        ]
        for (label, input) in rejected {
            let result = build("前\n\n" + input + "\n\n后\n").attributedText
            try expect(attachments(result).isEmpty, "untrusted or over-budget SVG does not reach the rasterizer: \(label)")
            try expect(result.string.contains("前") && result.string.contains("后") && result.string.contains("<svg"), "rejected SVG retains source and surrounding text: \(label)")
        }
        let countBudget = String(repeating: "<svg width=\"20\" height=\"20\"><rect width=\"10\" height=\"10\"/></svg>\n\n", count: 13)
        try expect(attachments(build(countBudget).attributedText).count == 12, "per-document SVG count is capped and the remaining source stays visible")
        let totalPixels = String(repeating: "<svg width=\"1000\" height=\"1000\"><rect width=\"10\" height=\"10\"/></svg>\n\n", count: 5)
        let pixelLimited = build(totalPixels).attributedText
        try expect(attachments(pixelLimited).count == 4 && pixelLimited.string.contains("<svg"),
                   "total raster pixels are bounded across several SVGs while excess source remains visible")

        if CommandLine.arguments.count > 1 {
            let sourceURL = URL(fileURLWithPath: CommandLine.arguments[1])
            let bytesBefore = try Data(contentsOf: sourceURL)
            let actual = build(try String(contentsOf: sourceURL, encoding: .utf8)).attributedText
            let actualImages = attachments(actual)
            try expect(!actualImages.isEmpty, "the optional actual Markdown contains a rendered inline SVG")
            for (index, value) in actualImages.enumerated() {
                if let image = value.value.image {
                    let output = FileManager.default.temporaryDirectory.appendingPathComponent("qingyue-inline-svg-\(index + 1).png")
                    try pngData(image).write(to: output)
                    print("Visual artifact: \(output.path)")
                }
            }
            try expect(try Data(contentsOf: sourceURL) == bytesBefore, "reading the optional actual document never modifies its bytes")
        }
        print("InlineSVGTests: \(checks) checks passed")
    }

    private static func build(_ source: String) -> ReadingDocument {
        ReadingDocument.build(text: source, kind: .markdown, palette: palette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 6)
    }
    private static func attachments(_ text: NSAttributedString) -> [(range: NSRange, value: NSTextAttachment)] {
        var result: [(NSRange, NSTextAttachment)] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let image = value as? NSTextAttachment { result.append((range, image)) }
        }
        return result
    }
    private static func pngData(_ image: NSImage) throws -> Data {
        if let bitmap = image.representations.compactMap({ $0 as? NSBitmapImageRep }).first,
           let png = bitmap.representation(using: .png, properties: [:]) { return png }
        throw failure("SVG raster bitmap is missing")
    }
    private static func visibleInk(_ bitmap: NSBitmapImageRep) -> Int {
        var count = 0
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 3) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 3) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   max(color.redComponent, color.greenComponent, color.blueComponent) < 0.75 { count += 1 }
            }
        }
        return count
    }
    private static func hasColor(_ bitmap: NSBitmapImageRep, matching predicate: (NSColor) -> Bool) -> Bool {
        for y in stride(from: 0, to: bitmap.pixelsHigh, by: 5) {
            for x in stride(from: 0, to: bitmap.pixelsWide, by: 5) {
                if let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), predicate(color) { return true }
            }
        }
        return false
    }
    private static func pixelDifferences(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, in rect: NSRect) -> Int {
        guard a.pixelsWide == b.pixelsWide && a.pixelsHigh == b.pixelsHigh else { return 0 }
        var count = 0
        for y in max(0, Int(rect.minY))..<min(a.pixelsHigh, Int(rect.maxY)) {
            for x in max(0, Int(rect.minX))..<min(a.pixelsWide, Int(rect.maxX)) {
                if let left = a.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   let right = b.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                   abs(left.redComponent - right.redComponent) + abs(left.greenComponent - right.greenComponent) + abs(left.blueComponent - right.blueComponent) > 0.1 {
                    count += 1
                }
            }
        }
        return count
    }
    private static func expect(_ value: @autoclosure () throws -> Bool, _ message: String) throws {
        guard try value() else { throw failure(message) }; checks += 1
    }
    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw failure(message) }; return value
    }
    private static func failure(_ message: String) -> NSError {
        NSError(domain: "InlineSVGTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
