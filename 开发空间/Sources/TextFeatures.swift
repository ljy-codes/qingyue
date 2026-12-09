import AppKit
import Foundation

/// Display literal tabs on a two-space grid without rewriting source bytes.
/// Kept with the shared text renderer so standalone editor/rendering tools use
/// the same geometry without depending on application windows.
enum ReaderTabLayout {
    static let columns = 2

    static func paragraphStyle(font: NSFont, copying base: NSParagraphStyle = .default) -> NSMutableParagraphStyle {
        let style = base.mutableCopy() as! NSMutableParagraphStyle
        style.tabStops = []
        style.defaultTabInterval = max(1, (" " as NSString).size(withAttributes: [.font: font]).width * CGFloat(columns))
        return style
    }
}

/// Local SVG diagrams are parsed into an allowlisted tree and serialized again
/// before AppKit decodes them. No browser, CSS engine, external files or scripts.
private enum MarkdownSVGRenderer {
    struct Result { let image: NSImage; let title: String; let pixels: Int }
    static let maximumPixels = 4_000_000
    private static let names: [String: String] = [
        "viewbox": "viewBox", "markerwidth": "markerWidth", "markerheight": "markerHeight",
        "refx": "refX", "refy": "refY", "markerunits": "markerUnits", "preserveaspectratio": "preserveAspectRatio"
    ]
    private static let elements: Set<String> = ["svg", "title", "desc", "defs", "marker", "g", "path", "rect", "circle", "ellipse", "line", "polyline", "polygon", "text", "tspan"]
    private static let attributes: Set<String> = [
        "width", "height", "viewbox", "preserveaspectratio", "role", "aria-labelledby", "id", "class",
        "x", "y", "dx", "dy", "cx", "cy", "r", "rx", "ry", "x1", "x2", "y1", "y2", "d", "points",
        "fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "fill-rule", "opacity",
        "fill-opacity", "stroke-opacity", "text-anchor", "transform", "marker-start", "marker-mid",
        "marker-end", "orient", "refx", "refy", "markerwidth", "markerheight", "markerunits",
        "font-size", "font-family", "font-weight", "font-style", "dominant-baseline"
    ]
    private static let presentation: Set<String> = ["fill", "stroke", "stroke-width", "stroke-linecap", "stroke-linejoin", "fill-rule", "opacity", "fill-opacity", "stroke-opacity", "text-anchor", "font-size", "font-family", "font-weight", "font-style", "dominant-baseline"]

