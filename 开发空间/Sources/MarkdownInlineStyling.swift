import AppKit
import Foundation

struct MarkdownTextColorPreset: Equatable {
    let id: String
    let label: String
    let hex: String

    var color: NSColor {
        TextFeatures.parseSafeInlineHexColor(hex)?.color ?? .labelColor
    }

    static let presets: [MarkdownTextColorPreset] = [
        MarkdownTextColorPreset(id: "red", label: "砖红", hex: "#C0392B"),
        MarkdownTextColorPreset(id: "orange", label: "琥珀橙", hex: "#C86D18"),
        MarkdownTextColorPreset(id: "green", label: "森绿", hex: "#217A4B"),
        MarkdownTextColorPreset(id: "blue", label: "靛蓝", hex: "#2563EB"),
        MarkdownTextColorPreset(id: "purple", label: "绛紫", hex: "#7C3AED"),
        MarkdownTextColorPreset(id: "slate", label: "青灰", hex: "#52606D"),
        MarkdownTextColorPreset(id: "brown", label: "深棕", hex: "#8D5524")
    ]
}

/// Source-preserving inline Markdown formatting for bold (`**...**`) and
/// curated inline text colors (`<span style="color:#RRGGBB">...</span>`).
enum MarkdownInlineStyling {
    private static let fullColorSpanRegex = try! NSRegularExpression(
        pattern: #"^<span[ \t]+style=(?:"color[ \t]*:[ \t]*(#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?)[ \t]*;?"|'color[ \t]*:[ \t]*(#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?)[ \t]*;?')>([\s\S]*?)</span>$"#
    )
    private static let anyColorSpanRegex = try! NSRegularExpression(
        pattern: #"<span[ \t]+style=(?:"color[ \t]*:[ \t]*#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?[ \t]*;?"|'color[ \t]*:[ \t]*#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?[ \t]*;?')>([\s\S]*?)</span>"#
    )
    private static let openColorSpanTailRegex = try! NSRegularExpression(
        pattern: #"<span[ \t]+style=(?:"color[ \t]*:[ \t]*(#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?)[ \t]*;?"|'color[ \t]*:[ \t]*(#[0-9A-Fa-f]{3}(?:[0-9A-Fa-f]{3})?)[ \t]*;?')>$"#
    )

