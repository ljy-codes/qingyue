import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

enum TextFormattingError: LocalizedError {
    case invalid(String)
    var errorDescription: String? { if case .invalid(let message) = self { return message }; return nil }
}

/// Source-preserving formatting with explicit rules and complete, bounded results.
enum TextFormatting {
    static func headingEdit(_ text: String, selection: NSRange, action: MarkdownListAction, width: Int) -> TextEditResult? {
        let source = text as NSString
        guard selection.length == 0, selection.location <= source.length, source.length <= maximumLength else { return nil }
        var start = 0, end = 0
        source.getLineStart(&start, end: nil, contentsEnd: &end, for: selection)
        let range = NSRange(location: start, length: end - start)
        let line = source.substring(with: range)
        guard let h = PlainHeading.parse(line) else { return nil }
        let lines = text.components(separatedBy: "\n")
        let index = source.substring(to: start).reduce(0) { $0 + ($1 == "\n" ? 1 : 0) }
        let headings = PlainHeading.scan(lines)
        guard headings[index] != nil || (h.level == 1 && (!h.title.isEmpty || line.hasSuffix("  "))) else { return nil }
        var parts = h.parts
        let value: String
        switch action {
        case .newline:
            guard selection.location == end, parts.last! < 999 else { return nil }
            parts[parts.count - 1] += 1
            value = h.title.isEmpty && line.hasSuffix("  ") ? "" : line + "\n" + String(repeating: " ", count: width * (h.level - 1)) + parts.map(String.init).joined(separator: ".") + "  "
        case .indent, .outdent:
            let depth = h.level + (action == .indent ? 1 : -1)
            guard (1...6).contains(depth), let previous = headings.keys.filter({ $0 < index }).max(), let p = headings[previous], p.level >= depth - 1 else { return nil }
            parts = Array(p.parts.prefix(depth - 1)) + [p.level >= depth ? p.parts[depth - 1] + 1 : 1]
            value = PlainHeading(parts: parts, title: h.title).formatted(width: width) + (h.title.isEmpty ? "  " : "")
        case .toggleTask: return nil
        }
        return TextEditResult(range: range, replacement: value, selection: NSRange(location: start + value.utf16.count, length: 0))
    }
    static let maximumLength = 500_000
    struct Options: Equatable {
        var trimTrailingWhitespace = true
        var collapseBlankLines = true
        var expandLeadingTabs = true
        var indentParagraphs = false
        var joinWrappedLines = false
        var indentWidth = 2
        var compactArrays = false
        var appendFinalNewline = false
        var outline = true
        var outlineWidth = 2
        var headingGap = true
        var renumber = false
        var continueNumbers = true
    }
    struct Edit { let range: NSRange; let replacement: String }
    struct Skip { let range: NSRange; let reason: String }
    struct Analysis {
        let text: String
        let edits: [Edit]
        let skipped: [Skip]
        var changedCount: Int { edits.count }
    }
    static func format(_ text: String, kind: String, options: Options = Options()) throws -> String {
        try analyze(text, kind: kind, options: options).text
    }
    static func analyze(_ text: String, kind: String, options: Options = Options(),
                        cancelled: @escaping () -> Bool = { false }) throws -> Analysis {
        try check(cancelled)
        guard text.utf16.count <= maximumLength else { throw TextFormattingError.invalid("超过当前全文处理上限（500,000 个文本单元）。") }
        let source = normalizeNewlines(text)
        var output: String
        var skipped: [Skip] = []
        switch kind.lowercased() {
        case "json", "jsonc":
            let parser = try JSONTokenParser(source, allowComments: kind.lowercased() == "jsonc", cancelled: cancelled)
            output = try parser.formatted(indentWidth: options.indentWidth, compactArrays: options.compactArrays,
                                          appendFinalNewline: options.appendFinalNewline, preserveFinalNewline: true)
        case "plain", "txt": output = try formatPlain(source, options: options, cancelled: cancelled)
        case "markdown", "md":
            let result = try formatMarkdown(source, cancelled: cancelled)
            output = result.0; skipped = result.1
        case "xml":
            let result = try XMLSafeFormatter.analyze(source, cancelled: cancelled)
            output = result.0; skipped = result.1
        default:
            var lines: [String] = []
            for line in source.components(separatedBy: "\n") { try check(cancelled); lines.append(trimTrailingWhitespace(line)) }
            output = lines.joined(separator: "\n")
        }
        try check(cancelled)
        if (options.appendFinalNewline || source.hasSuffix("\n")) && !output.hasSuffix("\n") { output += "\n" }
        guard output.utf16.count <= 4_000_000 else { throw TextFormattingError.invalid("格式化输出过大，请缩小内容。") }
        return Analysis(text: output, edits: try changes(from: text, to: output, cancelled: cancelled), skipped: skipped)
    }
    static func normalizeWhitespace(_ text: String) -> String {
        normalizeNewlines(text).components(separatedBy: "\n").map(trimTrailingWhitespace).joined(separator: "\n")
    }
    private static func check(_ cancelled: () -> Bool) throws { if cancelled() { throw CancellationError() } }
    private static func normalizeNewlines(_ text: String) -> String { text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
    private static func trimTrailingWhitespace(_ text: String) -> String {
        var result = text
        while result.last == " " || result.last == "\t" { result.removeLast() }
        return result
    }
    private static func formatPlain(_ text: String, options: Options, cancelled: () -> Bool) throws -> String {
        var lines: [String] = [], previousBlank = false
        for raw in text.components(separatedBy: "\n") {
            try check(cancelled)
            var line = options.trimTrailingWhitespace ? trimTrailingWhitespace(raw) : raw
            let blank = line.trimmingCharacters(in: .whitespaces).isEmpty
            if options.collapseBlankLines && blank && previousBlank { continue }
            previousBlank = blank
            if options.expandLeadingTabs {
                var columns = 0, position = line.startIndex
                while position < line.endIndex && (line[position] == " " || line[position] == "\t") {
                    columns += line[position] == "\t" ? ReaderTabLayout.columns - columns % ReaderTabLayout.columns : 1
                    position = line.index(after: position)
                }
                line = String(repeating: " ", count: columns) + line[position...]
            }
            lines.append(line)
        }
        let headings = PlainHeading.scan(lines)
        var counters: [Int] = [], formatted: [String] = []
        var index = 0, fence: String?
        while index < lines.count {
            try check(cancelled)
            let line = lines[index], body = line.trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("```") || body.hasPrefix("~~~") {
                let marker = String(body.prefix(3))
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
            }
            if options.outline, let h = headings[index] {
                if h.level == 1, options.headingGap, let last = formatted.last, !last.trimmingCharacters(in: .whitespaces).isEmpty { formatted.append("") }
                if counters.count >= h.level {
                    counters = Array(counters.prefix(h.level)); counters[h.level - 1] += 1
                } else {
                    counters += Array(repeating: 1, count: h.level - counters.count)
                }
                formatted.append(h.formatted(width: options.outlineWidth, numbers: options.renumber ? counters : nil))
            } else { formatted.append(line) }
            index += 1
        }
        lines = formatted
        if options.joinWrappedLines {
            var joined: [String] = []
            for line in lines {
                try check(cancelled)
                if let previous = joined.last, joinable(previous), joinable(line),
                   leadingIndent(previous) == leadingIndent(line), !sentenceEnd(previous) {
                    let left = trimTrailingWhitespace(previous)
                    let right = line.trimmingCharacters(in: .whitespaces)
                    let leftChar = left.last!, rightChar = right.first!
                    // Keep explicit hyphens. Latin/digit words require a boundary;
                    // CJK-to-CJK and punctuation boundaries do not add spaces.
                    let space = leftChar != "-" && wordCharacter(leftChar) && wordCharacter(rightChar) ? " " : ""
                    joined[joined.count - 1] = left + space + right
                } else { joined.append(line) }
            }
            lines = joined
        }
        if options.indentParagraphs {
            for index in lines.indices {
                try check(cancelled)
                guard joinable(lines[index]), index == 0 || lines[index - 1].trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                lines[index] = "　　" + lines[index].trimmingCharacters(in: .whitespaces)
            }
        }
        return lines.joined(separator: "\n")
    }
    private static func leadingIndent(_ text: String) -> String { String(text.prefix { $0 == " " || $0 == "\t" || $0 == "　" }) }
    private static func sentenceEnd(_ line: String) -> Bool { ".!?。！？：:；;".contains(line.trimmingCharacters(in: .whitespaces).last ?? "\0") }
    private static func wordCharacter(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { $0.value < 0x2E80 && (CharacterSet.alphanumerics.contains($0) || $0.properties.generalCategory == .nonspacingMark) }
    }
    private static func joinable(_ text: String) -> Bool {
        let body = text.trimmingCharacters(in: .whitespaces)
        guard !body.isEmpty, PlainHeading.parse(body) == nil, !text.contains("\t"), !body.contains("  "), !body.contains("|"),
              !body.hasPrefix("　　"), !body.hasPrefix("#"), !body.hasPrefix(">"),
              body.range(of: #"^(?:第[零〇一二三四五六七八九十百千万0-9]+[章节回部卷篇]|[-+*•●]|[0-9一二三四五六七八九十]+[.)、．]|[（(][0-9一二三四五六七八九十]+[)）]|[=\-_]{3,})"#, options: .regularExpression) == nil else { return false }
        return true
    }

    private struct ListItem { let indent: Int; let contentColumn: Int; let prefix: String; let content: String }
    private static let listPattern = try! NSRegularExpression(pattern: #"^( *)([-+*]|[0-9]{1,9}[.)])([ ]{1,4})(\S.*)$"#)
    private static func listItem(_ line: String) -> ListItem? {
        let ns = line as NSString
        guard let match = listPattern.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let marker = ns.substring(with: match.range(at: 2)), body = ns.substring(with: match.range(at: 4))
        if (marker == "-" || marker == "*"), line.filter({ !$0.isWhitespace }).allSatisfy({ String($0) == marker }) { return nil }
        return ListItem(indent: match.range(at: 1).length, contentColumn: match.range(at: 4).location,
                        prefix: ns.substring(with: match.range(at: 1)) + marker, content: body)
    }
    private static func fenceMarker(_ line: String) -> (Character, Int, Bool)? {
        let prefix = CharacterSet(charactersIn: " \t>-+*.)0123456789")
        let body = line.unicodeScalars.drop { prefix.contains($0) }
        guard let first = body.first, first == "`" || first == "~" else { return nil }
        let count = body.prefix { $0 == first }.count
        guard count >= 3 else { return nil }
        let rest = body.dropFirst(count)
        if first == "`" && rest.contains("`") { return nil }
        return (Character(String(first)), count, rest.allSatisfy { CharacterSet.whitespaces.contains($0) })
    }
    private static func formatMarkdown(_ text: String, cancelled: () -> Bool) throws -> (String, [Skip]) {
        let lines = text.components(separatedBy: "\n")
        var starts: [Int] = [], offset = 0
        for line in lines { starts.append(offset); offset += line.utf16.count + 1 }
        var protected = [String?](repeating: nil, count: lines.count)
        var items = [ListItem?](repeating: nil, count: lines.count)
        var tableReplacements: [Int: (end: Int, lines: [String])] = [:]
        var parents: [ListItem] = [], fence: (Character, Int)?, mathClose: String?, index = 0
        if lines.first?.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\u{FEFF}", with: "") == "---" {
            let end = lines.indices.dropFirst().first { ["---", "..."].contains(lines[$0].trimmingCharacters(in: .whitespaces)) } ?? lines.count - 1
            for i in 0...end { protected[i] = "frontmatter 保持原样" }; index = end + 1
        }
        while index < lines.count {
            try check(cancelled)
            let line = lines[index], trimmed = line.trimmingCharacters(in: .whitespaces)
            if let closing = mathClose {
                protected[index] = "数学扩展围栏保持原样"
                if trimmed == closing { mathClose = nil }
                index += 1; continue
            }
            if let active = fence {
                protected[index] = "代码围栏 / Mermaid 内容保持原样"
                if let marker = fenceMarker(line), marker.0 == active.0, marker.1 >= active.1, marker.2 { fence = nil }
                index += 1; continue
            }
            if let marker = fenceMarker(line) {
                fence = (marker.0, marker.1); protected[index] = "代码围栏 / Mermaid 内容保持原样"; index += 1; continue
            }
            // Only complete line boundaries are recognized. Content inside a
            // math extension is literal, including Markdown-looking source.
            let inlineMath = (trimmed.count >= 4 && trimmed.hasPrefix("$$") && trimmed.hasSuffix("$$")) ||
                (trimmed.hasPrefix("\\[") && trimmed.hasSuffix("\\]"))
            if inlineMath || trimmed == "$$" || trimmed == "\\[" {
                protected[index] = "数学扩展围栏保持原样"
                if !inlineMath { mathClose = trimmed == "$$" ? "$$" : "\\]" }
                index += 1; continue
            }
            if (line.prefix(while: { $0 == " " || $0 == "\t" }).count <= 3 || !parents.isEmpty),
               let end = try htmlEnd(lines, start: index, cancelled: cancelled) {
                for i in index...end { protected[i] = "HTML / SVG 源码保持原样" }
                index = end + 1; continue
            }
            if line.contains("|"), index + 1 < lines.count,
               lines[index + 1].contains("---"), lines[index + 1].allSatisfy({ " |:-\t".contains($0) }) {
                var end = index + 2
                while end < lines.count && lines[end].contains("|") && !lines[end].trimmingCharacters(in: .whitespaces).isEmpty { try check(cancelled); end += 1 }
                let tableSource = lines[index..<end].joined(separator: "\n")
                if let table = MarkdownTableEditing.table(in: tableSource, at: 0), table.range.length == tableSource.utf16.count,
                   let formatted = try formatTable(table, source: tableSource, cancelled: cancelled) {
                    tableReplacements[index] = (end, formatted)
                    for i in index..<end { protected[i] = "table" }
                } else { for i in index..<end { protected[i] = "复杂或不规则表格保持原样" } }
                index = end; continue
            }
            let indent = line.prefix { $0 == " " || $0 == "\t" }
            if !trimmed.isEmpty {
                while let parent = parents.last, indent.count <= parent.indent { parents.removeLast() }
                // A marker four columns beyond its parent's content is an
                // indented code block, even when its literal text looks like a list.
                let nestedItem = parents.last.map { parent in
                    indent.count >= parent.contentColumn && indent.count < parent.contentColumn + 4
                } == true
                if let item = listItem(line), item.indent <= 3 || nestedItem {
                    items[index] = item; parents.append(item)
                } else if indent.count >= 4 || indent.contains("\t") {
                    // The item prefix remains unchanged when continuation blocks exist.
                    protected[index] = "缩进代码或列表续段保持原样"
                } else if trimmed.hasPrefix(">") { protected[index] = "引用块保持原样"; parents.removeAll() }
                else { parents.removeAll() }
            }
            if trimmed.hasPrefix("[^"), trimmed.contains("]:") { protected[index] = "脚注定义保持原样" }
            else if line.contains("]:") { protected[index] = "引用链接定义保持原样" }
            if !trimmed.isEmpty && (trimmed.allSatisfy({ $0 == "=" }) || trimmed.allSatisfy({ $0 == "-" })) {
                protected[index] = "Setext 标题或分隔线保持原样"
                if index > 0 { protected[index - 1] = "Setext 标题或分隔线保持原样" }
            }
            index += 1
        }
        var output: [String] = [], skips: [Skip] = []; index = 0
        let heading = try! NSRegularExpression(pattern: #"^( {0,3}#{1,6})[ \t]+(\S.*)$"#)
        while index < lines.count {
            try check(cancelled)
            if let table = tableReplacements[index] { output.append(contentsOf: table.lines); index = table.end; continue }
            if let reason = protected[index] {
                let begin = index
                while index < lines.count && protected[index] == reason { output.append(lines[index]); index += 1 }
                skips.append(Skip(range: NSRange(location: starts[begin], length: starts[index - 1] + lines[index - 1].utf16.count - starts[begin]), reason: reason))
                continue
            }
            if lines[index].isEmpty {
                var end = index + 1
                while end < lines.count && lines[end].isEmpty { end += 1 }
                let safe = index > 0 && end < lines.count && protected[index - 1] == nil && protected[end] == nil && items[index - 1] == nil
                output.append(contentsOf: Array(repeating: "", count: safe ? 1 : end - index)); index = end; continue
            }
            var line = lines[index]
            if let item = items[index] {
                var next = index + 1
                while next < lines.count && lines[next].trimmingCharacters(in: .whitespaces).isEmpty { next += 1 }
                let hasContinuation = next < lines.count && lines[next].prefix(while: { $0 == " " || $0 == "\t" }).count > item.indent
                if !hasContinuation {
                    var body = item.content
                    if let match = body.range(of: #"^\[[ xX]\][ \t]+(?=\S)"#, options: .regularExpression) {
                        body = String(body[..<match.lowerBound]) + String(body[match].prefix(3)) + " " + body[match.upperBound...]
                    }
                    line = item.prefix + " " + body
                }
            } else {
                let ns = line as NSString
                if let match = heading.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                    line = ns.substring(with: match.range(at: 1)) + " " + ns.substring(with: match.range(at: 2))
                }
            }
            output.append(line); index += 1
        }
        return (output.joined(separator: "\n"), skips)
    }

    /// Finds the end of an HTML root without treating quoted attributes, comments
    /// or CDATA as tags. Unknown/unclosed roots are conservatively retained.
    private static func htmlEnd(_ lines: [String], start: Int, cancelled: () -> Bool) throws -> Int? {
        let body = lines[start].trimmingCharacters(in: .whitespaces)
        let special: (String, String)? = body.hasPrefix("<!--") ? ("<!--", "-->") : body.hasPrefix("<![CDATA[") ? ("<![CDATA[", "]]>") : body.hasPrefix("<?") ? ("<?", "?>") : nil
        if let special = special {
            for i in start..<lines.count { try check(cancelled); if lines[i].contains(special.1) { return i } }; return lines.count - 1
        }
        guard let rootRange = body.range(of: #"^</?[A-Za-z][A-Za-z0-9:-]*(?=[\s/>])"#, options: .regularExpression) else { return nil }
        let opening = String(body[rootRange]), root = opening.trimmingCharacters(in: CharacterSet(charactersIn: "</")).lowercased()
        if root.hasSuffix(":") { return nil }
        if opening.hasPrefix("</") || ["area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr"].contains(root) { return start }
        var tag = "", quote: Character?, comment: String?, depth = 0, inTag = false
        for i in start..<lines.count {
            try check(cancelled)
            for character in lines[i] + "\n" {
                if let ending = comment {
                    tag.append(character)
                    if tag.hasSuffix(ending) { comment = nil; inTag = false; tag = "" }
                    continue
                }
                if !inTag { if character == "<" { inTag = true; tag = "<" }; continue }
                tag.append(character)
                if let active = quote { if character == active { quote = nil }; continue }
                if tag == "<!--" { comment = "-->"; continue }
                if tag == "<![CDATA[" { comment = "]]>"; continue }
                if character == "\"" || character == "'" { quote = character; continue }
                if character != ">" { continue }
                let lower = tag.lowercased()
                if lower.range(of: "^<" + root + #"(?=[\s/>])"#, options: .regularExpression) != nil {
                    if !lower.hasSuffix("/>") { depth += 1 }
                } else if lower.range(of: "^</" + root + #"\s*>$"#, options: .regularExpression) != nil { depth -= 1 }
                inTag = false; tag = ""
                if depth == 0 { return i }
            }
        }
        return lines.count - 1
    }
    private static func formatTable(_ table: MarkdownTableModel, source: String, cancelled: () -> Bool, align: Bool = false) throws -> [String]? {
        var widths = Array(repeating: 3, count: table.columnCount)
        for row in table.rows { for (column, cell) in row.enumerated() {
            try check(cancelled)
            guard let width = displayWidth(cell.text) else { return nil }
            widths[column] = max(widths[column], width)
        } }
        let originals = source.components(separatedBy: "\n")
        let indent = String(originals[0].prefix { $0 == " " })
        let delimiters = originals[1].trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "|")).components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
        guard delimiters.count == widths.count, widths.reduce(0,+) <= 240 else { return nil }
        for column in widths.indices { widths[column] = max(widths[column], 3 + (delimiters[column].hasPrefix(":") ? 1 : 0) + (delimiters[column].hasSuffix(":") ? 1 : 0)) }
        var output: [String] = []
        for (index, row) in table.rows.enumerated() {
            try check(cancelled)
            let cells = row.enumerated().map { column, cell -> String in
                let padding = max(0, widths[column] - (displayWidth(cell.text) ?? 0))
                let left = !align || cell.alignment == .left ? 0 : cell.alignment == .right ? padding : padding / 2
                return String(repeating: " ", count: left) + cell.text + String(repeating: " ", count: padding - left)
            }
            output.append(indent + "| " + cells.joined(separator: " | ") + " |")
            if index == 0 {
                let rules = widths.enumerated().map { column, width -> String in
                    let leading = delimiters[column].hasPrefix(":"), trailing = delimiters[column].hasSuffix(":")
                    return (leading ? ":" : "") + String(repeating: "-", count: width - (leading ? 1 : 0) - (trailing ? 1 : 0)) + (trailing ? ":" : "")
                }
                output.append(indent + "| " + rules.joined(separator: " | ") + " |")
            }
        }
        return output
    }
    private static func displayWidth(_ text: String) -> Int? {
        var width = 0
        for character in text {
            let scalars = Array(character.unicodeScalars)
            if scalars.contains(where: { $0.value < 32 || $0.value == 127 }) { return nil }
            let emoji = scalars.contains { $0.properties.isEmojiPresentation || $0.value == 0xFE0F }
            let wide = scalars.contains { (0x1100...0x115F).contains($0.value) || (0x2E80...0xA4CF).contains($0.value) || (0xAC00...0xD7A3).contains($0.value) || (0xF900...0xFAFF).contains($0.value) || (0xFE10...0xFE6F).contains($0.value) || (0xFF01...0xFF60).contains($0.value) || (0xFFE0...0xFFE6).contains($0.value) || (0x20000...0x3FFFD).contains($0.value) }
            width += emoji || wide ? 2 : 1
        }
        return width
    }

    /// Greedy line synchronization has a fixed look-ahead/work budget. A broad
    /// rewrite falls back to one exact edit; no output is truncated for preview.
    private static func changes(from original: String, to formatted: String, cancelled: () -> Bool) throws -> [Edit] {
        if original.utf8.elementsEqual(formatted.utf8) { return [] }
        let before = original.components(separatedBy: "\n"), after = formatted.components(separatedBy: "\n")
        if before.count + after.count > 100_000 { return [minimalEdit(original, formatted, offset: 0)] }
        var starts = [0], cursor = 0
        for line in before { cursor += line.utf16.count + 1; starts.append(cursor) }
        func block(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> Edit {
            let start = min(starts[a], original.utf16.count), end = min(starts[b], original.utf16.count)
            var replacement = after[c..<d].joined(separator: "\n")
            if d > c && d < after.count { replacement += "\n" }
            let value = (original as NSString).substring(with: NSRange(location: start, length: end - start))
            return minimalEdit(value, replacement, offset: start)
        }
        var a = 0, c = 0, edits: [Edit] = [], work = 0
        while a < before.count || c < after.count {
            try check(cancelled)
            if a < before.count && c < after.count && before[a] == after[c] { a += 1; c += 1; continue }
            let beginA = a, beginC = c
            var sync: (Int, Int)?
            for distance in 1...32 {
                for deltaA in 0...distance {
                    let deltaC = distance - deltaA; work += 1
                    if work > 100_000 { return [minimalEdit(original, formatted, offset: 0)] }
                    if a + deltaA < before.count && c + deltaC < after.count && before[a + deltaA] == after[c + deltaC] { sync = (a + deltaA, c + deltaC); break }
                }
                if sync != nil { break }
            }
            if let sync = sync { a = sync.0; c = sync.1 }
            else { a = before.count; c = after.count }
            let edit = block(beginA, a, beginC, c)
            if edit.range.length > 0 || !edit.replacement.isEmpty { edits.append(edit) }
        }
        // Newline-only EOF cases require a character-level edit rather than an
        // empty split-line insertion. Reconstruct as a final correctness guard.
        let reconstructed = NSMutableString(string: original)
        for edit in edits.reversed() { reconstructed.replaceCharacters(in: edit.range, with: edit.replacement) }
        return (reconstructed as String).utf8.elementsEqual(formatted.utf8) ? edits : [minimalEdit(original, formatted, offset: 0)]
    }
    private static func minimalEdit(_ original: String, _ replacement: String, offset: Int) -> Edit {
        let left = original as NSString, right = replacement as NSString
        var prefix = 0, suffix = 0
        while prefix < min(left.length, right.length) && left.character(at: prefix) == right.character(at: prefix) { prefix += 1 }
        func boundary(_ value: NSString, _ offset: Int) -> Bool {
            guard offset > 0 && offset < value.length else { return true }
            let before = value.character(at: offset - 1), after = value.character(at: offset)
            return !((0xD800...0xDBFF).contains(before) && (0xDC00...0xDFFF).contains(after)) && !(before == 13 && after == 10)
        }
        while prefix > 0 && (!boundary(left, prefix) || !boundary(right, prefix)) { prefix -= 1 }
        while suffix < min(left.length, right.length) - prefix && left.character(at: left.length - 1 - suffix) == right.character(at: right.length - 1 - suffix) { suffix += 1 }
        while suffix > 0 && (!boundary(left, left.length - suffix) || !boundary(right, right.length - suffix)) { suffix -= 1 }
        return Edit(range: NSRange(location: offset + prefix, length: left.length - prefix - suffix),
                    replacement: right.substring(with: NSRange(location: prefix, length: right.length - prefix - suffix)))
    }
}

private enum XMLSafeFormatter {
    private indirect enum Node {
        case element(open: String, close: String, children: [Node], preserve: Bool)
        case text(String)
        case raw(String)
        var original: String {
            switch self { case .element(let open, let close, let children, _): return open + children.map { $0.original }.joined() + close
            case .text(let text), .raw(let text): return text }
        }
    }
    private final class ParserDelegate: NSObject, XMLParserDelegate {
        var failure: Error?
        func parser(_ parser: XMLParser, parseErrorOccurred parseError: Error) { failure = parseError }
        func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { Data() }
    }
    private struct Token { let raw: String; let type: Int } // 0 text, 1 open, 2 close, 3 raw/self-closing

    static func analyze(_ source: String, cancelled: () -> Bool = { false }) throws -> (String, [TextFormatting.Skip]) {
        if cancelled() { throw CancellationError() }
        guard source.range(of: #"<!\s*(?:DOCTYPE|ENTITY)\b"#, options: [.regularExpression, .caseInsensitive]) == nil else { throw TextFormattingError.invalid("XML 格式化不接受 DTD 或实体声明。") }
        let delegate = ParserDelegate(), parser = XMLParser(data: Data(source.utf8))
        parser.shouldResolveExternalEntities = false; parser.externalEntityResolvingPolicy = .never; parser.delegate = delegate
        guard parser.parse() else { throw TextFormattingError.invalid("XML 语法无效：\(delegate.failure?.localizedDescription ?? parser.parserError?.localizedDescription ?? "无法解析")") }
        if cancelled() { throw CancellationError() }
        let tokens = try tokenize(source, cancelled: cancelled)
        var position = 0
        func node(_ depth: Int) throws -> Node {
            if cancelled() { throw CancellationError() }
            guard depth <= 128, position < tokens.count else { throw TextFormattingError.invalid("XML 嵌套超过 128 层。") }
            let token = tokens[position]; position += 1
            if token.type == 0 { return .text(token.raw) }
            if token.type != 1 { return .raw(token.raw) }
            var children: [Node] = []
            while position < tokens.count && tokens[position].type != 2 { children.append(try node(depth + 1)) }
            guard position < tokens.count else { throw TextFormattingError.invalid("XML 标签没有闭合。") }
            let close = tokens[position].raw; position += 1
            let preserve = token.raw.range(of: #"\bxml:space\s*=\s*["']preserve["']"#, options: .regularExpression) != nil
            return .element(open: token.raw, close: close, children: children, preserve: preserve)
        }
        var skipped: [TextFormatting.Skip] = []
        func render(_ value: Node, _ depth: Int, _ sourceOffset: Int) throws -> String {
            if cancelled() { throw CancellationError() }
            guard case .element(let open, let close, let children, let preserve) = value else { return value.original }
            func retain(_ reason: String) -> String {
                let original = value.original
                skipped.append(TextFormatting.Skip(range: NSRange(location: sourceOffset, length: original.utf16.count), reason: reason))
                return original
            }
            if preserve { return retain("XML xml:space 子树保持原样") }
            let hasMarkup = children.contains { if case .text = $0 { return false }; return true }
            let hasCDATA = children.contains { if case .raw(let raw) = $0 { return raw.hasPrefix("<![CDATA[") }; return false }
            if hasCDATA { return retain("XML CDATA 所在子树保持原样") }
            let significantText = children.contains { child in
                if case .text(let text) = child { return !text.isEmpty && (!text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !text.contains("\n")) }
                return false
            }
            if hasMarkup && significantText { return retain("XML 混合正文与有意义空白保持原样") }
            if !hasMarkup { return value.original }
            var rendered: [String] = [], childOffset = sourceOffset + open.utf16.count
            for child in children {
                if cancelled() { throw CancellationError() }
                if case .text = child { childOffset += child.original.utf16.count; continue }
                rendered.append("\n" + String(repeating: " ", count: (depth + 1) * 2) + (try render(child, depth + 1, childOffset)))
                childOffset += child.original.utf16.count
            }
            return open + rendered.joined() + "\n" + String(repeating: " ", count: depth * 2) + close
        }
        var roots: [Node] = []
        while position < tokens.count { roots.append(try node(0)) }
        var chunks: [String] = [], rootOffset = 0
        for root in roots {
            chunks.append(try render(root, 0, rootOffset)); rootOffset += root.original.utf16.count
        }
        let output = chunks.joined()
        guard output.utf16.count <= 4_000_000 else { throw TextFormattingError.invalid("XML 格式化输出过大。") }
        return (output, skipped)
    }

    private static func tokenize(_ text: String, cancelled: () -> Bool) throws -> [Token] {
        let ns = text as NSString, units = Array(text.utf16)
        var output: [Token] = [], i = 0
        while i < units.count {
            if cancelled() { throw CancellationError() }
            let start = i
            if units[i] != 60 {
                while i < units.count && units[i] != 60 { if i % 512 == 0 && cancelled() { throw CancellationError() }; i += 1 }
                output.append(Token(raw: ns.substring(with: NSRange(location: start, length: i - start)), type: 0)); continue
            }
            let suffix = ns.substring(with: NSRange(location: i, length: min(9, ns.length - i)))
            let marker: String? = suffix.hasPrefix("<!--") ? "-->" : (suffix.hasPrefix("<![CDATA[") ? "]]>" : (suffix.hasPrefix("<?") ? "?>" : nil))
            if let marker = marker {
                let end = ns.range(of: marker, range: NSRange(location: i + 2, length: ns.length - i - 2))
                guard end.location != NSNotFound else { throw TextFormattingError.invalid("XML 标记未闭合。") }
                i = NSMaxRange(end); output.append(Token(raw: ns.substring(with: NSRange(location: start, length: i - start)), type: 3)); continue
            }
            var quote: UInt16 = 0
            i += 1
            while i < units.count {
                if i % 512 == 0 && cancelled() { throw CancellationError() }
                let c = units[i]; i += 1
                if quote != 0 { if c == quote { quote = 0 }; continue }
                if c == 34 || c == 39 { quote = c; continue }
                if c == 62 { break }
            }
            let raw = ns.substring(with: NSRange(location: start, length: i - start))
            let type = raw.hasPrefix("</") ? 2 : (raw.hasSuffix("/>") || raw.hasPrefix("<!") ? 3 : 1)
            output.append(Token(raw: raw, type: type))
        }
        return output
    }
}
