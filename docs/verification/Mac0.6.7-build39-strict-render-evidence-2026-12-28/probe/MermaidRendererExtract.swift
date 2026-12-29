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

enum StrictMermaidRenderer {
    static func renderDiagramsInto(_ text: NSAttributedString, source: String, fontSize: CGFloat, dark: Bool, lineSpacing: CGFloat, paragraphSpacing: CGFloat, mutedColor: NSColor) -> (attributed: NSAttributedString, notices: [String]) {
        guard source.utf16.count <= 500_000 else { return (text, []) }
        let output = NSMutableAttributedString(attributedString: text)
        guard let regex = try? NSRegularExpression(pattern: #"(?m)^ {0,3}(`{3,}|~{3,})mermaid[^\r\n]*\r?\n([\s\S]*?)^ {0,3}\1[ \t]*(?:\r?\n|$)"#) else { return (text, []) }
        let ns = source as NSString
        let matches = regex.matches(in: source, range: NSRange(location: 0, length: ns.length))
        struct EditOp {
            let range: NSRange
            let replacement: NSAttributedString
        }
        var operations: [EditOp] = []
        var notices: [String] = []
        var total = 0, events = 0
        for match in matches.prefix(12) {
            let body = ns.substring(with: match.range(at: 2)); total += body.utf16.count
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

}