    static func toggleBold(in text: String, selection: NSRange) -> TextEditResult? {
        let ns = text as NSString
        guard selection.length > 0, selection.location >= 0, NSMaxRange(selection) <= ns.length else { return nil }
        let selected = ns.substring(with: selection)
        guard !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        // Case 1: selection sits immediately inside `**...**`.
        if selection.location >= 2 && NSMaxRange(selection) + 2 <= ns.length {
            let before = ns.substring(with: NSRange(location: selection.location - 2, length: 2))
            let after = ns.substring(with: NSRange(location: NSMaxRange(selection), length: 2))
            if before == "**" && after == "**" && !selected.contains("\n") && !selected.contains("\r") {
                let outerRange = NSRange(location: selection.location - 2, length: selection.length + 4)
                return TextEditResult(
                    range: outerRange,
                    replacement: selected,
                    selection: NSRange(location: outerRange.location, length: selected.utf16.count)
                )
            }
        }

        // Case 2: selection itself includes outer `**...**`.
        if !selected.contains("\n") && !selected.contains("\r"),
           selected.hasPrefix("**"), selected.hasSuffix("**"), selected.utf16.count > 4 {
            let inner = String(selected.dropFirst(2).dropLast(2))
            if !inner.isEmpty && !inner.contains("**") {
                return TextEditResult(
                    range: selection,
                    replacement: inner,
                    selection: NSRange(location: selection.location, length: inner.utf16.count)
                )
            }
        }

        // Case 3: single-line wrap; place selection on the inner text so repeating toggles back cleanly.
        if !selected.contains("\n") && !selected.contains("\r") {
            let wrapped = "**" + selected + "**"
            return TextEditResult(
                range: selection,
                replacement: wrapped,
                selection: NSRange(location: selection.location + 2, length: selected.utf16.count)
            )
        }

        // Case 4: multi-line selection — wrap or unwrap each non-blank line independently.
        let lines = splitLinesPreservingEndings(selected)
        let nonBlankLines = lines.filter { !$0.content.trimmingCharacters(in: .whitespaces).isEmpty }
        guard !nonBlankLines.isEmpty else { return nil }
        let allBold = nonBlankLines.allSatisfy { line in
            let t = line.content.trimmingCharacters(in: .whitespaces)
            return t.hasPrefix("**") && t.hasSuffix("**") && t.utf16.count > 4
        }
        let rebuilt = lines.map { part -> String in
            let trimmed = part.content.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return part.content + part.ending }
            let leadLen = part.content.prefix(while: { $0 == " " || $0 == "\t" }).count
            let trailLen = part.content.reversed().prefix(while: { $0 == " " || $0 == "\t" }).count
            let lead = String(part.content.prefix(leadLen))
            let trail = String(part.content.suffix(trailLen))
            let body = String(part.content.dropFirst(leadLen).dropLast(trailLen))
            if allBold, body.hasPrefix("**"), body.hasSuffix("**"), body.utf16.count > 4 {
                return lead + String(body.dropFirst(2).dropLast(2)) + trail + part.ending
            }
            return lead + "**" + body + "**" + trail + part.ending
        }.joined()
        return TextEditResult(
            range: selection,
            replacement: rebuilt,
            selection: NSRange(location: selection.location, length: rebuilt.utf16.count)
        )
    }

    static func applyColor(_ hex: String?, in text: String, selection: NSRange) -> TextEditResult? {
        let ns = text as NSString
        guard selection.length > 0, selection.location >= 0, NSMaxRange(selection) <= ns.length else { return nil }
        let selected = ns.substring(with: selection)
        guard !selected.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }

        let normalizedHex: String?
        if let hex {
            guard let parsed = TextFeatures.parseSafeInlineHexColor(hex) else { return nil }
            normalizedHex = parsed.hex
        } else {
            normalizedHex = nil
        }

        // Case 1: selection sits immediately inside `<span style="color:#...">...</span>`.
        let beforeLimit = min(selection.location, 80)
        let beforeSlice = ns.substring(with: NSRange(location: selection.location - beforeLimit, length: beforeLimit))
        let afterClose = "</span>"
        if let openMatch = openColorSpanTailRegex.firstMatch(in: beforeSlice, range: NSRange(location: 0, length: (beforeSlice as NSString).length)),
           NSMaxRange(selection) + afterClose.utf16.count <= ns.length,
           ns.substring(with: NSRange(location: NSMaxRange(selection), length: afterClose.utf16.count)).lowercased() == afterClose {
            let openLen = openMatch.range.length
            let outerRange = NSRange(location: selection.location - openLen, length: openLen + selection.length + afterClose.utf16.count)
            if let normalizedHex {
                let openTag = "<span style=\"color:\(normalizedHex)\">"
                let replacement = openTag + selected + afterClose
                return TextEditResult(
                    range: outerRange,
                    replacement: replacement,
                    selection: NSRange(location: outerRange.location + openTag.utf16.count, length: selected.utf16.count)
                )
            } else {
                return TextEditResult(
                    range: outerRange,
                    replacement: selected,
                    selection: NSRange(location: outerRange.location, length: selected.utf16.count)
                )
            }
        }

        // Case 2: selection itself is a complete `<span style="color:#...">...</span>`.
        let selNS = selected as NSString
        if let fullMatch = fullColorSpanRegex.firstMatch(in: selected, range: NSRange(location: 0, length: selNS.length)) {
            let inner = selNS.substring(with: fullMatch.range(at: 3))
            if let normalizedHex {
                let openTag = "<span style=\"color:\(normalizedHex)\">"
                let replacement = openTag + inner + afterClose
                return TextEditResult(
                    range: selection,
                    replacement: replacement,
                    selection: NSRange(location: selection.location + openTag.utf16.count, length: inner.utf16.count)
                )
            } else {
                return TextEditResult(
                    range: selection,
                    replacement: inner,
                    selection: NSRange(location: selection.location, length: inner.utf16.count)
                )
            }
        }

        // Case 3: clear color inside selection.
        guard let normalizedHex else {
            let stripped = stripColorSpans(in: selected)
            guard stripped != selected else { return nil }
            return TextEditResult(
                range: selection,
                replacement: stripped,
                selection: NSRange(location: selection.location, length: stripped.utf16.count)
            )
        }

        // Case 4: single-line wrap (strip nested color spans inside selection first to avoid stacking).
        if !selected.contains("\n") && !selected.contains("\r") {
            let cleanInner = stripColorSpans(in: selected)
            let openTag = "<span style=\"color:\(normalizedHex)\">"
            let replacement = openTag + cleanInner + afterClose
            return TextEditResult(
                range: selection,
                replacement: replacement,
                selection: NSRange(location: selection.location + openTag.utf16.count, length: cleanInner.utf16.count)
            )
        }

        // Case 5: multi-line wrap per non-blank line.
        let openTag = "<span style=\"color:\(normalizedHex)\">"
        let rebuilt = splitLinesPreservingEndings(selected).map { part -> String in
            let trimmed = part.content.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { return part.content + part.ending }
            let leadLen = part.content.prefix(while: { $0 == " " || $0 == "\t" }).count
            let trailLen = part.content.reversed().prefix(while: { $0 == " " || $0 == "\t" }).count
            let lead = String(part.content.prefix(leadLen))
            let trail = String(part.content.suffix(trailLen))
            let body = stripColorSpans(in: String(part.content.dropFirst(leadLen).dropLast(trailLen)))
            return lead + openTag + body + afterClose + trail + part.ending
        }.joined()
        return TextEditResult(
            range: selection,
            replacement: rebuilt,
            selection: NSRange(location: selection.location, length: rebuilt.utf16.count)
        )
    }

    private static func stripColorSpans(in input: String) -> String {
        var current = input
        for _ in 0..<4 {
            let ns = current as NSString
            let matches = anyColorSpanRegex.matches(in: current, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { break }
            let mutable = NSMutableString(string: current)
            for match in matches.reversed() {
                let inner = ns.substring(with: match.range(at: 1))
                mutable.replaceCharacters(in: match.range, with: inner)
            }
            current = mutable as String
        }
        return current
    }

    private struct LinePart {
        let content: String
        let ending: String
    }

    private static func splitLinesPreservingEndings(_ text: String) -> [LinePart] {
        let ns = text as NSString
        var parts: [LinePart] = []
        var offset = 0
        while offset < ns.length {
            var lineStart = 0, lineEnd = 0, contentEnd = 0
            ns.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentEnd, for: NSRange(location: offset, length: 0))
            let content = ns.substring(with: NSRange(location: lineStart, length: contentEnd - lineStart))
            let ending = ns.substring(with: NSRange(location: contentEnd, length: lineEnd - contentEnd))
            parts.append(LinePart(content: content, ending: ending))
            offset = lineEnd
        }
        return parts
    }
}
