import AppKit
import CoreText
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

    static func render(_ source: String, remainingPixels: Int, palette: EditorPalette? = nil) -> Result? {
        guard source.utf8.count <= 256_000,
              source.range(of: #"(?is)<!|<\?"#, options: .regularExpression) == nil else { return nil }
        let isDarkCanvas: Bool = {
            guard let bg = palette?.background.usingColorSpace(.sRGB) else { return false }
            let lum = 0.2126 * bg.redComponent + 0.7152 * bg.greenComponent + 0.0722 * bg.blueComponent
            return lum < 0.35
        }()
        let delegate = SafeTree(dark: isDarkCanvas)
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
        let defaultInk = (isDarkCanvas && !delegate.usesSemanticLightBoxes) ? "#e5eaf2" : "#1e293b"
        root.attrs["fill"] = root.attrs["fill"] ?? defaultInk
        if isDarkCanvas && !delegate.usesSemanticLightBoxes {
            delegate.applyDarkDefaultInk(defaultInk)
        }
        guard let vector = NSImage(data: Data(root.xml.utf8)),
              let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pw, pixelsHigh: ph,
                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = context
        let canvasFill: NSColor
        if isDarkCanvas {
            if let bg = palette?.background.usingColorSpace(.deviceRGB) {
                canvasFill = NSColor(deviceRed: min(1, bg.redComponent * 0.85 + 0.14),
                                     green: min(1, bg.greenComponent * 0.85 + 0.15),
                                     blue: min(1, bg.blueComponent * 0.85 + 0.18), alpha: 1)
            } else {
                canvasFill = NSColor(deviceRed: 0.14, green: 0.15, blue: 0.18, alpha: 1)
            }
        } else {
            canvasFill = .white
        }
        canvasFill.setFill(); NSRect(x: 0, y: 0, width: CGFloat(pw), height: CGFloat(ph)).fill()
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
        let dark: Bool
        var root: Node?, rejected = false, title = ""
        var usesSemanticLightBoxes = false
        private var stack: [Node] = [], count = 0
        private var defaultTextNodes: [Node] = []
        private var ids = Set<String>()
        private var markers: [String: Node] = [:]
        init(dark: Bool = false) { self.dark = dark }
        func applyDarkDefaultInk(_ hex: String) {
            // Re-serialize text nodes that relied on default dark ink if no light box classes were used.
            _ = hex
        }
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
                usesSemanticLightBoxes = true
                if dark {
                    output["fill"] = output["fill"] ?? (classes.contains("diagram-note") ? "#eddaa8" : "#b4d2f4")
                    output["stroke"] = output["stroke"] ?? "#8bb2e0"
                } else {
                    output["fill"] = output["fill"] ?? (classes.contains("diagram-note") ? "#fff5d6" : "#eff6ff")
                    output["stroke"] = output["stroke"] ?? "#526b8b"
                }
                output["stroke-width"] = output["stroke-width"] ?? "1.5"
            }
            if classes.contains("diagram-call") {
                output["fill"] = output["fill"] ?? "none"
                output["stroke"] = output["stroke"] ?? (dark ? "#8bb2e0" : "#526b8b")
                output["stroke-width"] = output["stroke-width"] ?? "1.6"
            }
            if classes.contains("diagram-arrow") { output["fill"] = output["fill"] ?? (dark ? "#8bb2e0" : "#526b8b") }
            if dark && !usesSemanticLightBoxes && ["rect", "circle", "ellipse", "path", "line", "polyline", "polygon"].contains(name) {
                if output["fill"] == nil && output["stroke"] == nil {
                    output["fill"] = name == "line" || name == "polyline" ? "none" : "#2d3542"
                    output["stroke"] = "#8bb2e0"
                    output["stroke-width"] = output["stroke-width"] ?? "1.4"
                } else if output["fill"]?.lowercased() == "none", let stroke = output["stroke"]?.lowercased(), ["#000", "#000000", "#111", "#1e293b", "#333", "#333333", "black"].contains(stroke) {
                    output["stroke"] = "#cbd5e1"
                }
            }
            if name == "text" {
                let fallbackTextInk = (dark && !usesSemanticLightBoxes) ? "#e5eaf2" : "#1e293b"
                if let explicitFill = output["fill"]?.lowercased(), dark && !usesSemanticLightBoxes && ["#000", "#000000", "#111", "#1e293b", "#333", "#333333", "black"].contains(explicitFill) {
                    output["fill"] = "#e5eaf2"
                } else {
                    output["fill"] = output["fill"] ?? fallbackTextInk
                }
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

struct PlainHeading {
    let parts: [Int]
    let title: String
    var level: Int { parts.count }
    var number: String { parts.map(String.init).joined(separator: ".") }
    func formatted(width: Int, numbers: [Int]? = nil) -> String {
        String(repeating: " ", count: (level - 1) * width) + (numbers ?? parts).map(String.init).joined(separator: ".") + (title.isEmpty ? "" : "  " + title)
    }

    private static let pattern = try! NSRegularExpression(pattern: #"^([1-9][0-9]{0,2}(?:\.[1-9][0-9]{0,2}){0,5})(?:[ \t　]+(.+))?$"#)
    static func parse(_ line: String) -> Self? {
        let body = line.trimmingCharacters(in: .whitespaces)
        guard body.utf16.count <= 160, !body.contains("|"),
              let match = pattern.firstMatch(in: body, range: NSRange(location: 0, length: body.utf16.count)) else { return nil }
        let text = body as NSString
        let parts = text.substring(with: match.range(at: 1)).split(separator: ".").compactMap { Int($0) }
        let title = match.range(at: 2).location == NSNotFound ? "" : text.substring(with: match.range(at: 2))
        return Self(parts: parts, title: title)
    }

    // Require a parent/child pair or consecutive titled siblings, not a lone decimal.
    static func scan(_ lines: [String]) -> [Int: Self] {
        var result: [Int: Self] = [:], parents: [[Int]: Int] = [:]
        var previous: (Int, Self)?
        var fence: String?
        for (i, line) in lines.enumerated() {
            let body = line.trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("```") || body.hasPrefix("~~~") {
                let marker = String(body.prefix(3))
                if fence == nil { fence = marker } else if fence == marker { fence = nil }
                continue
            }
            guard fence == nil, let h = parse(body) else { continue }
            let parent = Array(h.parts.dropLast())
            if let index = parents[parent], let p = parse(lines[index]) {
                result[index] = p; result[i] = h
            }
            if let (index, p) = previous {
                let sibling = p.parts.dropLast().elementsEqual(parent) && p.parts.last! + 1 == h.parts.last!
                let nextRoot = h.level == 1 && h.parts[0] == p.parts[0] + 1 && result[index] != nil
                if nextRoot || (sibling && (!p.title.isEmpty && !h.title.isEmpty || result[index] != nil)) {
                    result[index] = p; result[i] = h
                }
            }
            parents[h.parts] = i; previous = (i, h)
        }
        return result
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
        storage.removeAttribute(.kern, range: all)
        storage.addAttributes([.foregroundColor: palette.foreground, .font: font], range: all)
        if kind == .plain {
            let source = lines(text)
            for (index, heading) in PlainHeading.scan(source.map(\.text)) {
                let size = font.pointSize + [5, 3, 1, 0][min(3, heading.level - 1)]
                let face = NSFont.monospacedSystemFont(ofSize: size, weight: heading.level == 1 ? .bold : .semibold)
                storage.addAttributes([.font: face, .foregroundColor: heading.level == 1 ? palette.accent : palette.foreground], range: source[index].range)
            }
            return
        }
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
            var fenceLang: TextKind?
            var start = 0
            var contentStart = 0
            var fenceLength = 0
            for line in lines(text) {
                let trimmed = line.text.trimmingCharacters(in: .whitespaces)
                let marker = fenceMarker(trimmed)
                if fence == nil, let marker = marker {
                    fence = marker.character; fenceLength = marker.count; start = line.range.location
                    let info = trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
                    fenceLang = languageKind(forFenceInfo: String(info))
                    contentStart = min(ns.length, NSMaxRange(line.range) + 1)
                } else if let marker = marker, marker.character == fence, marker.count >= fenceLength,
                          trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty {
                    paint(NSRange(location: start, length: NSMaxRange(line.range) - start), palette.string)
                    if let lang = fenceLang, lang != .markdown && lang != .plain, line.range.location > contentStart {
                        highlightCodeRange(storage, range: NSRange(location: contentStart, length: line.range.location - contentStart), kind: lang, palette: palette, font: font)
                    }
                    fence = nil; fenceLang = nil
                }
            }
            if fence != nil { paint(NSRange(location: start, length: ns.length - start), palette.string) }
        case .xml, .html:
            regex(#"</?[A-Za-z_:!][A-Za-z0-9_:.-]*|/?>"#, color: palette.accent)
            regex(#"\b[A-Za-z_:][A-Za-z0-9_:.-]*(?=[ \t]*=)"#, color: palette.key)
            regex(#"\"[^\"]*\"|'[^']*'"#, color: palette.string)
            regex(#"(?s)<!--.*?(?:-->|$)"#, color: palette.comment)
        case .css:
            regex(#"[.#]?[A-Za-z_-][A-Za-z0-9_-]*(?=[ \t]*[,{])"#, color: palette.accent)
            regex(#"\b[A-Za-z-]+(?=[ \t]*:)"#, color: palette.key)
            regex(#"#[0-9A-Fa-f]{3,8}\b|-?\b[0-9]+(?:\.[0-9]+)?(?:px|pt|em|rem|%|vh|vw|s|ms)?\b"#, color: palette.number)
            regex(#"\"[^\"]*\"|'[^']*'"#, color: palette.string)
            regex(#"(?s)/\*.*?(?:\*/|$)"#, color: palette.comment)
        case .toml:
            regex(#"(?m)^[ \t]*\[\[?[^\]\r\n]+\]?\]"#, color: palette.accent)
            regex(#"(?m)^[ \t]*([A-Za-z0-9_.-]+)[ \t]*="#, color: palette.key, capture: 1)
            regex(#"(?<![\w.])-?\b(?:0|[1-9][0-9_]*)(?:\.[0-9_]+)?(?:[eE][+-]?[0-9]+)?\b"#, color: palette.number)
            regex(#"\b(?:true|false)\b"#, color: palette.accent)
            highlightCodeRange(storage, range: all, kind: .toml, palette: palette, font: font)
        case .csv:
            highlightCSV(storage, palette: palette, font: font)
        case .javascript, .typescript, .python, .java, .csharp, .sql, .go, .rust, .shell, .powershell:
            highlightCodeRange(storage, range: all, kind: kind, palette: palette, font: font)
        case .plain:
            break
        }
    }

    static func diagnostic(_ text: String, kind: TextKind) -> String? {
        switch kind {
        case .json, .jsonc:
            do {
                let parser = try JSONTokenParser(text, allowComments: kind == .jsonc)
                _ = try parser.parse()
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
        try JSONTokenParser(text, allowComments: false).formatted()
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
        var fenceKind: TextKind?
        var fenceDisplayStart: Int?
        let metadataEnd = frontmatterEnd(sourceLines)
        var svgCount = 0, svgPixels = 0
        var index = 0
        while index < sourceLines.count {
            let sourceStart = sourceLines[index].range.location
            let displayStart = output.length
            var blockKind = "paragraph"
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
                    let info = trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces)
                    fenceKind = languageKind(forFenceInfo: String(info))
                    fenceDisplayStart = output.length
                    index += 1; continue
                }
                if marker.character == fence && marker.count >= fenceLength && trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty {
                    if let kind = fenceKind, let codeStart = fenceDisplayStart, output.length > codeStart, kind != .plain && kind != .markdown {
                        highlightAttributedCodeBlock(output, range: NSRange(location: codeStart, length: output.length - codeStart), kind: kind, palette: palette, font: codeFont)
                    }
                    fence = nil; fenceKind = nil; fenceDisplayStart = nil
                    output.append(NSAttributedString(string: "\n", attributes: base))
                    index += 1; continue
                }
            }
            if fence != nil {
                blockKind = "code"
                var attrs = base
                attrs[.font] = codeFont
                attrs[.foregroundColor] = (fenceKind == nil || fenceKind == .plain || fenceKind == .markdown) ? palette.string : palette.foreground
                attrs[.backgroundColor] = palette.muted.withAlphaComponent(0.09)
                output.append(NSAttributedString(string: line.text + "\n", attributes: attrs))
                index += 1; continue
            }
            if let svg = svgBlock(at: index, in: sourceLines) {
                blockKind = "svg"
                svgCount += 1
                if svgCount <= 12, let result = MarkdownSVGRenderer.render(svg.source, remainingPixels: 16_000_000 - svgPixels, palette: palette) {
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
                var quoteDepth = 0
                var rest = trimmed[...]
                while rest.first == ">" && quoteDepth < 6 {
                    quoteDepth += 1
                    rest = rest.dropFirst()
                    while rest.first == " " || rest.first == "\t" { rest = rest.dropFirst() }
                }
                let depth = max(1, quoteDepth)
                var attrs = base
                attrs[.foregroundColor] = palette.muted
                let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
                let indent = CGFloat(depth) * 15
                style.headIndent = indent; style.firstLineHeadIndent = indent
                attrs[.paragraphStyle] = style
                let bars = String(repeating: "▎ ", count: depth)
                output.append(inline(bars + String(rest), attributes: attrs, palette: palette, codeFont: codeFont, references: linkReferences))
            } else {
                var content = line.text
                var listAttrs = base
                func applyHangingIndent(_ leadingWhitespace: String, markerExtra: CGFloat) {
                    let cols = leadingWhitespace.reduce(0) { $0 + ($1 == "\t" ? 2 : 1) }
                    let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
                    let baseIndent = CGFloat(min(24, cols)) * 7
                    style.firstLineHeadIndent = baseIndent
                    style.headIndent = baseIndent + markerExtra
                    listAttrs[.paragraphStyle] = style
                }
                if let re = taskPattern,
                   let match = re.firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) {
                    let ns = content as NSString
                    let indent = ns.substring(with: match.range(at: 1))
                    let checked = ns.substring(with: match.range(at: 2)).lowercased() == "x"
                    applyHangingIndent(indent, markerExtra: 20)
                    content = indent + (checked ? "☑ " : "☐ ") + ns.substring(from: NSMaxRange(match.range))
                } else if let re = bulletPattern,
                   let match = re.firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) {
                    let indent = (content as NSString).substring(with: match.range(at: 1))
                    applyHangingIndent(indent, markerExtra: 16)
                    content = indent + "• " + (content as NSString).substring(from: NSMaxRange(match.range))
                } else if let re = orderedListPattern,
                   let match = re.firstMatch(in: content, range: NSRange(location: 0, length: (content as NSString).length)) {
                    let prefix = (content as NSString).substring(with: match.range)
                    let leading = String(prefix.prefix { $0 == " " || $0 == "\t" })
                    let markerWidth = CGFloat(max(2, prefix.count - leading.count)) * 8
                    applyHangingIndent(leading, markerExtra: min(36, markerWidth))
                }
                output.append(inline(content, attributes: listAttrs, palette: palette, codeFont: codeFont, references: linkReferences))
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

    struct EditorTableLayout: Equatable {
        struct Row: Equatable {
            let lineRange: NSRange
            let pipes: [Int]
            let cellRanges: [NSRange]
            let hasLeadingPipe: Bool
            let hasTrailingPipe: Bool
            let isHeader: Bool
            let isDelimiter: Bool
        }
        let range: NSRange
        let rows: [Row]
        let columnCount: Int
        let alignments: [NSTextAlignment]
        let cellTexts: [[String]]
    }

    private struct ParsedPipeRow {
        let pipes: [Int]
        let cellRanges: [NSRange]
        let hasLeadingPipe: Bool
        let hasTrailingPipe: Bool
    }

    private static func parsePipeRow(_ line: SourceLine) -> ParsedPipeRow? {
        let units = Array(line.text.utf16)
        guard !units.isEmpty else { return nil }
        var firstNonSpace = 0
        while firstNonSpace < units.count && (units[firstNonSpace] == 32 || units[firstNonSpace] == 9) { firstNonSpace += 1 }
        var lastNonSpace = units.count - 1
        while lastNonSpace >= firstNonSpace && (units[lastNonSpace] == 32 || units[lastNonSpace] == 9) { lastNonSpace -= 1 }
        guard firstNonSpace <= lastNonSpace else { return nil }
        var localPipes: [Int] = []
        var index = firstNonSpace
        var codeTicks = 0
        while index <= lastNonSpace {
            if units[index] == 92 { index += min(2, lastNonSpace - index + 1); continue }
            if units[index] == 96 {
                var end = index
                while end <= lastNonSpace && units[end] == 96 { end += 1 }
                let count = end - index
                if codeTicks == 0 {
                    var probe = end
                    while probe <= lastNonSpace {
                        if units[probe] == 96 {
                            var next = probe
                            while next <= lastNonSpace && units[next] == 96 { next += 1 }
                            if next - probe == count { codeTicks = count; break }
                            probe = next
                        } else { probe += 1 }
                    }
                } else if count == codeTicks { codeTicks = 0 }
                index = end; continue
            }
            if units[index] == 124 && codeTicks == 0 { localPipes.append(index) }
            index += 1
        }
        guard !localPipes.isEmpty else { return nil }
        let hasLeading = localPipes.first == firstNonSpace
        let hasTrailing = localPipes.last == lastNonSpace
        let base = line.range.location
        let pipes = localPipes.map { base + $0 }
        var boundaries: [Int] = []
        if !hasLeading { boundaries.append(firstNonSpace - 1) }
        boundaries.append(contentsOf: localPipes)
        if !hasTrailing { boundaries.append(lastNonSpace + 1) }
        guard boundaries.count >= 2 else { return nil }
        var cellRanges: [NSRange] = []
        for i in 0..<(boundaries.count - 1) {
            let start = boundaries[i] + 1
            let end = boundaries[i + 1]
            cellRanges.append(NSRange(location: base + start, length: max(0, end - start)))
        }
        return ParsedPipeRow(pipes: pipes, cellRanges: cellRanges, hasLeadingPipe: hasLeading, hasTrailingPipe: hasTrailing)
    }

    private static func measureAttributedWidth(_ attributed: NSAttributedString) -> CGFloat {
        guard attributed.length > 0 else { return 0 }
        let line = CTLineCreateWithAttributedString(attributed)
        return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
    }

    private static func measureStringWidth(_ string: String, font: NSFont) -> CGFloat {
        guard !string.isEmpty else { return 0 }
        return measureAttributedWidth(NSAttributedString(string: string, attributes: [.font: font]))
    }

    /// Parse all editable pipe tables outside fenced code blocks, apply subtle
    /// typography, and align every column pixel-accurately using `.kern` without
    /// modifying a single source character.
    @discardableResult
    static func applyEditorTables(to storage: NSTextStorage, kind: TextKind, palette: EditorPalette, font: NSFont) -> [EditorTableLayout] {
        guard kind == .markdown, storage.string.contains("|") else { return [] }
        let text = storage.string
        let ns = text as NSString
        let sourceLines = lines(text)
        var tables: [EditorTableLayout] = []
        var fence: Character?
        var fenceLength = 0
        var index = 0
        while index < sourceLines.count {
            let trimmed = sourceLines[index].text.trimmingCharacters(in: .whitespaces)
            if let marker = fenceMarker(trimmed) {
                if fence == nil { fence = marker.character; fenceLength = marker.count }
                else if marker.character == fence, marker.count >= fenceLength,
                        trimmed.dropFirst(marker.count).trimmingCharacters(in: .whitespaces).isEmpty { fence = nil }
                index += 1; continue
            }
            guard fence == nil, let model = table(at: index, in: sourceLines) else { index += 1; continue }
            let columnCount = model.alignments.count
            var layoutRows: [EditorTableLayout.Row] = []
            for rowIndex in index..<model.end {
                guard let parsed = parsePipeRow(sourceLines[rowIndex]) else { break }
                layoutRows.append(EditorTableLayout.Row(
                    lineRange: sourceLines[rowIndex].range,
                    pipes: parsed.pipes,
                    cellRanges: parsed.cellRanges,
                    hasLeadingPipe: parsed.hasLeadingPipe,
                    hasTrailingPipe: parsed.hasTrailingPipe,
                    isHeader: rowIndex == index,
                    isDelimiter: rowIndex == index + 1
                ))
            }
            if layoutRows.count >= 2 {
                let start = layoutRows[0].lineRange.location
                let end = NSMaxRange(layoutRows[layoutRows.count - 1].lineRange)
                tables.append(EditorTableLayout(
                    range: NSRange(location: start, length: max(0, end - start)),
                    rows: layoutRows,
                    columnCount: columnCount,
                    alignments: model.alignments,
                    cellTexts: model.rows
                ))
            }
            index = model.end
        }
        guard !tables.isEmpty else { return [] }

        let headerFont = NSFont.monospacedSystemFont(ofSize: font.pointSize, weight: .semibold)
        let pipeColor = palette.muted.withAlphaComponent(0.22)
        let delimiterColor = palette.muted.withAlphaComponent(0.32)
        let minColumnWidth = measureStringWidth("      ", font: font)

        storage.beginEditing()
        defer { storage.endEditing() }
        for table in tables {
            // 1. Style typography first so width measurements reflect actual glyphs.
            for row in table.rows {
                if row.isHeader {
                    for cell in row.cellRanges where cell.length > 0 && NSMaxRange(cell) <= storage.length {
                        storage.addAttributes([.font: headerFont, .foregroundColor: palette.foreground], range: cell)
                    }
                } else if row.isDelimiter {
                    if NSMaxRange(row.lineRange) <= storage.length {
                        storage.addAttributes([.font: font, .foregroundColor: delimiterColor], range: row.lineRange)
                    }
                }
                for pipe in row.pipes where pipe >= 0 && pipe < storage.length {
                    storage.addAttributes([.font: font, .foregroundColor: pipeColor], range: NSRange(location: pipe, length: 1))
                }
            }

            // 2. Measure actual CoreText advance width per cell across all matching rows.
            var targetWidths = Array(repeating: minColumnWidth, count: table.columnCount)
            var measured: [[CGFloat]] = []
            measured.reserveCapacity(table.rows.count)
            for row in table.rows {
                guard row.cellRanges.count == table.columnCount else {
                    measured.append([])
                    continue
                }
                var rowWidths: [CGFloat] = []
                rowWidths.reserveCapacity(table.columnCount)
                for col in 0..<table.columnCount {
                    let cell = row.cellRanges[col]
                    let w = (cell.length > 0 && NSMaxRange(cell) <= storage.length)
                        ? measureAttributedWidth(storage.attributedSubstring(from: cell))
                        : 0
                    rowWidths.append(w)
                    if w > targetWidths[col] { targetWidths[col] = w }
                }
                measured.append(rowWidths)
            }

            // 3. Apply pixel-exact `.kern` padding so every column pipe aligns vertically.
            for (rowIndex, row) in table.rows.enumerated() {
                let rowWidths = measured[rowIndex]
                guard rowWidths.count == table.columnCount else { continue }
                for col in 0..<table.columnCount {
                    let delta = targetWidths[col] - rowWidths[col]
                    guard delta > 0.05 else { continue }
                    let cell = row.cellRanges[col]
                    let alignment = col < table.alignments.count ? table.alignments[col] : .left
                    let hasLeftPipe = row.hasLeadingPipe || col > 0
                    let leftPipeOffset: Int? = hasLeftPipe ? {
                        let pipeIndex = row.hasLeadingPipe ? col : (col - 1)
                        return row.pipes.indices.contains(pipeIndex) ? row.pipes[pipeIndex] : nil
                    }() : nil
                    let trimmedEmpty = cell.length == 0 || ns.substring(with: cell).trimmingCharacters(in: .whitespaces).isEmpty

                    func addKern(_ value: CGFloat, at range: NSRange) {
                        guard value > 0.05, range.location >= 0, NSMaxRange(range) <= storage.length else { return }
                        let existing = (storage.attribute(.kern, at: range.location, effectiveRange: nil) as? NSNumber)?.doubleValue ?? 0
                        storage.addAttribute(.kern, value: NSNumber(value: existing + Double(value)), range: range)
                    }

                    if cell.length == 0 {
                        if let pipe = leftPipeOffset { addKern(delta, at: NSRange(location: pipe, length: 1)) }
                        continue
                    }

                    let tailRange = ns.rangeOfComposedCharacterSequence(at: NSMaxRange(cell) - 1)
                    if row.isDelimiter || trimmedEmpty || alignment == .left {
                        addKern(delta, at: tailRange)
                    } else if alignment == .right, let pipe = leftPipeOffset {
                        addKern(delta, at: NSRange(location: pipe, length: 1))
                    } else if alignment == .center, let pipe = leftPipeOffset {
                        let half = floor(delta * 0.5)
                        addKern(half, at: NSRange(location: pipe, length: 1))
                        addKern(delta - half, at: tailRange)
                    } else {
                        addKern(delta, at: tailRange)
                    }
                }
            }
        }
        return tables
    }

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

    static func languageKind(forFenceInfo raw: String) -> TextKind? {
        let token = raw.split(whereSeparator: { $0.isWhitespace || $0 == "{" || $0 == ":" }).first.map { String($0).lowercased() } ?? ""
        switch token {
        case "json": return .json
        case "jsonc": return .jsonc
        case "yaml", "yml": return .yaml
        case "ini", "conf", "cfg", "env", "properties": return .ini
        case "toml": return .toml
        case "xml", "plist", "svg": return .xml
        case "html", "htm": return .html
        case "css", "scss", "less": return .css
        case "js", "javascript", "jsx", "mjs", "cjs", "swift", "c", "cpp", "objc": return .javascript
        case "ts", "typescript", "tsx": return .typescript
        case "py", "python": return .python
        case "java", "kotlin": return .java
        case "cs", "csharp": return .csharp
        case "sql": return .sql
        case "go", "golang": return .go
        case "rs", "rust": return .rust
        case "sh", "bash", "zsh", "fish", "shell": return .shell
        case "ps1", "powershell", "pwsh": return .powershell
        case "csv", "tsv": return .csv
        default: return nil
        }
    }

    private static func highlightAttributedCodeBlock(_ output: NSMutableAttributedString, range: NSRange, kind: TextKind, palette: EditorPalette, font: NSFont) {
        let sub = output.attributedSubstring(from: range).string
        let temp = NSTextStorage(string: sub, attributes: [.font: font, .foregroundColor: palette.foreground])
        TextFeatures.highlight(temp, kind: kind, palette: palette, font: font)
        temp.enumerateAttribute(.foregroundColor, in: NSRange(location: 0, length: temp.length)) { value, localRange, _ in
            if let color = value as? NSColor {
                output.addAttribute(.foregroundColor, value: color, range: NSRange(location: range.location + localRange.location, length: localRange.length))
            }
        }
    }

    private static let cFamilyKeywords: Set<String> = [
        "async", "await", "break", "case", "catch", "class", "const", "continue", "default", "defer",
        "do", "else", "enum", "export", "extends", "false", "final", "finally", "fn", "for", "from",
        "func", "function", "go", "guard", "if", "impl", "implements", "import", "in", "interface",
        "let", "loop", "match", "mod", "mut", "namespace", "new", "nil", "null", "override", "package",
        "private", "protected", "pub", "public", "readonly", "return", "select", "self", "static",
        "struct", "super", "switch", "this", "throw", "throws", "trait", "true", "try", "type",
        "typealias", "typeof", "undefined", "use", "using", "var", "void", "where", "while", "yield"
    ]
    private static let pythonKeywords: Set<String> = [
        "False", "None", "True", "and", "as", "assert", "async", "await", "break", "class", "continue",
        "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import",
        "in", "is", "lambda", "nonlocal", "not", "or", "pass", "raise", "return", "self", "try",
        "while", "with", "yield"
    ]
    private static let shellKeywords: Set<String> = [
        "case", "do", "done", "elif", "else", "esac", "export", "fi", "for", "function", "if", "in",
        "local", "readonly", "return", "select", "set", "then", "until", "while", "foreach", "param"
    ]
    private static let sqlKeywords: Set<String> = [
        "add", "all", "alter", "and", "as", "asc", "between", "by", "case", "constraint", "count",
        "create", "cross", "database", "default", "delete", "desc", "distinct", "drop", "else", "end",
        "exists", "false", "foreign", "from", "full", "group", "having", "if", "in", "index", "inner",
        "insert", "into", "is", "join", "key", "left", "like", "limit", "not", "null", "offset", "on",
        "or", "order", "outer", "primary", "references", "returning", "right", "select", "set", "sum",
        "table", "then", "true", "union", "unique", "update", "values", "view", "when", "where", "with"
    ]

    private static func highlightCodeRange(_ storage: NSTextStorage, range: NSRange, kind: TextKind, palette: EditorPalette, font: NSFont) {
        let fullText = storage.string as NSString
        guard range.location >= 0, NSMaxRange(range) <= fullText.length, range.length > 0 else { return }
        let slice = fullText.substring(with: range)
        let units = Array(slice.utf16)
        let baseOffset = range.location
        let hashComment = [.python, .shell, .powershell, .toml].contains(kind)
        let slashComment = [.javascript, .typescript, .java, .csharp, .go, .rust].contains(kind)
        let dashComment = kind == .sql
        let backtickString = [.javascript, .typescript, .go, .sql].contains(kind)
        let keywords: Set<String> = {
            switch kind {
            case .python: return pythonKeywords
            case .shell, .powershell: return shellKeywords
            case .sql: return sqlKeywords
            case .toml: return ["true", "false"]
            default: return cFamilyKeywords
            }
        }()
        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        func paint(_ localStart: Int, _ length: Int, _ color: NSColor, bold: Bool = false) {
            guard length > 0, localStart >= 0, localStart + length <= units.count else { return }
            let r = NSRange(location: baseOffset + localStart, length: length)
            storage.addAttribute(.foregroundColor, value: color, range: r)
            if bold { storage.addAttribute(.font, value: boldFont, range: r) }
        }
        func isIdentStart(_ u: UInt16) -> Bool {
            (65...90).contains(u) || (97...122).contains(u) || u == 95 || u == 36
        }
        func isIdentBody(_ u: UInt16) -> Bool {
            isIdentStart(u) || (48...57).contains(u)
        }
        var i = 0
        while i < units.count {
            let c = units[i]
            let next: UInt16 = i + 1 < units.count ? units[i + 1] : 0
            if hashComment && c == 35 {
                let start = i
                while i < units.count && units[i] != 10 && units[i] != 13 { i += 1 }
                paint(start, i - start, palette.comment); continue
            }
            if dashComment && c == 45 && next == 45 {
                let start = i; i += 2
                while i < units.count && units[i] != 10 && units[i] != 13 { i += 1 }
                paint(start, i - start, palette.comment); continue
            }
            if slashComment && c == 47 && next == 47 {
                let start = i; i += 2
                while i < units.count && units[i] != 10 && units[i] != 13 { i += 1 }
                paint(start, i - start, palette.comment); continue
            }
            if (slashComment || dashComment) && c == 47 && next == 42 {
                let start = i; i += 2
                while i < units.count {
                    if units[i] == 42 && i + 1 < units.count && units[i + 1] == 47 { i += 2; break }
                    i += 1
                }
                paint(start, i - start, palette.comment); continue
            }
            if kind == .python && (c == 34 || c == 39) && i + 2 < units.count && units[i + 1] == c && units[i + 2] == c {
                let quote = c, start = i; i += 3
                while i < units.count {
                    if units[i] == 92 { i = min(units.count, i + 2); continue }
                    if i + 2 < units.count && units[i] == quote && units[i + 1] == quote && units[i + 2] == quote { i += 3; break }
                    i += 1
                }
                paint(start, i - start, palette.string); continue
            }
            if c == 34 || c == 39 || (backtickString && c == 96) {
                let quote = c, start = i; i += 1
                while i < units.count {
                    if quote != 96 && (units[i] == 10 || units[i] == 13) { break }
                    if units[i] == 92 { i = min(units.count, i + 2); continue }
                    if units[i] == quote {
                        i += 1
                        if kind == .sql && quote == 39 && i < units.count && units[i] == 39 { i += 1; continue }
                        break
                    }
                    i += 1
                }
                paint(start, i - start, palette.string); continue
            }
            if c == 64 && [.python, .java, .typescript, .javascript, .csharp].contains(kind) && isIdentStart(next) {
                let start = i; i += 1
                while i < units.count && (isIdentBody(units[i]) || units[i] == 46) { i += 1 }
                paint(start, i - start, palette.key); continue
            }
            if (kind == .shell || kind == .powershell) && c == 36 && (isIdentStart(next) || next == 123) {
                let start = i; i += 1
                if i < units.count && units[i] == 123 {
                    while i < units.count && units[i] != 125 && units[i] != 10 { i += 1 }
                    if i < units.count && units[i] == 125 { i += 1 }
                } else {
                    while i < units.count && isIdentBody(units[i]) { i += 1 }
                }
                paint(start, i - start, palette.key); continue
            }
            if (48...57).contains(c) && (i == 0 || !isIdentBody(units[i - 1])) {
                let start = i; i += 1
                while i < units.count && ((48...57).contains(units[i]) || [46, 95, 120, 88, 97, 98, 99, 100, 101, 102, 65, 66, 67, 68, 69, 70].contains(units[i])) {
                    i += 1
                }
                paint(start, i - start, palette.number); continue
            }
            if isIdentStart(c) {
                let start = i; i += 1
                while i < units.count && isIdentBody(units[i]) { i += 1 }
                let word = (slice as NSString).substring(with: NSRange(location: start, length: i - start))
                let checkWord = kind == .sql ? word.lowercased() : word
                if keywords.contains(checkWord) {
                    paint(start, i - start, palette.accent, bold: true)
                } else if (65...90).contains(c) && kind != .sql && kind != .shell {
                    paint(start, i - start, palette.key)
                }
                continue
            }
            i += 1
        }
    }

    private static func highlightCSV(_ storage: NSTextStorage, palette: EditorPalette, font: NSFont) {
        let text = storage.string
        let sourceLines = lines(text)
        guard let firstNonEmpty = sourceLines.first(where: { !$0.text.trimmingCharacters(in: .whitespaces).isEmpty }) else { return }
        let delimiter = detectCSVDelimiter(in: sourceLines.prefix(10).map(\.text))
        let boldFont = NSFontManager.shared.convert(font, toHaveTrait: .boldFontMask)
        let columnColors = [palette.foreground, palette.key, palette.string, palette.number]
        for line in sourceLines {
            if line.range == firstNonEmpty.range {
                storage.addAttributes([.font: boldFont, .foregroundColor: palette.accent], range: line.range)
                continue
            }
            let units = Array(line.text.utf16)
            var col = 0, start = 0, inQuotes = false, i = 0
            while i < units.count {
                if units[i] == 34 {
                    if inQuotes && i + 1 < units.count && units[i + 1] == 34 { i += 2; continue }
                    inQuotes.toggle()
                } else if !inQuotes && units[i] == delimiter {
                    if i > start {
                        storage.addAttribute(.foregroundColor, value: columnColors[col % columnColors.count],
                                             range: NSRange(location: line.range.location + start, length: i - start))
                    }
                    storage.addAttribute(.foregroundColor, value: palette.muted,
                                         range: NSRange(location: line.range.location + i, length: 1))
                    col += 1; start = i + 1
                }
                i += 1
            }
            if units.count > start {
                storage.addAttribute(.foregroundColor, value: columnColors[col % columnColors.count],
                                     range: NSRange(location: line.range.location + start, length: units.count - start))
            }
        }
    }

    private static func detectCSVDelimiter(in sampleLines: [String]) -> UInt16 {
        let candidates: [UInt16] = [9, 44, 59] // \t, ',', ';'
        var best: UInt16 = 44
        var bestScore = 0
        for candidate in candidates {
            let counts = sampleLines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }.map { line -> Int in
                var c = 0, inQuotes = false
                for u in line.utf16 {
                    if u == 34 { inQuotes.toggle() }
                    else if !inQuotes && u == candidate { c += 1 }
                }
                return c
            }
            guard let first = counts.first, first > 0 else { continue }
            let consistent = counts.filter { $0 == first }.count
            let score = first * 10 + consistent * 25
            if score > bestScore { bestScore = score; best = candidate }
        }
        return best
    }

    struct ParsedCSVRow {
        let cells: [String]
        let sourceRange: NSRange
    }

    static func parseCSVRows(_ text: String, maxRows: Int = 512) -> (rows: [ParsedCSVRow], overflowRange: NSRange?) {
        let ns = text as NSString
        guard ns.length > 0 else { return ([], nil) }
        let previewSample = lines(String(text.prefix(8192))).prefix(10).map(\.text)
        let delimiter = detectCSVDelimiter(in: previewSample)
        let units = Array(text.utf16)
        var rows: [ParsedCSVRow] = []
        var cells: [String] = []
        var current: [UInt16] = []
        var rowStart = 0
        var inQuotes = false
        var i = 0
        while i < units.count {
            let u = units[i]
            if inQuotes {
                if u == 34 {
                    if i + 1 < units.count && units[i + 1] == 34 {
                        current.append(34); i += 2; continue
                    }
                    inQuotes = false; i += 1; continue
                }
                current.append(u); i += 1; continue
            }
            if u == 34 && current.allSatisfy({ $0 == 32 }) {
                current.removeAll(); inQuotes = true; i += 1; continue
            }
            if u == delimiter {
                cells.append(String(decoding: current, as: UTF16.self).trimmingCharacters(in: .whitespaces))
                current.removeAll(keepingCapacity: true)
                i += 1; continue
            }
            if u == 10 || u == 13 {
                if u == 13 && i + 1 < units.count && units[i + 1] == 10 { i += 1 }
                let rowEnd = i + 1
                cells.append(String(decoding: current, as: UTF16.self).trimmingCharacters(in: .whitespaces))
                current.removeAll(keepingCapacity: true)
                if !(cells.count == 1 && cells[0].isEmpty) {
                    rows.append(ParsedCSVRow(cells: cells, sourceRange: NSRange(location: rowStart, length: rowEnd - rowStart)))
                }
                cells.removeAll(keepingCapacity: true)
                rowStart = rowEnd
                i += 1
                if rows.count >= maxRows && rowStart < units.count {
                    return (rows, NSRange(location: rowStart, length: units.count - rowStart))
                }
                continue
            }
            current.append(u)
            i += 1
        }
        if !current.isEmpty || !cells.isEmpty {
            cells.append(String(decoding: current, as: UTF16.self).trimmingCharacters(in: .whitespaces))
            if !(cells.count == 1 && cells[0].isEmpty) {
                rows.append(ParsedCSVRow(cells: cells, sourceRange: NSRange(location: rowStart, length: units.count - rowStart)))
            }
        }
        return (rows, nil)
    }

    static func csvPreview(_ text: String, palette: EditorPalette, fontSize: CGFloat) -> (attributed: NSAttributedString, headings: [(title: String, range: NSRange)]) {
        let output = NSMutableAttributedString()
        let baseFont = NSFont.systemFont(ofSize: fontSize)
        let codeFont = NSFont.monospacedSystemFont(ofSize: max(11, fontSize - 1), weight: .regular)
        let paragraph = NSMutableParagraphStyle(); paragraph.lineSpacing = 4; paragraph.paragraphSpacing = 6
        let base: [NSAttributedString.Key: Any] = [.font: baseFont, .foregroundColor: palette.foreground, .paragraphStyle: paragraph]
        let preliminary = parseCSVRows(text, maxRows: 520)
        guard !preliminary.rows.isEmpty else {
            return (NSAttributedString(string: text, attributes: base), [])
        }
        let colCount = min(32, max(1, preliminary.rows.prefix(20).map { $0.cells.count }.max() ?? 1))
        let maxTableRows = max(2, 1024 / colCount)
        let tableRows = Array(preliminary.rows.prefix(maxTableRows))
        let table = NSTextTable(); table.numberOfColumns = colCount
        table.layoutAlgorithm = .fixedLayoutAlgorithm; table.collapsesBorders = true
        table.setContentWidth(100, type: .percentageValueType)
        let weights = (0..<colCount).map { col -> CGFloat in
            let longest = tableRows.map { col < $0.cells.count ? $0.cells[col].count : 0 }.max() ?? 1
            return sqrt(CGFloat(min(100, max(4, longest))))
        }
        let totalWeight = max(1, weights.reduce(0, +))
        let numericColumns: [Bool] = (0..<colCount).map { col in
            let dataRows = tableRows.dropFirst()
            guard !dataRows.isEmpty else { return false }
            let values = dataRows.compactMap { col < $0.cells.count ? $0.cells[col] : nil }.filter { !$0.isEmpty }
            guard !values.isEmpty else { return false }
            return values.allSatisfy { $0.range(of: #"^[-+$¥€£]?[0-9,]+(?:\.[0-9]+)?%?$"#, options: .regularExpression) != nil }
        }
        var headings: [(title: String, range: NSRange)] = []
        if let headerRow = tableRows.first {
            for (idx, title) in headerRow.cells.prefix(colCount).enumerated() where !title.isEmpty {
                headings.append(("列 \(idx + 1)：\(title)", headerRow.sourceRange))
            }
        }
        for (rowIndex, parsedRow) in tableRows.enumerated() {
            let rowStart = output.length
            for col in 0..<colCount {
                let rawCell = col < parsedRow.cells.count
                    ? (col == colCount - 1 && parsedRow.cells.count > colCount
                       ? parsedRow.cells[col...].joined(separator: " | ")
                       : parsedRow.cells[col])
                    : ""
                let cellText = rawCell.replacingOccurrences(of: "\r\n", with: "\u{2028}").replacingOccurrences(of: "\n", with: "\u{2028}")
                let block = NSTextTableBlock(table: table, startingRow: rowIndex, rowSpan: 1, startingColumn: col, columnSpan: 1)
                block.setContentWidth(100 * weights[col] / totalWeight, type: .percentageValueType)
                block.setWidth(6, type: .absoluteValueType, for: .padding)
                block.setWidth(0.5, type: .absoluteValueType, for: .border)
                block.setBorderColor(palette.muted.withAlphaComponent(0.35))
                block.verticalAlignment = .topAlignment
                if rowIndex == 0 { block.backgroundColor = palette.accent.withAlphaComponent(0.10) }
                else if rowIndex % 2 == 0 { block.backgroundColor = palette.muted.withAlphaComponent(0.04) }
                let style = NSMutableParagraphStyle(); style.lineSpacing = 3
                style.textBlocks = [block]
                style.alignment = (rowIndex > 0 && numericColumns[col]) ? .right : .left
                var attrs = base; attrs[.paragraphStyle] = style
                if rowIndex == 0 { attrs[.font] = NSFont.systemFont(ofSize: fontSize, weight: .semibold) }
                else if numericColumns[col] { attrs[.font] = codeFont; attrs[.foregroundColor] = palette.number }
                output.append(NSAttributedString(string: cellText + "\n", attributes: attrs))
            }
            let displayRange = NSRange(location: rowStart, length: output.length - rowStart)
            output.addAttribute(NSAttributedString.Key("qingyue.blockKind"), value: "table", range: displayRange)
            output.addAttribute(NSAttributedString.Key("qingyue.sourceRange"), value: NSValue(range: parsedRow.sourceRange), range: displayRange)
        }
        let consumedSourceEnd = tableRows.last.map { NSMaxRange($0.sourceRange) } ?? 0
        let totalLength = (text as NSString).length
        if consumedSourceEnd < totalLength {
            let tailSourceRange = NSRange(location: consumedSourceEnd, length: totalLength - consumedSourceEnd)
            let tailText = (text as NSString).substring(with: tailSourceRange)
            if !tailText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let tailStart = output.length
                var noteAttrs = base; noteAttrs[.foregroundColor] = palette.muted
                output.append(NSAttributedString(string: "\n〔CSV / TSV 超出 1,024 单元格原生表格预览预算，后续内容保留原文〕\n", attributes: noteAttrs))
                var rawAttrs = base; rawAttrs[.font] = codeFont; rawAttrs[.foregroundColor] = palette.foreground
                output.append(NSAttributedString(string: tailText, attributes: rawAttrs))
                output.addAttribute(NSAttributedString.Key("qingyue.sourceRange"), value: NSValue(range: tailSourceRange),
                                    range: NSRange(location: tailStart, length: output.length - tailStart))
            }
        }
        return (output, headings)
    }
}

/// Tokens retain their original spelling, including integer precision, exponent
/// spelling, duplicate keys, string escapes and comment contents.
struct JSONLexeme {
    enum Kind { case symbol, string, value, comment }
    let kind: Kind
    let raw: String
    let range: NSRange
}

final class JSONStructureNode: NSObject {
    enum Kind { case object, array, string, number, bool, null }
    let key: String
    let kind: Kind
    let rawValue: String
    let sourceRange: NSRange
    let children: [JSONStructureNode]
    var isContainer: Bool { kind == .object || kind == .array }
    var summary: String {
        switch kind {
        case .object: return "{ \(children.count) 个字段 }"
        case .array: return "[ \(children.count) 项 ]"
        default: return rawValue
        }
    }
    init(key: String, kind: Kind, rawValue: String, sourceRange: NSRange, children: [JSONStructureNode] = []) {
        self.key = key; self.kind = kind; self.rawValue = rawValue; self.sourceRange = sourceRange; self.children = children
    }
    static func parse(_ text: String, allowComments: Bool) throws -> JSONStructureNode {
        try JSONTokenParser(text, allowComments: allowComments, maximumLength: 2_000_000, maximumNodes: 10_000).parse()
    }
}

/// A bounded recursive-descent validator. It never stores JSON as a dictionary
/// and never parses numbers as Double/NSNumber.
final class JSONTokenParser {
    static let maximumLength = 2_000_000
    static let maximumNodes = 100_000
    static let maximumDepth = 128
    private let source: NSString
    private let cancelled: () -> Bool

    let tokens: [JSONLexeme]
    private let semantic: [JSONLexeme]
    private let allowComments: Bool
    private let maximumNodes: Int
    private var position = 0, nodes = 0

    init(_ text: String, allowComments: Bool, maximumLength: Int = JSONTokenParser.maximumLength,
         maximumNodes: Int = JSONTokenParser.maximumNodes, cancelled: @escaping () -> Bool = { false }) throws {
        self.source = text as NSString; self.cancelled = cancelled
        if cancelled() { throw CancellationError() }
        guard text.utf16.count <= maximumLength else { throw TextFeatureError.invalidJSON("JSON 结构或格式化文本超过处理上限。") }
        self.allowComments = allowComments; self.maximumNodes = maximumNodes
        let units = Array(text.utf16), ns = text as NSString
        var output: [JSONLexeme] = [], index = 0
        func fail(_ detail: String) -> TextFeatureError { JSONTokenParser.failure(detail, source: ns, offset: index) }
        func append(_ kind: JSONLexeme.Kind, _ start: Int) { output.append(JSONLexeme(kind: kind, raw: ns.substring(with: NSRange(location: start, length: index - start)), range: NSRange(location: start, length: index - start))) }
        while index < units.count {
            if index % 512 == 0 && cancelled() { throw CancellationError() }
            let c = units[index]
            if [9, 10, 13, 32].contains(c) { index += 1; continue }
            let start = index
            if [123, 125, 91, 93, 44, 58].contains(c) { index += 1; append(.symbol, start); continue }
            if c == 34 {
                index += 1; var closed = false
                while index < units.count {
                    if index % 512 == 0 && cancelled() { throw CancellationError() }
                    let value = units[index]; index += 1
                    if value == 34 { closed = true; break }
                    if value < 32 { throw fail("字符串含未转义控制字符。") }
                    if value == 92 {
                        guard index < units.count else { throw fail("字符串转义不完整。") }
                        let escape = units[index]; index += 1
                        if escape == 117 {
                            guard index + 4 <= units.count, units[index..<(index + 4)].allSatisfy({ (48...57).contains($0) || (65...70).contains($0) || (97...102).contains($0) }) else { throw fail("Unicode 转义无效。") }
                            index += 4
                        } else if ![34, 92, 47, 98, 102, 110, 114, 116].contains(escape) { throw fail("字符串转义无效。") }
                    }
                }
                guard closed else { throw fail("字符串未闭合。") }; append(.string, start); continue
            }
            if c == 47 {
                guard allowComments, index + 1 < units.count else { throw fail("标准 JSON 不接受注释。") }
                if units[index + 1] == 47 {
                    index += 2; while index < units.count && units[index] != 10 && units[index] != 13 { if index % 512 == 0 && cancelled() { throw CancellationError() }; index += 1 }
                } else if units[index + 1] == 42 {
                    index += 2
                    while index + 1 < units.count && !(units[index] == 42 && units[index + 1] == 47) { if index % 512 == 0 && cancelled() { throw CancellationError() }; index += 1 }
                    guard index + 1 < units.count else { throw fail("块注释未闭合。") }; index += 2
                } else { throw fail("注释无效。") }
                append(.comment, start); continue
            }
            while index < units.count && ![9, 10, 13, 32, 123, 125, 91, 93, 44, 58, 47].contains(units[index]) { if index % 512 == 0 && cancelled() { throw CancellationError() }; index += 1 }
            guard index > start else { throw fail("无法识别的字符。") }
            let value = ns.substring(with: NSRange(location: start, length: index - start))
            let number = value.range(of: #"^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$"#, options: .regularExpression) != nil
            guard number || ["true", "false", "null"].contains(value) else { throw fail("值无效：\(String(value.prefix(40)))") }
            append(.value, start)
        }
        tokens = output; semantic = output.filter { $0.kind != .comment }
    }

    func parse() throws -> JSONStructureNode {
        position = 0; nodes = 0
        let node = try value(key: "根节点", depth: 0)
        guard position == semantic.count else { throw error("根值之后有多余内容。") }
        return node
    }
    private func error(_ detail: String) -> TextFeatureError {
        Self.failure(detail, source: source, offset: position < semantic.count ? semantic[position].range.location : source.length)
    }
    private static func failure(_ detail: String, source: NSString, offset: Int) -> TextFeatureError {
        let prefix = source.substring(to: min(max(0, offset), source.length))
        let lines = prefix.components(separatedBy: "\n")
        return .invalidJSON("第 \(lines.count) 行，第 \((lines.last ?? "").utf16.count + 1) 列：" + detail)
    }
    private func consume(_ spelling: String) -> Bool {
        if position < semantic.count && semantic[position].raw == spelling { position += 1; return true }
        return false
    }
    private func value(key: String, depth: Int) throws -> JSONStructureNode {
        if cancelled() { throw CancellationError() }
        guard depth <= Self.maximumDepth, nodes < maximumNodes else { throw error("嵌套超过 128 层或节点超过 \(maximumNodes) 个。") }
        guard position < semantic.count else { throw error("缺少值。") }
        nodes += 1
        let token = semantic[position]; position += 1
        if token.raw == "{" || token.raw == "[" {
            let object = token.raw == "{", close = object ? "}" : "]"
            var children: [JSONStructureNode] = []
            if !consume(close) {
                while true {
                    let childKey: String
                    if object {
                        guard position < semantic.count, semantic[position].kind == .string else { throw error("对象字段名需要双引号。") }
                        let keyToken = semantic[position]; position += 1
                        childKey = Self.decodeString(keyToken.raw)
                        guard consume(":") else { throw error("字段名后缺少冒号。") }
                    } else { childKey = "[\(children.count)]" }
                    children.append(try value(key: childKey, depth: depth + 1))
                    if consume(close) { break }
                    guard consume(",") else { throw error("值之间缺少逗号或容器没有闭合。") }
                    if consume(close) {
                        guard allowComments else { throw error("标准 JSON 不接受尾逗号。") }
                        break
                    }
                }
            }
            let end = semantic[position - 1].range
            return JSONStructureNode(key: key, kind: object ? .object : .array, rawValue: token.raw, sourceRange: NSRange(location: token.range.location, length: NSMaxRange(end) - token.range.location), children: children)
        }
        let kind: JSONStructureNode.Kind
        if token.kind == .string { kind = .string }
        else if token.kind != .value { throw error("需要一个 JSON 值。") }
        else if token.raw == "null" { kind = .null }
        else if token.raw == "true" || token.raw == "false" { kind = .bool }
        else { kind = .number }
        return JSONStructureNode(key: key, kind: kind, rawValue: token.raw, sourceRange: token.range)
    }
    private static func decodeString(_ token: String) -> String {
        if let data = ("[" + token + "]").data(using: .utf8), let result = try? JSONSerialization.jsonObject(with: data) as? [String], let value = result.first { return value }
        return String(token.dropFirst().dropLast())
    }

    /// Validation, formatting and the structure view share this lexer/parser.
    /// Formatting writes original token spelling rather than deserializing values.
    func formatted(indentWidth: Int = 2, compactArrays: Bool = false,
                   appendFinalNewline: Bool = false, preserveFinalNewline: Bool = false) throws -> String {
        _ = try parse()
        let width = indentWidth == 4 ? 4 : 2
        var compact = Set<Int>()
        if compactArrays {
            var start: Int?
            for (index, token) in tokens.enumerated() {
                if cancelled() { throw CancellationError() }
                if token.raw == "[" { start = index }
                else if token.raw == "]", let begin = start {
                    let values = tokens[(begin + 1)..<index]
                    if values.allSatisfy({ $0.kind == .value || $0.kind == .string || $0.raw == "," }),
                       values.filter({ $0.raw != "," }).count <= 8,
                       values.reduce(2, { $0 + $1.raw.utf16.count + ($1.raw == "," ? 1 : 0) }) <= 60 { compact.insert(begin) }
                    start = nil
                } else if token.raw == "{" || token.kind == .comment { start = nil }
            }
        }
        var output = "", length = 0, depth = 0, lineStart = true
        var containers: [Bool] = [], previousSemantic = ""
        func newline() {
            if !lineStart { output += "\n"; length += 1 }
            lineStart = true
        }
        func write(_ raw: String, space: Bool = false) throws {
            if lineStart { output += String(repeating: " ", count: depth * width); length += depth * width; lineStart = false }
            else if space && output.last != " " { output += " "; length += 1 }
            output += raw; length += raw.utf16.count
            guard length <= 4_000_000 else { throw TextFeatureError.invalidJSON("格式化输出过大，请缩小内容。") }
        }
        for (index, token) in tokens.enumerated() {
            if cancelled() { throw CancellationError() }
            if token.kind == .comment {
                let previous = index > 0 ? tokens[index - 1] : nil
                let sameLine = previous.map {
                    !source.substring(with: NSRange(location: NSMaxRange($0.range), length: token.range.location - NSMaxRange($0.range))).contains("\n")
                } ?? false
                if !sameLine { newline() }
                try write(token.raw, space: sameLine)
                if token.raw.hasPrefix("//") || !sameLine { newline() }
                continue
            }
            switch token.raw {
            case "{", "[":
                if previousSemantic == "{" || previousSemantic == "[", containers.last != true { newline() }
                try write(token.raw)
                containers.append(token.raw == "[" && compact.contains(index)); depth += 1
            case "}", "]":
                let wasCompact = containers.removeLast(); depth -= 1
                let previous = index > 0 ? tokens[index - 1] : nil
                if !wasCompact && !(previous?.raw == "{" || previous?.raw == "[") { newline() }
                try write(token.raw)
            case ",":
                try write(",")
                // A trailing comment stays attached to its original preceding value.
                let trailingComment = index + 1 < tokens.count && tokens[index + 1].kind == .comment &&
                    !source.substring(with: NSRange(location: NSMaxRange(token.range), length: tokens[index + 1].range.location - NSMaxRange(token.range))).contains("\n")
                if containers.last == true { try write(" ") }
                else if !trailingComment { newline() }
            case ":": try write(": ")
            default:
                if previousSemantic == "{" || previousSemantic == "[", containers.last != true { newline() }
                let afterBlockComment = index > 0 && tokens[index - 1].kind == .comment && !lineStart
                try write(token.raw, space: afterBlockComment)
            }
            previousSemantic = token.raw
        }
        // A final line comment can have forced a newline. Keep it only if requested
        // or present in the source; the lexical comment content remains untouched.
        if output.last == "\n" { output.removeLast() }
        if appendFinalNewline || (preserveFinalNewline && source.length > 0 && [10, 13].contains(source.character(at: source.length - 1))) { output += "\n" }
        return output
    }
}