    static func render(_ source: String, remainingPixels: Int) -> Result? {
        guard source.utf8.count <= 256_000,
              source.range(of: #"(?is)<!|<\?"#, options: .regularExpression) == nil else { return nil }
        let delegate = SafeTree()
        let parser = XMLParser(data: Data(source.utf8))
        parser.shouldResolveExternalEntities = false; parser.delegate = delegate
        guard parser.parse(), !delegate.rejected, let root = delegate.root else { return nil }
        let viewBox = root.attrs["viewBox"]?.split { $0.isWhitespace || $0 == "," }.compactMap { Double($0) }
        if let box = viewBox, box.count != 4 || !box.allSatisfy({ $0.isFinite && abs($0) <= 100_000 }) { return nil }
        func dimension(_ name: String, fallback: Double?) -> Double? {
            guard let raw = root.attrs[name] else { return fallback }
            return Double(raw.hasSuffix("px") ? String(raw.dropLast(2)) : raw)
        }
        guard let w = dimension("width", fallback: viewBox?[2]), let h = dimension("height", fallback: viewBox?[3]),
              w.isFinite, h.isFinite, w > 0, h > 0, w <= 4096, h <= 4096,
              viewBox == nil || (viewBox![2] > 0 && viewBox![3] > 0) else { return nil }
        let scale = min(2, 4096 / max(w, h))
        let pw = Int(ceil(w * scale)), ph = Int(ceil(h * scale))
        let pixels = pw * ph
        guard pixels <= maximumPixels, pixels <= remainingPixels else { return nil }
        root.attrs["width"] = String(w); root.attrs["height"] = String(h)
        root.attrs["xmlns"] = "http://www.w3.org/2000/svg"
        root.attrs["font-family"] = root.attrs["font-family"] ?? "PingFang SC, sans-serif"
        root.attrs["font-size"] = root.attrs["font-size"] ?? "16"
        root.attrs["fill"] = root.attrs["fill"] ?? "#1e293b"
        guard let vector = NSImage(data: Data(root.xml.utf8)),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        NSColor.white.setFill(); NSRect(x: 0, y: 0, width: CGFloat(pw), height: CGFloat(ph)).fill()
        vector.draw(in: NSRect(x: 0, y: 0, width: CGFloat(pw), height: CGFloat(ph)), from: .zero, operation: .sourceOver, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: NSSize(width: w, height: h)); image.addRepresentation(bitmap)
        return Result(image: image, title: delegate.title.isEmpty ? "SVG 流程图" : delegate.title, pixels: pixels)
    }

    private static func escaped(_ value: String) -> String {
        value.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;")
    }
    private final class Node {
        let name: String
        var attrs: [String: String]
        var contents = "", plainText = ""
        init(_ name: String, _ attrs: [String: String]) { self.name = name; self.attrs = attrs }
        var xml: String {
            let values = attrs.keys.sorted().map { " \($0)=\"\(escaped(attrs[$0]!))\"" }.joined()
            return "<\(name)\(values)>\(contents)</\(name)>"
        }
    }
    private final class SafeTree: NSObject, XMLParserDelegate {
        var root: Node?, rejected = false, title = ""
        private var stack: [Node] = [], count = 0
        private var ids = Set<String>()
        private var markers: [String: Node] = [:]
        private func reject(_ parser: XMLParser) { rejected = true; parser.abortParsing() }
        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes input: [String: String]) {
            let name = elementName.lowercased(); count += 1
            guard elements.contains(name), count <= 2000, stack.count < 32,
                  (root == nil && name == "svg") || (root != nil && !stack.isEmpty && name != "svg") else { reject(parser); return }
            var output: [String: String] = [:]
            func set(_ key: String, _ value: String) -> Bool {
                guard attributes.contains(key), value.utf8.count <= 32_000,
                      value.range(of: #"^[a-zA-Z0-9_#.,%+()' /:;=\-\s]*$"#, options: .regularExpression) != nil else { return false }
                if ["marker-end", "marker-mid", "marker-start"].contains(key) {
                    guard value.range(of: #"^url\(#[A-Za-z_][A-Za-z0-9_.-]*\)$"#, options: .regularExpression) != nil || value == "none" else { return false }
                } else if value.lowercased().contains("url") || value.contains(":") || value.contains(";") || value.contains("=") { return false }
                let numeric: Set<String> = ["width", "height", "viewbox", "x", "y", "dx", "dy", "cx", "cy", "r", "rx", "ry", "x1", "x2", "y1", "y2", "d", "points", "transform", "stroke-width", "font-size", "refx", "refy", "markerwidth", "markerheight", "opacity", "fill-opacity", "stroke-opacity"]
                if numeric.contains(key), let regex = try? NSRegularExpression(pattern: #"[-+]?(?:[0-9]*\.)?[0-9]+(?:[eE][-+]?[0-9]+)?"#) {
                    let ns = value as NSString
                    for match in regex.matches(in: value, range: NSRange(location: 0, length: ns.length)) {
                        guard let number = Double(ns.substring(with: match.range)), number.isFinite, abs(number) <= 100_000 else { return false }
                    }
                }
                output[names[key] ?? key] = value
                return true
            }
            for (rawKey, value) in input {
                let key = rawKey.lowercased()
                if key == "xmlns" {
                    guard value == "http://www.w3.org/2000/svg" else { reject(parser); return }; continue
                }
                if key == "style" {
                    for declaration in value.split(separator: ";") {
                        let pieces = declaration.split(separator: ":", maxSplits: 1)
                        guard pieces.count == 2 else { reject(parser); return }
                        let property = pieces[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        guard presentation.contains(property), set(property, pieces[1].trimmingCharacters(in: .whitespacesAndNewlines)) else { reject(parser); return }
                    }
                } else if !set(key, value) { reject(parser); return }
            }
            if let id = output["id"] {
                guard ids.insert(id).inserted else { reject(parser); return }
            }
            // Common documentation diagrams omit the page stylesheet. Supply
            // readable defaults for those semantic classes, without loading CSS.
            let classes = Set((output["class"] ?? "").split(separator: " ").map(String.init))
            if classes.contains("diagram-boundary") || classes.contains("diagram-note") {
                output["fill"] = output["fill"] ?? (classes.contains("diagram-note") ? "#fff5d6" : "#eff6ff")
                output["stroke"] = output["stroke"] ?? "#526b8b"
                output["stroke-width"] = output["stroke-width"] ?? "1.5"
            }
            if classes.contains("diagram-call") { output["fill"] = output["fill"] ?? "none"; output["stroke"] = output["stroke"] ?? "#526b8b"; output["stroke-width"] = output["stroke-width"] ?? "1.6" }
            if classes.contains("diagram-arrow") { output["fill"] = output["fill"] ?? "#526b8b" }
            if name == "text" {
                output["fill"] = output["fill"] ?? "#1e293b"
                output["font-size"] = output["font-size"] ?? stack.reversed().compactMap { $0.attrs["font-size"] }.first ?? "16"
                output["font-family"] = output["font-family"] ?? stack.reversed().compactMap { $0.attrs["font-family"] }.first ?? "PingFang SC"
            }
            let node = Node(name, output)
            if root == nil { root = node }
            stack.append(node)
        }
        func parser(_ parser: XMLParser, foundCharacters string: String) {
            stack.last?.contents += escaped(string)
            stack.last?.plainText += string
            if stack.last?.name == "title" { title += string }
        }
        func parser(_ parser: XMLParser, foundCDATA data: Data) { reject(parser) }
        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            guard let node = stack.popLast() else { reject(parser); return }
            // macOS 13's native SVG decoder ignores text-anchor and markers.
            // Resolve these static constructs into coordinates/plain paths.
            if node.name == "text", let anchor = node.attrs.removeValue(forKey: "text-anchor"),
               ["middle", "end"].contains(anchor), let x = Double(node.attrs["x"] ?? "") {
                let size = CGFloat(Double(node.attrs["font-size"] ?? "16") ?? 16)
                let font = NSFont(name: node.attrs["font-family"] ?? "PingFang SC", size: size) ?? .systemFont(ofSize: size)
                let width = (node.plainText as NSString).size(withAttributes: [.font: font]).width
                node.attrs["x"] = String(x - Double(width) * (anchor == "middle" ? 0.5 : 1))
            }
            if node.name == "marker", let id = node.attrs["id"] { markers[id] = node }
            var extra = ""
            if node.name == "path", let value = node.attrs.removeValue(forKey: "marker-end"),
               let id = value.range(of: #"#[A-Za-z_][A-Za-z0-9_.-]*"#, options: .regularExpression).map({ String(value[$0].dropFirst()) }),
               let marker = markers[id], let end = endpoint(node.attrs["d"] ?? "") {
                let refX = Double(marker.attrs["refX"] ?? "0") ?? 0, refY = Double(marker.attrs["refY"] ?? "0") ?? 0
                let stroke = Double(node.attrs["stroke-width"] ?? "1") ?? 1
                let scale = marker.attrs["markerUnits"] == "userSpaceOnUse" ? 1 : stroke
                let angle = atan2(end.dy, end.dx) * 180 / .pi
                extra = "<g transform=\"translate(\(end.x) \(end.y)) rotate(\(angle)) scale(\(scale)) translate(\(-refX) \(-refY))\">\(marker.contents)</g>"
            }
            stack.last?.contents += node.xml + extra
            stack.last?.plainText += node.plainText
        }

        /// Endpoint/tangent for static M/L/H/V paths, including the documentation
        /// flowcharts. Other SVG paths still render normally without an arrow.
        private func endpoint(_ path: String) -> (x: Double, y: Double, dx: Double, dy: Double)? {
            guard let regex = try? NSRegularExpression(pattern: #"[A-Za-z]|[-+]?(?:[0-9]*\.)?[0-9]+(?:[eE][-+]?[0-9]+)?"#) else { return nil }
            let ns = path as NSString
            let tokens = regex.matches(in: path, range: NSRange(location: 0, length: ns.length)).map { ns.substring(with: $0.range) }
            var i = 0, command = "", x = 0.0, y = 0.0, dx = 0.0, dy = 0.0
            while i < tokens.count {
                if tokens[i].first?.isLetter == true { command = tokens[i]; i += 1 }
                let oldX = x, oldY = y
                switch command {
                case "M", "L", "m", "l":
                    guard i + 1 < tokens.count, let a = Double(tokens[i]), let b = Double(tokens[i+1]) else { return nil }
                    x = command == command.lowercased() ? x + a : a; y = command == command.lowercased() ? y + b : b; i += 2
                    if command == "M" { command = "L" }; if command == "m" { command = "l" }
                case "H", "h":
                    guard i < tokens.count, let a = Double(tokens[i]) else { return nil }; x = command == "h" ? x + a : a; i += 1
                case "V", "v":
                    guard i < tokens.count, let a = Double(tokens[i]) else { return nil }; y = command == "v" ? y + a : a; i += 1
                default: return nil
                }
                dx = x-oldX; dy = y-oldY
            }
            return dx == 0 && dy == 0 ? nil : (x, y, dx, dy)
        }
    }
}

enum TextKind: String, CaseIterable {
    case plain, json, jsonc, yaml, ini, markdown, xml
    case javascript, typescript, python, java, csharp, sql, html, css, go, rust, shell, powershell, toml, csv

    var label: String {
        switch self {
        case .plain: return "纯文本"
        case .json: return "JSON"
        case .jsonc: return "JSONC"
        case .yaml: return "YAML"
        case .ini: return "INI / 配置"
        case .markdown: return "Markdown"
        case .xml: return "XML"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .python: return "Python"
        case .java: return "Java"
        case .csharp: return "C#"
        case .sql: return "SQL"
        case .html: return "HTML"
        case .css: return "CSS"
        case .go: return "Go"
        case .rust: return "Rust"
        case .shell: return "Shell"
        case .powershell: return "PowerShell"
        case .toml: return "TOML"
        case .csv: return "CSV"
        }
    }

    static func detect(url: URL?, text: String) -> TextKind {
        let ext = url?.pathExtension.lowercased() ?? ""
        let name = url?.lastPathComponent.lowercased() ?? ""
        switch ext {
        case "txt", "log": return .plain
        case "csv", "tsv": return .csv
        case "json": return .json
        case "jsonc": return .jsonc
        case "yml", "yaml": return .yaml
        case "md", "markdown", "mdown", "mkd": return .markdown
        case "ini", "conf", "cfg", "properties", "env": return .ini
        case "toml": return .toml
        case "xml", "plist", "svg": return .xml
        case "html", "htm": return .html
        case "js", "mjs", "cjs", "jsx": return .javascript
        case "ts", "tsx": return .typescript
        case "py", "pyw": return .python
        case "java": return .java
        case "cs": return .csharp
        case "sql": return .sql
        case "css", "scss", "less": return .css
        case "go": return .go
        case "rs": return .rust
        case "sh", "bash", "zsh", "fish": return .shell
        case "ps1", "psm1", "psd1": return .powershell
        default: break
        }
        if name == ".env" || name.hasPrefix(".env.") { return .ini }
        let prefix = text.prefix(4096).trimmingCharacters(in: .whitespacesAndNewlines)
        if prefix.hasPrefix("<?xml") || prefix.hasPrefix("<") { return .xml }
        if prefix.hasPrefix("{") || prefix.hasPrefix("[") {
            if prefix.hasPrefix("[") && matches(#"^\[[^\]\r\n]+\][ \t]*(?:\r?\n|$)"#, prefix) { return .ini }
            return .json
        }
        if prefix.hasPrefix("//") || prefix.hasPrefix("/*") { return .jsonc }
        if ext == "config" {
            if matches(#"(?m)^[ \t]*[^#;\s][^=\r\n]*="#, prefix) { return .ini }
            if matches(#"(?m)^[A-Za-z_][A-Za-z0-9_-]*:[ \t]*(?:\r?\n|\S)"#, prefix) { return .yaml }
        }
        return .plain
    }

    private static func matches(_ pattern: String, _ text: String) -> Bool {
        guard let re = try? NSRegularExpression(pattern: pattern) else { return false }
        return re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)) != nil
    }
}

struct EditorPalette {
    let background: NSColor
    let foreground: NSColor
    let muted: NSColor
    let accent: NSColor
    let string: NSColor
    let number: NSColor
    let comment: NSColor
    let key: NSColor
}

enum TextFeatureError: LocalizedError {
    case invalidJSON(String)
    var errorDescription: String? {
        switch self { case .invalidJSON(let message): return message }
    }
}

enum TextFeatures {
    /// Called by the UI after a debounce, only for reasonably sized documents.
    /// Coloring changes attributes only; source characters and the undo history are untouched.
    static func highlight(_ storage: NSTextStorage, kind: TextKind, palette: EditorPalette, font: NSFont) {
        let text = storage.string
        let all = NSRange(location: 0, length: storage.length)
        guard all.length > 0 else { return }
        storage.beginEditing()
        defer { storage.endEditing() }
        storage.addAttributes([.foregroundColor: palette.foreground, .font: font], range: all)
        guard kind != .plain else { return }
        func paint(_ range: NSRange, _ color: NSColor, _ specialFont: NSFont? = nil) {
            guard range.location != NSNotFound, range.location >= 0, NSMaxRange(range) <= all.length else { return }
            storage.addAttribute(.foregroundColor, value: color, range: range)
            if let specialFont = specialFont { storage.addAttribute(.font, value: specialFont, range: range) }
        }
        func regex(_ pattern: String, color: NSColor, capture: Int = 0, specialFont: NSFont? = nil) {
            guard let re = try? NSRegularExpression(pattern: pattern) else { return }
            for match in re.matches(in: text, range: all) {
                if capture < match.numberOfRanges { paint(match.range(at: capture), color, specialFont) }
            }
        }
        switch kind {
        case .json, .jsonc, .yaml, .ini:
            regex(#"(?<![\w.])-?\b(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?\b"#, color: palette.number)
            regex(#"\b(?:true|false|null|True|False|None|yes|no|on|off)\b"#, color: palette.accent)
            if kind == .yaml {
                regex(#"(?m)^[ \t]*(?:-[ \t]+)?([^\s\[\]{},#'\"][^:\r\n]*?)[ \t]*:(?=[ \t]|$)"#, color: palette.key, capture: 1)
            }
            if kind == .ini {
                regex(#"(?m)^[ \t]*([^#;\s][^=\r\n]*?)[ \t]*="#, color: palette.key, capture: 1)
                regex(#"(?m)^[ \t]*\[[^\r\n]*\]"#, color: palette.accent)
            }
            for token in lexicalColors(text, kind: kind) {
                switch token.style {
                case .string: paint(token.range, palette.string)
                case .key: paint(token.range, palette.key)
                case .comment: paint(token.range, palette.comment)
                }
            }
        case .markdown:
            let bold = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
            regex(#"(?m)^ {0,3}#{1,6}[ \t]+.*$"#, color: palette.accent, specialFont: bold)
            regex(#"\*\*[^*\r\n]+\*\*|__[^_\r\n]+__"#, color: palette.foreground, specialFont: bold)
            regex(#"!?\[[^\]\r\n]+\]\([^\)\r\n]+\)"#, color: palette.key)
            regex(#"(?m)^[ \t]*>.*$"#, color: palette.muted)
            regex(#"`[^`\r\n]+`"#, color: palette.string)
            let ns = text as NSString
            var fence: Character?
            var start = 0
            var fenceLength = 0
            for line in lines(text) {
                let trimmed = line.text.trimmingCharacters(in: .whitespaces)
                let marker = fenceMarker(trimmed)
                if fence == nil, let marker = marker {
                    fence = marker.character; fenceLength = marker.count; start = line.range.location
                } else if let marker = marker, marker.character == fence, marker.count >= fenceLength,
                          trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty {
                    paint(NSRange(location: start, length: NSMaxRange(line.range) - start), palette.string)
                    fence = nil
                }
            }
            if fence != nil { paint(NSRange(location: start, length: ns.length - start), palette.string) }
        case .xml:
            regex(#"</?[A-Za-z_:][A-Za-z0-9_:.-]*|/?>"#, color: palette.accent)
            regex(#"\b[A-Za-z_:][A-Za-z0-9_:.-]*(?=[ \t]*=)"#, color: palette.key)
            regex(#"\"[^\"]*\"|'[^']*'"#, color: palette.string)
            regex(#"(?s)<!--.*?(?:-->|$)"#, color: palette.comment)
        default: break
        }
    }

    static func diagnostic(_ text: String, kind: TextKind) -> String? {
        switch kind {
        case .json, .jsonc:
            do {
                let parser = try JSONSourceParser(text, allowComments: kind == .jsonc, allowTrailingComma: kind == .jsonc)
                _ = try parser.run(render: false)
                return nil
            } catch { return error.localizedDescription }
        case .yaml:
            for (index, line) in lines(text).enumerated() {
                let indent = line.text.prefix { $0 == " " || $0 == "\t" }
                if indent.contains("\t") { return "第 \(index + 1) 行：YAML 缩进含 Tab，请使用空格（基础检查）" }
            }
            return nil
        default: return nil
        }
    }

    /// Parses source tokens and emits the original value spellings. It never converts
    /// JSON numbers through Double/NSNumber, so large integers and exponent lexemes survive.
    static func formatJSON(_ text: String) throws -> String {
        try JSONSourceParser(text, allowComments: false, allowTrailingComma: false).run(render: true)
    }

    static func headings(_ text: String) -> [(title: String, range: NSRange)] {
        let sourceLines = lines(text)
        var result: [(String, NSRange)] = []
        var fence: Character?
        var fenceLength = 0
        let metadataEnd = frontmatterEnd(sourceLines)
        var index = 0
        while index < sourceLines.count {
            let line = sourceLines[index]
            let trimmed = line.text.trimmingCharacters(in: .whitespaces)
            defer { index += 1 }
            if let end = metadataEnd, index <= end { continue }
            if let marker = blockFenceMarker(line.text) {
                if fence == nil { fence = marker.character; fenceLength = marker.count }
                else if marker.character == fence && marker.count >= fenceLength && trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
                continue
            }
            if fence != nil { continue }
            if let title = headingTitle(line.text) {
                result.append((title.title, line.range))
            } else if setextLevel(at: index, in: sourceLines) != nil {
                result.append((trimmed, line.range)); index += 1
            }
        }
        return result
    }

    /// A deliberately small native renderer: no HTML evaluation, scripts,
    /// image downloads or WebView. Safe inline SVG is rasterized locally. Basic GFM tables use TextKit's native table blocks.
    static func markdownPreview(_ text: String, palette: EditorPalette, fontSize: CGFloat) -> NSAttributedString {
        let output = NSMutableAttributedString()
        let baseFont = NSFont.systemFont(ofSize: fontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        paragraph.paragraphSpacing = 7
        let base: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: palette.foreground, .paragraphStyle: paragraph]
        let codeFont = NSFont.monospacedSystemFont(ofSize: max(11, fontSize - 1), weight: .regular)
        let sourceLines = lines(text)
        let linkDefinitions = MarkdownLinks.referenceDefinitions(in: text)
        let linkReferences = MarkdownLinks.references(in: text)
        let definitionStarts = Set(linkDefinitions.map { $0.range.location })
        var fence: Character?
        var fenceLength = 0
        let metadataEnd = frontmatterEnd(sourceLines)
        var svgCount = 0, svgPixels = 0
        var index = 0
        while index < sourceLines.count {
            let sourceStart = sourceLines[index].range.location
            let displayStart = output.length
            var blockKind = "paragraph"
            // The renderer deliberately records block ranges rather than
            // pretending that removed Markdown punctuation maps character-wise.
            // `index` points to the first unconsumed line when this scope exits,
            // including early `continue` paths for fences, tables and metadata.
            defer {
                if output.length > displayStart {
                    let sourceEnd = index < sourceLines.count ? sourceLines[index].range.location : (text as NSString).length
                    let sourceRange = NSRange(location: sourceStart, length: max(0, sourceEnd - sourceStart))
                    output.addAttribute(NSAttributedString.Key("qingyue.blockKind"), value: blockKind, range: NSRange(location: displayStart, length: output.length - displayStart))
                    output.addAttribute(NSAttributedString.Key("qingyue.sourceRange"), value: NSValue(range: sourceRange),
                                        range: NSRange(location: displayStart, length: output.length - displayStart))
                }
            }
            let line = sourceLines[index]
            let trimmed = line.text.trimmingCharacters(in: .whitespaces)
            if let end = metadataEnd, index <= end {
                var attrs = base; attrs[.font] = codeFont; attrs[.foregroundColor] = palette.muted
                output.append(NSAttributedString(string: line.text + "\n", attributes: attrs)); index += 1; continue
            }
            if let marker = blockFenceMarker(line.text) {
                if fence == nil {
                    fence = marker.character; fenceLength = marker.count
                    index += 1; continue
                }
                if marker.character == fence && marker.count >= fenceLength && trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty {
                    fence = nil
                    output.append(NSAttributedString(string: "\n", attributes: base))
                    index += 1; continue
                }
            }
            if fence != nil {
                blockKind = "code"
                var attrs = base
                attrs[.font] = codeFont
                attrs[.foregroundColor] = palette.string
                attrs[.backgroundColor] = palette.muted.withAlphaComponent(0.09)
                output.append(NSAttributedString(string: line.text + "\n", attributes: attrs))
                index += 1; continue
            }
            if let svg = svgBlock(at: index, in: sourceLines) {
                blockKind = "svg"
                svgCount += 1
                if svgCount <= 12, let result = MarkdownSVGRenderer.render(svg.source, remainingPixels: 16_000_000 - svgPixels) {
                    svgPixels += result.pixels
                    let image = result.image
                    let attachment = NSTextAttachment()
                    attachment.image = image
                    let width = min(760, max(1, image.size.width))
                    let height = image.size.height * width / max(1, image.size.width)
                    attachment.bounds = NSRect(x: 0, y: 0, width: width, height: height)
                    let rendered = NSMutableAttributedString(attachment: attachment)
                    rendered.addAttribute(NSAttributedString.Key("qingyue.svgSource"), value: svg.source,
                                          range: NSRange(location: 0, length: rendered.length))
                    rendered.addAttribute(NSAttributedString.Key("qingyue.imageAlt"), value: result.title, range: NSRange(location: 0, length: rendered.length))
                    output.append(rendered)
                    output.append(NSAttributedString(string: "\n", attributes: base))
                } else {
                    var attrs = base
                    attrs[.foregroundColor] = palette.muted
                    output.append(NSAttributedString(string: "〔SVG 图表不支持、损坏或超限；以下保留源码〕\n", attributes: attrs))
                    attrs[.font] = codeFont
                    output.append(NSAttributedString(string: svg.source + "\n", attributes: attrs))
                }
                index = svg.end
                continue
            }
            let lineRange = NSRange(location: 0, length: (line.text as NSString).length)
            if (line.text.hasPrefix("    ") || line.text.hasPrefix("\t")),
               bulletPattern?.firstMatch(in: line.text, range: lineRange) == nil,
               orderedListPattern?.firstMatch(in: line.text, range: lineRange) == nil {
                blockKind = "code"
                var attrs = base; attrs[.font] = codeFont; attrs[.foregroundColor] = palette.string
                output.append(NSAttributedString(string: line.text + "\n", attributes: attrs)); index += 1; continue
            }
            if definitionStarts.contains(line.range.location) { index += 1; continue }
            if let table = table(at: index, in: sourceLines) {
                blockKind = "table"
                appendTable(table.rows, alignments: table.alignments, to: output, base: base, palette: palette, codeFont: codeFont, fontSize: fontSize, references: linkReferences)
                output.append(NSAttributedString(string: "\n", attributes: base))
                index = table.end; continue
            } else if let heading = headingTitle(line.text) {
                blockKind = "heading"
                var attrs = base
                attrs[.font] = NSFont.systemFont(ofSize: fontSize + CGFloat(max(1, 5 - heading.level)) * 2, weight: .semibold)
                attrs[.foregroundColor] = palette.accent
                output.append(inline(heading.title, attributes: attrs, palette: palette, codeFont: codeFont, references: linkReferences))
            } else if let level = setextLevel(at: index, in: sourceLines) {
                blockKind = "heading"
                var attrs = base
                attrs[.font] = NSFont.systemFont(ofSize: fontSize + (level == 1 ? 8 : 6), weight: .semibold)
                attrs[.foregroundColor] = palette.accent
                output.append(inline(trimmed, attributes: attrs, palette: palette, codeFont: codeFont, references: linkReferences))
                index += 1
            } else if isThematicBreak(line.text) {
                let block = NSTextBlock()
                block.setContentWidth(100, type: .percentageValueType)
                block.setWidth(0.75, type: .absoluteValueType, for: .border, edge: .minY)
                block.setBorderColor(palette.muted.withAlphaComponent(0.45), for: .minY)
                let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
                style.textBlocks = [block]; style.paragraphSpacing = 12
                var attrs = base; attrs[.font] = NSFont.systemFont(ofSize: 5); attrs[.paragraphStyle] = style
                output.append(NSAttributedString(string: "\u{200B}\n", attributes: attrs)); index += 1; continue
            } else if trimmed.hasPrefix(">") {
                blockKind = "quote"
                var attrs = base
                attrs[.foregroundColor] = palette.muted
                let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
                style.headIndent = 15; style.firstLineHeadIndent = 15
                attrs[.paragraphStyle] = style
                output.append(inline("▎ " + trimmed.dropFirst().trimmingCharacters(in: .whitespaces), attributes: attrs, palette: palette, codeFont: codeFont, references: linkReferences))
            } else {
                var content = line.text
                if let re = taskPattern,
                   let match = re.firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) {
                    let ns = content as NSString
                    let indent = ns.substring(with: match.range(at: 1))
                    let checked = ns.substring(with: match.range(at: 2)).lowercased() == "x"
                    content = indent + (checked ? "☑ " : "☐ ") + ns.substring(from: NSMaxRange(match.range))
                } else if let re = bulletPattern,
                   let match = re.firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) {
                    let indent = (content as NSString).substring(with: match.range(at: 1))
                    content = indent + "• " + (content as NSString).substring(from: NSMaxRange(match.range))
                }
                output.append(inline(content, attributes: base, palette: palette, codeFont: codeFont, references: linkReferences))
            }
            output.append(NSAttributedString(string: "\n", attributes: base))
            index += 1
        }
        return output
    }

    private static let taskPattern = try? NSRegularExpression(pattern: #"^([ \t]*)(?:[-+*]|[0-9]{1,9}[.)])[ \t]+\[([ xX])\](?:[ \t]+|$)"#)
    private static let bulletPattern = try? NSRegularExpression(pattern: #"^([ \t]*)[-+*][ \t]+"#)
    private static let orderedListPattern = try? NSRegularExpression(pattern: #"^[ \t]*[0-9]{1,9}[.)][ \t]+"#)

    private static func svgBlock(at index: Int, in sourceLines: [SourceLine]) -> (end: Int, source: String)? {
        guard sourceLines.indices.contains(index) else { return nil }
        let line = sourceLines[index].text
        // Respect code blocks: four spaces or a tab still means literal code.
        guard !line.hasPrefix("    "), !line.hasPrefix("\t") else { return nil }
        let first = line.trimmingCharacters(in: .whitespaces)
        let wrapped = first.range(of: #"(?i)^<div(?:\s+class=["'][A-Za-z0-9_ -]*["'])?\s*>$"#, options: .regularExpression) != nil
        var start = index
        if wrapped {
            start += 1
            while start < sourceLines.count && sourceLines[start].text.trimmingCharacters(in: .whitespaces).isEmpty { start += 1 }
        }
        guard start < sourceLines.count,
              sourceLines[start].text.trimmingCharacters(in: .whitespaces).range(of: #"(?i)^<svg\b"#, options: .regularExpression) != nil else { return nil }
        var collected = ""
        for next in start..<min(sourceLines.count, start + 2048) {
            let value = sourceLines[next].text
            collected += value + "\n"
            if let close = value.range(of: #"(?i)</svg\s*>"#, options: .regularExpression) {
                guard value[close.upperBound...].trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
                var end = next + 1
                if wrapped {
                    while end < sourceLines.count && sourceLines[end].text.trimmingCharacters(in: .whitespaces).isEmpty { end += 1 }
                    guard end < sourceLines.count, sourceLines[end].text.trimmingCharacters(in: .whitespaces).lowercased() == "</div>" else { return nil }
                    end += 1
                }
                return (end, collected.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if collected.utf8.count > 256_000 { return nil }
        }
        return nil
    }

    private struct MarkdownTable {
        let rows: [[String]]
        let alignments: [NSTextAlignment]
        let end: Int
    }

    /// Split before inline rendering. A backslash-escaped pipe belongs to its cell.
    private static func tableCells(_ line: String) -> [String]? {
        let text = line.trimmingCharacters(in: .whitespaces)
        let units = Array(text.utf16)
        var cells: [String] = [], start = 0, index = 0, hasPipe = false, lastPipe = -1
        var codeTicks = 0
        while index < units.count {
            if units[index] == 92 { index += min(2, units.count - index); continue }
            if units[index] == 96 {
                var end = index
                while end < units.count && units[end] == 96 { end += 1 }
                let count = end - index
                if codeTicks == 0 {
                    // Treat as a code span only if a matching closing run exists.
                    var probe = end
                    while probe < units.count {
                        if units[probe] == 96 {
                            var next = probe
                            while next < units.count && units[next] == 96 { next += 1 }
                            if next - probe == count { codeTicks = count; break }
                            probe = next
                        } else { probe += 1 }
                    }
                } else if count == codeTicks { codeTicks = 0 }
                index = end; continue
            }
            if units[index] == 124 && codeTicks == 0 {
                cells.append(String(decoding: units[start..<index], as: UTF16.self).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: "|"))
                start = index + 1; hasPipe = true; lastPipe = index
            }
            index += 1
        }
        guard hasPipe else { return nil }
        cells.append(String(decoding: units[start..<units.count], as: UTF16.self).trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "\\|", with: "|"))
        if units.first == 124 { cells.removeFirst() }
        if lastPipe == units.count - 1 { cells.removeLast() }
        return cells.isEmpty ? nil : cells
    }

    private static func table(at index: Int, in lines: [SourceLine]) -> MarkdownTable? {
        guard index + 1 < lines.count,
              isTableRowCandidate(lines[index].text),
              lines[index + 1].text.prefix(while: { $0 == " " }).count <= 3, !lines[index + 1].text.hasPrefix("\t"),
              let header = tableCells(lines[index].text), header.count <= 32,
              let separators = tableCells(lines[index + 1].text), header.count == separators.count else { return nil }
        var alignments: [NSTextAlignment] = []
        for cell in separators {
            let dashes = cell.dropFirst(cell.hasPrefix(":") ? 1 : 0).dropLast(cell.hasSuffix(":") ? 1 : 0)
            guard dashes.count >= 1, dashes.allSatisfy({ $0 == "-" }) else { return nil }
            alignments.append(cell.hasSuffix(":") ? (cell.hasPrefix(":") ? .center : .right) : .left)
        }
        var rows = [header], end = index + 2
        // Limit native block allocations. Remaining rows stay visible as source text.
        while end < lines.count, (rows.count + 1) * header.count <= 1024,
              isTableRowCandidate(lines[end].text), let cells = tableCells(lines[end].text) {
            var row = cells
            if row.count < header.count { row += Array(repeating: "", count: header.count - row.count) }
            if row.count > header.count { row = Array(row.prefix(header.count - 1)) + [row.dropFirst(header.count - 1).joined(separator: " | ")] }
            rows.append(row); end += 1
        }
        return MarkdownTable(rows: rows, alignments: alignments, end: end)
    }

    private static func isTableRowCandidate(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let range = NSRange(location: 0, length: (line as NSString).length)
        return !trimmed.isEmpty && line.prefix(while: { $0 == " " }).count <= 3 && !line.hasPrefix("\t")
            && headingTitle(line) == nil && blockFenceMarker(line) == nil && !trimmed.hasPrefix(">") && !isThematicBreak(line)
            && bulletPattern?.firstMatch(in: line, range: range) == nil && orderedListPattern?.firstMatch(in: line, range: range) == nil
    }

    private static func appendTable(_ rows: [[String]], alignments: [NSTextAlignment], to output: NSMutableAttributedString, base: [NSAttributedString.Key: Any], palette: EditorPalette, codeFont: NSFont, fontSize: CGFloat, references: [String: MarkdownLinkReference]) {
        let table = NSTextTable(); table.numberOfColumns = alignments.count
        table.layoutAlgorithm = .fixedLayoutAlgorithm; table.collapsesBorders = true
        table.setContentWidth(100, type: .percentageValueType)
        // Give descriptive columns more room while bounding skew. Equal-width
        // allocation makes paths dominate narrow columns in real README tables.
        let weights = (0..<alignments.count).map { column -> CGFloat in
            let longest = rows.map { column < $0.count ? $0[column].count : 0 }.max() ?? 1
            return sqrt(CGFloat(min(100, max(4, longest))))
        }
        let totalWeight = max(1, weights.reduce(0, +))
        for (rowIndex, row) in rows.enumerated() {
            for (column, cell) in row.enumerated() {
                let block = NSTextTableBlock(table: table, startingRow: rowIndex, rowSpan: 1, startingColumn: column, columnSpan: 1)
                block.setContentWidth(100 * weights[column] / totalWeight, type: .percentageValueType)
                block.setWidth(6, type: .absoluteValueType, for: .padding)
                block.setWidth(0.5, type: .absoluteValueType, for: .border)
                block.setBorderColor(palette.muted.withAlphaComponent(0.35))
                block.verticalAlignment = .topAlignment
                if rowIndex == 0 { block.backgroundColor = palette.accent.withAlphaComponent(0.10) }
                else if rowIndex % 2 == 0 { block.backgroundColor = palette.muted.withAlphaComponent(0.04) }
                let style = NSMutableParagraphStyle(); style.lineSpacing = 3
                style.textBlocks = [block]; style.alignment = alignments[column]
                var attrs = base; attrs[.paragraphStyle] = style
                if rowIndex == 0 { attrs[.font] = NSFont.systemFont(ofSize: fontSize, weight: .semibold) }
                let rendered = NSMutableAttributedString(attributedString: inline(cell, attributes: attrs, palette: palette, codeFont: codeFont, references: references))
                rendered.append(NSAttributedString(string: "\n", attributes: attrs)); output.append(rendered)
            }
        }
    }

    private static func frontmatterEnd(_ lines: [SourceLine]) -> Int? {
        guard lines.first?.text == "---", lines.count > 1 else { return nil }
        return (1..<lines.count).first { lines[$0].text == "---" || lines[$0].text == "..." }
    }

    private static func setextLevel(at index: Int, in lines: [SourceLine]) -> Int? {
        guard index + 1 < lines.count else { return nil }
        let line = lines[index].text, trimmed = line.trimmingCharacters(in: .whitespaces)
        let underline = lines[index + 1].text
        guard !trimmed.isEmpty, !isThematicBreak(line), headingTitle(line) == nil,
              blockFenceMarker(line) == nil, !trimmed.hasPrefix(">"),
              bulletPattern?.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) == nil,
              orderedListPattern?.firstMatch(in: line, range: NSRange(location: 0, length: (line as NSString).length)) == nil,
              line.prefix(while: { $0 == " " }).count <= 3,
              underline.prefix(while: { $0 == " " }).count <= 3,
              !underline.hasPrefix("\t") else { return nil }
        let marker = underline.trimmingCharacters(in: .whitespaces)
        guard let first = marker.first, first == "-" || first == "=", marker.allSatisfy({ $0 == first }) else { return nil }
        return first == "=" ? 1 : 2
    }

    private static func isThematicBreak(_ line: String) -> Bool {
        guard line.prefix(while: { $0 == " " }).count <= 3, !line.hasPrefix("\t") else { return false }
        let markers = line.filter { $0 != " " && $0 != "\t" }
        guard markers.count >= 3, let first = markers.first, first == "-" || first == "*" || first == "_" else { return false }
        return markers.allSatisfy { $0 == first }
    }

    private static func blockFenceMarker(_ line: String) -> (character: Character, count: Int)? {
        guard line.prefix(while: { $0 == " " }).count <= 3, !line.hasPrefix("\t") else { return nil }
        return fenceMarker(line.trimmingCharacters(in: .whitespaces))
    }

    private static let inlinePattern = ##"!\[([^\]]*)\]\([^)]*\)|\[([^\]]+)\]\(([^)\s]+)(?:[ \t]+\"[^\"]*\")?\)|`([^`]+)`|\*\*([^*]+)\*\*|(?<![\p{L}\p{N}])__([^_]+)__(?![\p{L}\p{N}])|~~([^~]+)~~|\*([^*\n]+)\*|(?<![\p{L}\p{N}])_([^_\n]+)_(?![\p{L}\p{N}])|\\([!\"#$%&'()*+,\-./:;<=>?@\[\]\\^_`{|}~])|(?i:(<br[ \t]*/?>))"##
    private static let inlineRegex = try? NSRegularExpression(pattern: inlinePattern)

    private static func inline(_ source: String, attributes: [NSAttributedString.Key: Any], palette: EditorPalette, codeFont: NSFont, references: [String: MarkdownLinkReference], depth: Int = 0, allowLinks: Bool = true) -> NSAttributedString {
        let output = NSMutableAttributedString()
        guard let regex = inlineRegex, depth < 8 else { return NSAttributedString(string: source, attributes: attributes) }
        let ns = source as NSString
        let occurrences = allowLinks ? MarkdownLinks.occurrences(in: source, references: references) : []
        let codeRanges = source.range(of: "<br", options: .caseInsensitive) == nil ? [] : MarkdownLinks.codeRanges(in: source)
        var tokens: [(range: NSRange, match: NSTextCheckingResult?, link: MarkdownLinkOccurrence?, code: Bool)] = regex.matches(in: source, range: NSRange(location: 0, length: ns.length)).filter { match in
            // Outer emphasis may contain a complete code span and recurse.
            // Tokens inside, or crossing one boundary of code, cannot recurse.
            !codeRanges.contains { code in
                NSIntersectionRange(code, match.range).length > 0 && !(match.range.location < code.location && NSMaxRange(match.range) > NSMaxRange(code))
            }
        }.map { ($0.range, $0, nil, false) }
        tokens.append(contentsOf: codeRanges.map { ($0, nil, nil, true) })
        tokens.append(contentsOf: occurrences.map { ($0.range, nil, $0, false) })
        tokens.sort { $0.range.location == $1.range.location ? ($0.link != nil && $1.link == nil) : $0.range.location < $1.range.location }
        var position = 0
        for token in tokens {
            guard token.range.location >= position else { continue }
            if token.range.location > position { output.append(NSAttributedString(string: ns.substring(with: NSRange(location: position, length: token.range.location - position)), attributes: attributes)) }
            if token.code {
                var content = ns.substring(with: token.range)
                let delimiters = content.prefix { $0 == "`" }.count
                if delimiters > 0 { content = String(content.dropFirst(delimiters).dropLast(delimiters)) }
                var attrs = attributes
                attrs[.font] = codeFont; attrs[.foregroundColor] = palette.string
                attrs[.backgroundColor] = palette.muted.withAlphaComponent(0.09)
                output.append(NSAttributedString(string: content, attributes: attrs))
                position = NSMaxRange(token.range); continue
            }
            if let link = token.link {
                var attrs = attributes
                if link.isImage {
                    attrs[.foregroundColor] = palette.muted
                    attrs[NSAttributedString.Key("qingyue.imageReference")] = link.destination
                    attrs[NSAttributedString.Key("qingyue.imageAlt")] = link.label
                    attrs[NSAttributedString.Key("qingyue.imageID")] = link.range.location
                    output.append(NSAttributedString(string: link.label.isEmpty ? "〔图片〕" : "〔图片：\(link.label)〕", attributes: attrs))
                } else {
                    attrs[.foregroundColor] = palette.accent
                    if let url = URL(string: link.destination), let scheme = url.scheme?.lowercased(), MarkdownLinks.allowedSchemes.contains(scheme) { attrs[.link] = url }
                    if let title = link.title { attrs[.toolTip] = title }
                    output.append(inline(link.label, attributes: attrs, palette: palette, codeFont: codeFont, references: [:], depth: depth + 1, allowLinks: false))
                }
                position = NSMaxRange(token.range); continue
            }
            guard let match = token.match else { continue }
            func value(_ index: Int) -> String? {
                let range = match.range(at: index)
                return range.location == NSNotFound ? nil : ns.substring(with: range)
            }
            var attrs = attributes
            var content = ns.substring(with: match.range)
            var nested = false
            if value(11) != nil {
                // A Unicode line separator wraps inside the same native table
                // cell/paragraph. A newline would create an extra table cell.
                content = "\u{2028}"
            } else if let escaped = value(10) {
                content = escaped
            } else if let alt = value(1) {
                content = alt.isEmpty ? "〔图片〕" : "〔图片：\(alt)〕"
                attrs[.foregroundColor] = palette.muted
                let complete = ns.substring(with: match.range)
                if let start = complete.range(of: "](") {
                    var reference = String(complete[start.upperBound...].dropLast()).trimmingCharacters(in: .whitespaces)
                    if reference.hasPrefix("<"), let end = reference.firstIndex(of: ">") { reference = String(reference[reference.index(after: reference.startIndex)..<end]) }
                    else if let title = reference.range(of: #"[ \t]+["'].*["']$"#, options: .regularExpression) { reference = String(reference[..<title.lowerBound]) }
                    attrs[NSAttributedString.Key("qingyue.imageReference")] = reference
                    attrs[NSAttributedString.Key("qingyue.imageAlt")] = alt
                    attrs[NSAttributedString.Key("qingyue.imageID")] = match.range.location
                }
            } else if let label = value(2), let address = value(3) {
                content = label
                attrs[.foregroundColor] = palette.accent
                if let url = URL(string: address), let scheme = url.scheme?.lowercased(), ["https", "http", "mailto"].contains(scheme) { attrs[.link] = url }
            } else if let code = value(4) {
                content = code
                attrs[.font] = codeFont
                attrs[.foregroundColor] = palette.string
                attrs[.backgroundColor] = palette.muted.withAlphaComponent(0.09)
            } else if let bold = value(5) ?? value(6) {
                content = bold; nested = true
                if let font = attrs[.font] as? NSFont { attrs[.font] = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask) }
            } else if let strike = value(7) {
                content = strike; nested = true
                attrs[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
            } else if let italic = value(8) ?? value(9) {
                content = italic; nested = true
                if let font = attrs[.font] as? NSFont { attrs[.font] = NSFontManager.shared.convert(font, toHaveTrait: .italicFontMask) }
            }
            if nested { output.append(inline(content, attributes: attrs, palette: palette, codeFont: codeFont, references: references, depth: depth + 1, allowLinks: allowLinks)) }
            else { output.append(NSAttributedString(string: content, attributes: attrs)) }
            position = NSMaxRange(match.range)
        }
        if position < ns.length { output.append(NSAttributedString(string: ns.substring(from: position), attributes: attributes)) }
        return output
    }

    private struct SourceLine { let text: String; let range: NSRange }
    private static func lines(_ text: String) -> [SourceLine] {
        var result: [SourceLine] = []
        text.enumerateSubstrings(in: text.startIndex..<text.endIndex, options: .byLines) { substring, range, _, _ in
            result.append(SourceLine(text: substring ?? "", range: NSRange(range, in: text)))
        }
        return result
    }

    private static func fenceMarker(_ line: String) -> (character: Character, count: Int)? {
        guard let first = line.first, first == "`" || first == "~" else { return nil }
        let count = line.prefix { $0 == first }.count
        return count >= 3 ? (first, count) : nil
    }

    private static func headingTitle(_ line: String) -> (title: String, level: Int)? {
        let spaces = line.prefix { $0 == " " }.count
        guard spaces <= 3 else { return nil }
        let content = line.dropFirst(spaces)
        let level = content.prefix { $0 == "#" }.count
        guard level >= 1, level <= 6, content.dropFirst(level).first == " " || content.dropFirst(level).first == "\t" else { return nil }
        var title = content.dropFirst(level).trimmingCharacters(in: .whitespaces)
        if let re = try? NSRegularExpression(pattern: #"[ \t]+#+[ \t]*$"#), let match = re.firstMatch(in: title, range: NSRange(location: 0, length: (title as NSString).length)) {
            title = (title as NSString).substring(to: match.range.location)
        }
        return (title, level)
    }

    private enum LexicalStyle { case string, key, comment }
    private struct ColoredToken { let range: NSRange; let style: LexicalStyle }
    private static func lexicalColors(_ text: String, kind: TextKind) -> [ColoredToken] {
        let units = Array(text.utf16)
        var output: [ColoredToken] = []
        var index = 0
        while index < units.count {
            let current = units[index]
            let next: UInt16 = index + 1 < units.count ? units[index + 1] : 0
            let start = index
            if (kind == .yaml || kind == .ini) && ((current == 35 && (index == 0 || units[index - 1] <= 32)) || (kind == .ini && current == 59 && (index == 0 || units[index - 1] <= 32))) {
                while index < units.count && units[index] != 10 && units[index] != 13 { index += 1 }
                output.append(ColoredToken(range: NSRange(location: start, length: index - start), style: .comment))
            } else if kind == .jsonc && current == 47 && (next == 47 || next == 42) {
                index += 2
                if next == 47 {
                    while index < units.count && units[index] != 10 && units[index] != 13 { index += 1 }
                } else {
                    while index < units.count {
                        if units[index] == 42 && index + 1 < units.count && units[index + 1] == 47 { index += 2; break }
                        index += 1
                    }
                }
                output.append(ColoredToken(range: NSRange(location: start, length: index - start), style: .comment))
            } else if current == 34 || (current == 39 && (kind == .yaml || kind == .ini)) {
                let quote = current
                index += 1
                while index < units.count {
                    if units[index] == 10 || units[index] == 13 { break }
                    if units[index] == 92 && quote == 34 { index = min(units.count, index + 2); continue }
                    if units[index] == quote {
                        index += 1
                        if kind == .yaml && quote == 39 && index < units.count && units[index] == 39 { index += 1; continue }
                        break
                    }
                    index += 1
                }
                var after = index
                while after < units.count && (units[after] == 32 || units[after] == 9) { after += 1 }
                let isKey = after < units.count && (units[after] == 58 || (kind == .ini && units[after] == 61))
                output.append(ColoredToken(range: NSRange(location: start, length: index - start), style: isKey ? .key : .string))
            } else { index += 1 }
        }
        return output
    }
}

/// A strict source parser shared by diagnostics and formatting. Tokens keep their
/// exact original spelling; comments are accepted only by the JSONC diagnostic path.
private final class JSONSourceParser {
    private enum Kind { case string, number, literal, symbol }
    private struct Token { let kind: Kind; let text: String; let offset: Int }
    private let source: [UInt16]
    private let allowTrailingComma: Bool
    private var tokens: [Token] = []
    private var position = 0
    private var output: [String] = []
    private var rendering = false

    init(_ text: String, allowComments: Bool, allowTrailingComma: Bool) throws {
        source = Array(text.utf16)
        self.allowTrailingComma = allowTrailingComma
        try tokenize(allowComments: allowComments)
    }

    func run(render: Bool) throws -> String {
        rendering = render
        position = 0
        output.removeAll(keepingCapacity: true)
        guard !tokens.isEmpty else { throw failure("JSON 内容为空", at: 0) }
        try value(depth: 0)
        guard position == tokens.count else { throw failure("值之后还有多余内容", at: tokens[position].offset) }
        return output.joined()
    }

    private func tokenize(allowComments: Bool) throws {
        var index = 0
        while index < source.count {
            let unit = source[index]
            if unit == 32 || unit == 9 || unit == 10 || unit == 13 { index += 1; continue }
            let start = index
            if [UInt16(123), 125, 91, 93, 58, 44].contains(unit) {
                index += 1
                tokens.append(Token(kind: .symbol, text: spelling(start, index), offset: start))
            } else if unit == 34 {
                index += 1
                var closed = false
                while index < source.count {
                    if source[index] == 34 { index += 1; closed = true; break }
                    if source[index] < 32 { throw failure("字符串含未转义的控制字符", at: index) }
                    if source[index] == 92 {
                        index += 1
                        guard index < source.count else { throw failure("字符串转义未完成", at: index) }
                        if source[index] == 117 {
                            for _ in 0..<4 {
                                index += 1
                                guard index < source.count, isHex(source[index]) else { throw failure("Unicode 转义需要 4 位十六进制数字", at: index) }
                            }
                        } else if ![UInt16(34), 92, 47, 98, 102, 110, 114, 116].contains(source[index]) {
                            throw failure("无效的字符串转义", at: index)
                        }
                    }
                    index += 1
                }
                guard closed else { throw failure("字符串缺少结束引号", at: start) }
                tokens.append(Token(kind: .string, text: spelling(start, index), offset: start))
            } else if unit == 45 || isDigit(unit) {
                if unit == 45 { index += 1 }
                guard index < source.count, isDigit(source[index]) else { throw failure("负号后需要数字", at: index) }
                if source[index] == 48 {
                    index += 1
                    if index < source.count && isDigit(source[index]) { throw failure("JSON 数字不能带前导零", at: index) }
                } else {
                    while index < source.count && isDigit(source[index]) { index += 1 }
                }
                if index < source.count && source[index] == 46 {
                    index += 1
                    guard index < source.count, isDigit(source[index]) else { throw failure("小数点后需要数字", at: index) }
                    while index < source.count && isDigit(source[index]) { index += 1 }
                }
                if index < source.count && (source[index] == 101 || source[index] == 69) {
                    index += 1
                    if index < source.count && (source[index] == 43 || source[index] == 45) { index += 1 }
                    guard index < source.count, isDigit(source[index]) else { throw failure("指数部分需要数字", at: index) }
                    while index < source.count && isDigit(source[index]) { index += 1 }
                }
                tokens.append(Token(kind: .number, text: spelling(start, index), offset: start))
            } else if unit == 116 || unit == 102 || unit == 110 {
                let literal = unit == 116 ? "true" : unit == 102 ? "false" : "null"
                let units = Array(literal.utf16)
                guard index + units.count <= source.count, Array(source[index..<(index + units.count)]) == units else { throw failure("无效的 JSON 值", at: index) }
                index += units.count
                tokens.append(Token(kind: .literal, text: literal, offset: start))
            } else if unit == 47 && allowComments && index + 1 < source.count && (source[index + 1] == 47 || source[index + 1] == 42) {
                let block = source[index + 1] == 42
                index += 2
                if block {
                    var closed = false
                    while index + 1 < source.count {
                        if source[index] == 42 && source[index + 1] == 47 { index += 2; closed = true; break }
                        index += 1
                    }
                    guard closed else { throw failure("块注释缺少 */", at: start) }
                } else {
                    while index < source.count && source[index] != 10 && source[index] != 13 { index += 1 }
                }
            } else {
                throw failure(unit == 47 ? "标准 JSON 不支持注释；可切换为 JSONC 查看" : "出现无效的 JSON 字符", at: index)
            }
        }
    }

    private func value(depth: Int) throws {
        guard depth <= 256 else { throw failure("嵌套超过 256 层，已停止检查", at: currentOffset) }
        guard position < tokens.count else { throw failure("需要一个 JSON 值", at: source.count) }
        let token = tokens[position]
        if token.kind != .symbol { emit(token.text); position += 1; return }
        if token.text == "{" { try object(depth: depth) }
        else if token.text == "[" { try array(depth: depth) }
        else { throw failure("这里需要一个 JSON 值", at: token.offset) }
    }

    private func object(depth: Int) throws {
        position += 1
        emit("{")
        if consume("}") { emit("}"); return }
        emit("\n")
        while true {
            guard position < tokens.count, tokens[position].kind == .string else { throw failure("对象的键需要双引号字符串", at: currentOffset) }
            indent(depth + 1)
            emit(tokens[position].text); position += 1
            try require(":", message: "对象的键后缺少冒号")
            emit(": ")
            try value(depth: depth + 1)
            if consume("}") { emit("\n"); indent(depth); emit("}"); return }
            try require(",", message: "对象成员之间缺少逗号或结束大括号")
            if allowTrailingComma && consume("}") { emit("\n"); indent(depth); emit("}"); return }
            emit(",\n")
        }
    }

    private func array(depth: Int) throws {
        position += 1
        emit("[")
        if consume("]") { emit("]"); return }
        emit("\n")
        while true {
            indent(depth + 1)
            try value(depth: depth + 1)
            if consume("]") { emit("\n"); indent(depth); emit("]"); return }
            try require(",", message: "数组元素之间缺少逗号或结束方括号")
            if allowTrailingComma && consume("]") { emit("\n"); indent(depth); emit("]"); return }
            emit(",\n")
        }
    }

    private func consume(_ symbol: String) -> Bool {
        guard position < tokens.count, tokens[position].kind == .symbol, tokens[position].text == symbol else { return false }
        position += 1; return true
    }
    private func require(_ symbol: String, message: String) throws {
        guard consume(symbol) else { throw failure(message, at: currentOffset) }
    }
    private var currentOffset: Int { position < tokens.count ? tokens[position].offset : source.count }
    private func emit(_ text: String) { if rendering { output.append(text) } }
    private func indent(_ depth: Int) { if rendering { output.append(String(repeating: "  ", count: depth)) } }
    private func spelling(_ start: Int, _ end: Int) -> String { String(decoding: source[start..<end], as: UTF16.self) }
    private func isDigit(_ unit: UInt16) -> Bool { unit >= 48 && unit <= 57 }
    private func isHex(_ unit: UInt16) -> Bool { isDigit(unit) || unit >= 65 && unit <= 70 || unit >= 97 && unit <= 102 }
    private func failure(_ message: String, at offset: Int) -> TextFeatureError {
        var line = 1, column = 1
        for unit in source.prefix(max(0, min(offset, source.count))) {
            if unit == 10 { line += 1; column = 1 } else { column += 1 }
        }
        return .invalidJSON("第 \(line) 行，第 \(column) 列：\(message)")
    }
}
