import AppKit
import Foundation

struct MermaidFlowNode: Equatable {
    let id: String
    var label: String
    var shape: MermaidFlowShape
}

enum MermaidFlowShape: Equatable { case rectangle, rounded, diamond, circle, subroutine }

struct MermaidFlowEdge: Equatable {
    let from: String
    let to: String
    let label: String
    let dashed: Bool
    var thick = false
    var directed = true
}

struct MermaidFlowSubgraph: Equatable {
    let id: String
    let title: String
    var nodeIDs: [String]
}

struct MermaidFlowchartDiagram: Equatable {
    let direction: String
    let nodes: [MermaidFlowNode]
    let edges: [MermaidFlowEdge]
    var subgraphs: [MermaidFlowSubgraph] = []
}

struct MermaidFlowConnection {
    let edge: MermaidFlowEdge
    let points: [NSPoint]
}

struct MermaidFlowSubgraphBox {
    let subgraph: MermaidFlowSubgraph
    let rect: NSRect
}

struct MermaidFlowLayout {
    let size: NSSize
    let bounds: [String: NSRect]
    let connections: [MermaidFlowConnection]
    var subgraphs: [MermaidFlowSubgraphBox] = []
}

enum MermaidFlowchartError: LocalizedError {
    case syntax(line: Int, reason: String)
    case limit(String)
    var errorDescription: String? {
        switch self {
        case .syntax(let line, let reason): return "第 \(line) 行：\(reason)"
        case .limit(let reason): return reason
        }
    }
}

/// Offline Mermaid flowchart subset. Unsupported syntax and oversized diagrams
/// fail explicitly so the reader can retain the original source without lying
/// about arrow meaning, node shape or direction.
enum MermaidFlowchart {
    static let maximumNodes = 100, maximumEdges = 200, maximumSubgraphs = 24
    static let maximumSourceLength = 32_000, maximumLines = 1_000, maximumLabelLength = 2_000
    static let maximumWidth: CGFloat = 4096, maximumHeight: CGFloat = 8192, maximumPixels: CGFloat = 16_777_216
    private struct ParsedNode { let value: MermaidFlowNode; let defined: Bool }
    private static let reserved = Set(["classdef", "class", "style", "linkstyle", "click", "direction", "acctitle", "accdescr"])

    static func parse(_ source: String) throws -> MermaidFlowchartDiagram {
        guard !source.isEmpty else { throw MermaidFlowchartError.limit("流程图内容不能为空。") }
        guard source.utf16.count <= maximumSourceLength else { throw MermaidFlowchartError.limit("流程图源码超过 \(maximumSourceLength) 个 UTF-16 单元。") }
        let normalized = source.trimmingCharacters(in: CharacterSet(charactersIn: "\u{FEFF}"))
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        guard lines.count <= maximumLines else { throw MermaidFlowchartError.limit("流程图超过 \(maximumLines) 行（含空行和注释）。") }
        var direction: String?, nodes: [MermaidFlowNode] = [], indexes: [String: Int] = [:], edges: [MermaidFlowEdge] = []
        var subgraphs: [MermaidFlowSubgraph] = []
        var subgraphStack: [Int] = []

        func add(_ parsed: ParsedNode) throws {
            if let index = indexes[parsed.value.id] {
                if parsed.defined { nodes[index] = parsed.value }
            } else {
                guard nodes.count < maximumNodes else { throw MermaidFlowchartError.limit("流程图节点超过 \(maximumNodes) 个。") }
                indexes[parsed.value.id] = nodes.count
                nodes.append(parsed.value)
            }
            for sgIndex in subgraphStack {
                if !subgraphs[sgIndex].nodeIDs.contains(parsed.value.id) {
                    subgraphs[sgIndex].nodeIDs.append(parsed.value.id)
                }
            }
        }

        for (index, raw) in lines.enumerated() {
            let number = index + 1
            let trimmedLine = raw.trimmingCharacters(in: .whitespaces)
            if trimmedLine.contains("%%{") { throw MermaidFlowchartError.syntax(line: number, reason: "不支持 Mermaid 配置指令。") }
            if trimmedLine.isEmpty || trimmedLine.hasPrefix("%%") { continue }
            let uncommented: String
            if let commentRange = findComment(in: trimmedLine) {
                uncommented = String(trimmedLine[..<commentRange]).trimmingCharacters(in: .whitespaces)
            } else {
                uncommented = trimmedLine
            }
            if uncommented.isEmpty { continue }

            let statements = try splitStatements(uncommented, line: number)
            for statement in statements {
                let line = statement.trimmingCharacters(in: .whitespaces)
                if line.isEmpty { continue }
                if direction == nil {
                    let words = line.split(whereSeparator: { $0.isWhitespace })
                    guard words.count == 2, ["flowchart", "graph"].contains(words[0].lowercased()), ["TD", "TB", "BT", "LR", "RL"].contains(words[1].uppercased()) else {
                        throw MermaidFlowchartError.syntax(line: number, reason: "图必须以 flowchart 或 graph TD/TB/BT/LR/RL 开头。")
                    }
                    direction = words[1].uppercased() == "TB" ? "TD" : words[1].uppercased()
                    continue
                }
                let firstWord = line.split(whereSeparator: { $0.isWhitespace }).first.map { String($0).lowercased() } ?? ""
                if firstWord == "subgraph" {
                    guard subgraphStack.count < 6, subgraphs.count < maximumSubgraphs else {
                        throw MermaidFlowchartError.limit("流程图子图数量或嵌套层级超出上限。")
                    }
                    let rest = String(line.dropFirst("subgraph".count)).trimmingCharacters(in: .whitespaces)
                    let parsedSG = try parseSubgraphHeader(rest, index: subgraphs.count + 1, line: number)
                    if subgraphs.contains(where: { $0.id == parsedSG.id }) || indexes[parsedSG.id] != nil {
                        throw MermaidFlowchartError.syntax(line: number, reason: "子图标识与已有节点或子图重复。")
                    }
                    subgraphs.append(parsedSG)
                    subgraphStack.append(subgraphs.count - 1)
                    continue
                }
                if firstWord == "end" && line.lowercased() == "end" {
                    guard !subgraphStack.isEmpty else {
                        throw MermaidFlowchartError.syntax(line: number, reason: "end 缺少匹配的 subgraph。")
                    }
                    _ = subgraphStack.popLast()
                    continue
                }
                if reserved.contains(firstWord) {
                    throw MermaidFlowchartError.syntax(line: number, reason: "暂不支持样式、交互或局部方向指令。")
                }
                let text = line as NSString
                var cursor = 0
                var from = try node(text, &cursor, line: number)
                skipSpaces(text, &cursor)
                if cursor == text.length {
                    try add(from)
                    continue
                }
                var parsedAnyEdge = false
                while cursor < text.length {
                    let token: String
                    if let found = ["-.->", "==>", "-->", "---"].first(where: { starts(text, cursor, $0) }) {
                        token = found
                        cursor += found.utf16.count
                    } else {
                        throw MermaidFlowchartError.syntax(line: number, reason: "连线仅支持 -->、---、-.-> 和 ==>。")
                    }
                    skipSpaces(text, &cursor)
                    var label = ""
                    if cursor < text.length && text.character(at: cursor) == 124 {
                        let remainder = NSRange(location: cursor + 1, length: text.length - cursor - 1)
                        let close = text.range(of: "|", options: [], range: remainder)
                        guard close.location != NSNotFound else {
                            throw MermaidFlowchartError.syntax(line: number, reason: "连线标签缺少右侧 |。")
                        }
                        label = text.substring(with: NSRange(location: cursor + 1, length: close.location - cursor - 1))
                        try checkLabel(label, line: number)
                        cursor = close.location + 1
                    }
                    let to = try node(text, &cursor, line: number)
                    skipSpaces(text, &cursor)
                    try add(from)
                    try add(to)
                    guard edges.count < maximumEdges else {
                        throw MermaidFlowchartError.limit("流程图连线超过 \(maximumEdges) 条。")
                    }
                    edges.append(MermaidFlowEdge(from: from.value.id, to: to.value.id, label: label,
                                                 dashed: token == "-.->", thick: token == "==>", directed: token != "---"))
                    from = to
                    parsedAnyEdge = true
                }
                if !parsedAnyEdge {
                    throw MermaidFlowchartError.syntax(line: number, reason: "无法解析流程图语句。")
                }
            }
        }
        guard subgraphStack.isEmpty else {
            throw MermaidFlowchartError.syntax(line: lines.count, reason: "subgraph 缺少闭合的 end。")
        }
        guard let direction else { throw MermaidFlowchartError.limit("缺少 flowchart 或 graph 头部。") }
        guard !nodes.isEmpty else { throw MermaidFlowchartError.limit("流程图需要至少一个节点。") }
        return MermaidFlowchartDiagram(direction: direction, nodes: nodes, edges: edges, subgraphs: subgraphs)
    }

    private static func findComment(in line: String) -> String.Index? {
        var inQuote = false
        var bracketDepth = 0
        var i = line.startIndex
        while i < line.endIndex {
            let c = line[i]
            if c == "\"" { inQuote.toggle() }
            else if !inQuote {
                if c == "[" || c == "(" || c == "{" { bracketDepth += 1 }
                else if (c == "]" || c == ")" || c == "}") && bracketDepth > 0 { bracketDepth -= 1 }
                else if c == "%" && bracketDepth == 0 {
                    let next = line.index(after: i)
                    if next < line.endIndex && line[next] == "%" { return i }
                }
            }
            i = line.index(after: i)
        }
        return nil
    }

    private static func splitStatements(_ line: String, line number: Int) throws -> [String] {
        guard line.contains(";") else { return [line] }
        var parts: [String] = []
        var current = ""
        var inQuote = false
        var inPipe = false
        var bracketDepth = 0
        for ch in line {
            if ch == "\"" {
                inQuote.toggle()
                current.append(ch)
            } else if !inQuote {
                if ch == "|" && bracketDepth == 0 {
                    inPipe.toggle()
                    current.append(ch)
                } else if !inPipe && (ch == "[" || ch == "(" || ch == "{") {
                    bracketDepth += 1
                    current.append(ch)
                } else if !inPipe && (ch == "]" || ch == ")" || ch == "}") {
                    if bracketDepth > 0 { bracketDepth -= 1 }
                    current.append(ch)
                } else if ch == ";" && bracketDepth == 0 && !inPipe {
                    let trimmed = current.trimmingCharacters(in: .whitespaces)
                    if trimmed.isEmpty {
                        throw MermaidFlowchartError.syntax(line: number, reason: "分号语句不能为空。")
                    }
                    parts.append(trimmed)
                    current = ""
                } else {
                    current.append(ch)
                }
            } else {
                current.append(ch)
            }
        }
        let tail = current.trimmingCharacters(in: .whitespaces)
        if !tail.isEmpty { parts.append(tail) }
        return parts
    }

    private static func parseSubgraphHeader(_ rest: String, index: Int, line: Int) throws -> MermaidFlowSubgraph {
        guard !rest.isEmpty else {
            throw MermaidFlowchartError.syntax(line: line, reason: "subgraph 需要标题或标识。")
        }
        if rest.hasPrefix("\"") && rest.hasSuffix("\"") && rest.count >= 2 {
            let title = String(rest.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            guard !title.isEmpty else { throw MermaidFlowchartError.syntax(line: line, reason: "subgraph 标题不能为空。") }
            try checkLabel(title, line: line)
            return MermaidFlowSubgraph(id: "__sg_\(index)", title: title, nodeIDs: [])
        }
        if let openBracket = rest.firstIndex(of: "["), rest.hasSuffix("]") {
            let rawID = String(rest[..<openBracket]).trimmingCharacters(in: .whitespaces)
            var title = String(rest[rest.index(after: openBracket)..<rest.index(before: rest.endIndex)]).trimmingCharacters(in: .whitespaces)
            if title.hasPrefix("\"") && title.hasSuffix("\"") && title.count >= 2 {
                title = String(title.dropFirst().dropLast())
            }
            let id = rawID.isEmpty ? "__sg_\(index)" : rawID
            guard id.hasPrefix("__sg_") || isValidIdentifier(id) else {
                throw MermaidFlowchartError.syntax(line: line, reason: "subgraph 标识格式无效。")
            }
            try checkLabel(title, line: line)
            return MermaidFlowSubgraph(id: id, title: title.isEmpty ? id : title, nodeIDs: [])
        }
        try checkLabel(rest, line: line)
        let id = isValidIdentifier(rest) ? rest : "__sg_\(index)"
        return MermaidFlowSubgraph(id: id, title: rest, nodeIDs: [])
    }

    private static func isValidIdentifier(_ id: String) -> Bool {
        !id.isEmpty && id.utf16.count <= maximumLabelLength
            && id.first != "-" && id.first != "." && id.last != "-" && id.last != "."
            && !id.contains("--")
            && id.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "_.-".unicodeScalars.contains($0) }
    }

    /// Logical coordinates are flipped (top-left origin) in both layout and
    /// NSImage rendering. Direction therefore controls actual positions.
    static func layout(_ diagram: MermaidFlowchartDiagram, fontSize: CGFloat = 14) throws -> MermaidFlowLayout {
        guard fontSize.isFinite, fontSize > 0, fontSize <= 48,
              !diagram.nodes.isEmpty, diagram.nodes.count <= maximumNodes,
              diagram.edges.count <= maximumEdges, ["TD", "TB", "BT", "LR", "RL"].contains(diagram.direction) else {
            throw MermaidFlowchartError.limit("流程图排版参数无效或超限。")
        }
        let horizontal = diagram.direction == "LR" || diagram.direction == "RL"
        let reversed = diagram.direction == "BT" || diagram.direction == "RL"
        let hasSubgraphs = !diagram.subgraphs.filter({ !$0.nodeIDs.isEmpty }).isEmpty
        let width = max(148, fontSize * 10 + 32), height = max(64, fontSize * 2.8 + 24)
        let gap = max(54, fontSize * 3.4) + (hasSubgraphs ? 22 : 0)
        let gutter: CGFloat = hasSubgraphs ? 56 : 36
        let count = CGFloat(diagram.nodes.count)
        let hasLoops = diagram.edges.contains { $0.from == $0.to }
        let size = NSSize(
            width: horizontal
                ? gutter * 2 + count * width + max(0, count - 1) * gap + (hasLoops ? 60 : 0)
                : gutter * 2 + width + (hasSubgraphs ? 210 : 180),
            height: horizontal
                ? gutter * 2 + height + (hasSubgraphs ? 136 : 100)
                : gutter * 2 + count * height + max(0, count - 1) * gap + (hasSubgraphs ? 28 : 0)
        )
        guard size.width <= maximumWidth, size.height <= maximumHeight, size.width * size.height <= maximumPixels else {
            throw MermaidFlowchartError.limit("流程图渲染超过 4096×8192 或 1600 万像素预算，保留源码。")
        }
        var bounds: [String: NSRect] = [:]
        for (index, node) in diagram.nodes.enumerated() {
            guard bounds[node.id] == nil else { throw MermaidFlowchartError.limit("流程图节点标识重复。") }
            let position = CGFloat(reversed ? diagram.nodes.count - 1 - index : index)
            bounds[node.id] = NSRect(
                x: horizontal ? gutter + position * (width + gap) : gutter + (hasSubgraphs ? 105 : 90),
                y: horizontal ? gutter + (hasSubgraphs ? 66 : 50) : gutter + (hasSubgraphs ? 16 : 0) + position * (height + gap),
                width: width,
                height: height
            )
        }
        var subgraphBoxes: [MermaidFlowSubgraphBox] = []
        for (sgIdx, sg) in diagram.subgraphs.enumerated() {
            let rects = sg.nodeIDs.compactMap { bounds[$0] }
            guard let first = rects.first else { continue }
            var union = rects.dropFirst().reduce(first) { $0.union($1) }
            let padX = CGFloat(18 + (sgIdx % 2) * 4)
            union = NSRect(
                x: max(12, union.minX - padX),
                y: max(12, union.minY - 30),
                width: min(size.width - 24, union.width + padX * 2),
                height: min(size.height - 24, union.height + 44)
            )
            subgraphBoxes.append(MermaidFlowSubgraphBox(subgraph: sg, rect: union))
        }
        var connections: [MermaidFlowConnection] = []
        for edge in diagram.edges {
            guard let from = bounds[edge.from], let to = bounds[edge.to] else { throw MermaidFlowchartError.limit("流程图连线引用了不存在的节点。") }
            let points: [NSPoint]
            if edge.from == edge.to {
                let upper = NSPoint(x: from.maxX, y: from.minY + from.height * 0.25)
                let lower = NSPoint(x: from.maxX, y: from.minY + from.height * 0.75)
                points = [upper, NSPoint(x: upper.x + 44, y: upper.y), NSPoint(x: lower.x + 44, y: lower.y), lower]
            } else if horizontal {
                let sign: CGFloat = to.midX > from.midX ? 1 : -1
                points = [NSPoint(x: from.midX + sign * from.width / 2, y: from.midY), NSPoint(x: to.midX - sign * to.width / 2, y: to.midY)]
            } else {
                let sign: CGFloat = to.midY > from.midY ? 1 : -1
                points = [NSPoint(x: from.midX, y: from.midY + sign * from.height / 2), NSPoint(x: to.midX, y: to.midY - sign * to.height / 2)]
            }
            connections.append(MermaidFlowConnection(edge: edge, points: points))
        }
        return MermaidFlowLayout(size: size, bounds: bounds, connections: connections, subgraphs: subgraphBoxes)
    }

    static func render(_ source: String, fontSize: CGFloat = 14, dark: Bool = false) throws -> NSImage {
        let diagram = try parse(source), layout = try layout(diagram, fontSize: fontSize)
        let image = NSImage(size: layout.size, flipped: true) { _ in
            let background = NSColor(srgbRed: dark ? 44.0 / 255 : 249.0 / 255, green: dark ? 47.0 / 255 : 250.0 / 255, blue: dark ? 52.0 / 255 : 252.0 / 255, alpha: 1)
            let cardBorder = NSColor(srgbRed: dark ? 74.0 / 255 : 220.0 / 255, green: dark ? 78.0 / 255 : 225.0 / 255, blue: dark ? 86.0 / 255 : 233.0 / 255, alpha: 1)
            let foreground = NSColor(srgbRed: dark ? 228.0 / 255 : 23.0 / 255, green: dark ? 230.0 / 255 : 37.0 / 255, blue: dark ? 234.0 / 255 : 59.0 / 255, alpha: 1)
            let panel = NSColor(srgbRed: dark ? 56.0 / 255 : 237.0 / 255, green: dark ? 60.0 / 255 : 241.0 / 255, blue: dark ? 67.0 / 255 : 247.0 / 255, alpha: 1)
            let subgraphFill = NSColor(srgbRed: dark ? 50.0 / 255 : 243.0 / 255, green: dark ? 54.0 / 255 : 246.0 / 255, blue: dark ? 61.0 / 255 : 251.0 / 255, alpha: 1)
            let accent = NSColor(srgbRed: dark ? 136.0 / 255 : 31.0 / 255, green: dark ? 200.0 / 255 : 96.0 / 255, blue: dark ? 1 : 189.0 / 255, alpha: 1)
            let mutedBorder = accent.withAlphaComponent(dark ? 0.55 : 0.45)
            let cardPath = NSBezierPath(roundedRect: NSRect(origin: .zero, size: layout.size).insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
            background.setFill(); cardPath.fill()
            cardBorder.setStroke(); cardPath.lineWidth = 1; cardPath.stroke()
            cardPath.addClip()
            for box in layout.subgraphs {
                let sgPath = NSBezierPath(roundedRect: box.rect, xRadius: 10, yRadius: 10)
                subgraphFill.setFill(); sgPath.fill()
                sgPath.lineWidth = 1.2
                sgPath.setLineDash([6, 4], count: 2, phase: 0)
                mutedBorder.setStroke(); sgPath.stroke()
                let titleStyle = NSMutableParagraphStyle(); titleStyle.alignment = .left; titleStyle.lineBreakMode = .byTruncatingTail
                let titleRect = NSRect(x: box.rect.minX + 12, y: box.rect.minY + 6, width: max(40, box.rect.width - 24), height: 20)
                (box.subgraph.title as NSString).draw(in: titleRect, withAttributes: [
                    .font: NSFont.systemFont(ofSize: max(11, fontSize - 1), weight: .semibold),
                    .foregroundColor: accent,
                    .paragraphStyle: titleStyle
                ])
            }
            for connection in layout.connections {
                let path = NSBezierPath(); path.move(to: connection.points[0])
                for point in connection.points.dropFirst() { path.line(to: point) }
                path.lineWidth = connection.edge.thick ? 2.8 : 1.8
                if connection.edge.dashed { path.setLineDash([5, 3], count: 2, phase: 0) }
                accent.setStroke(); path.stroke()
                if connection.edge.directed, let tip = connection.points.last {
                    let start = connection.points[connection.points.count - 2], angle = atan2(tip.y - start.y, tip.x - start.x)
                    let arrow = NSBezierPath(); arrow.move(to: tip)
                    arrow.line(to: NSPoint(x: tip.x - cos(angle - .pi / 6) * 11, y: tip.y - sin(angle - .pi / 6) * 11))
                    arrow.line(to: NSPoint(x: tip.x - cos(angle + .pi / 6) * 11, y: tip.y - sin(angle + .pi / 6) * 11)); arrow.close()
                    accent.setFill(); arrow.fill()
                }
                if !connection.edge.label.isEmpty {
                    let start = connection.points[0], end = connection.points[connection.points.count - 1]
                    let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineBreakMode = .byTruncatingTail
                    let rect = NSRect(x: (start.x + end.x) / 2 - 78, y: (start.y + end.y) / 2 - 23, width: 156, height: 22)
                    background.setFill(); rect.fill()
                    (connection.edge.label as NSString).draw(in: rect, withAttributes: [.font: NSFont.systemFont(ofSize: max(10, fontSize - 1)), .foregroundColor: foreground, .paragraphStyle: style])
                }
            }
            for node in diagram.nodes {
                guard let rect = layout.bounds[node.id] else { continue }
                let path: NSBezierPath
                switch node.shape {
                case .diamond:
                    path = NSBezierPath(); path.move(to: NSPoint(x: rect.midX, y: rect.minY)); path.line(to: NSPoint(x: rect.maxX, y: rect.midY)); path.line(to: NSPoint(x: rect.midX, y: rect.maxY)); path.line(to: NSPoint(x: rect.minX, y: rect.midY)); path.close()
                case .circle: path = NSBezierPath(ovalIn: rect)
                case .rounded: path = NSBezierPath(roundedRect: rect, xRadius: 14, yRadius: 14)
                case .rectangle, .subroutine: path = NSBezierPath(rect: rect)
                }
                panel.setFill(); path.fill(); accent.setStroke(); path.lineWidth = 1; path.stroke()
                if node.shape == .subroutine { NSBezierPath(rect: rect.insetBy(dx: 6, dy: 6)).stroke() }
                let style = NSMutableParagraphStyle(); style.alignment = .center; style.lineBreakMode = .byTruncatingTail
                let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: fontSize), .foregroundColor: foreground, .paragraphStyle: style]
                let available = rect.insetBy(dx: node.shape == .diamond ? 32 : 12, dy: 10)
                let label = node.label.replacingOccurrences(of: "<br/>", with: "\n").replacingOccurrences(of: "<br>", with: "\n") as NSString
                let measured = label.boundingRect(with: available.size, options: [.usesLineFragmentOrigin], attributes: attributes).height
                label.draw(in: NSRect(x: available.minX, y: max(available.minY, rect.midY - measured / 2), width: available.width, height: min(available.height, measured + 2)), withAttributes: attributes)
            }
            return true
        }
        image.accessibilityDescription = "Mermaid 流程图：\(diagram.nodes.count) 个节点，\(diagram.edges.count) 条连线"
        return image
    }

    private static func node(_ source: NSString, _ cursor: inout Int, line: Int) throws -> ParsedNode {
        skipSpaces(source, &cursor); let start = cursor
        while cursor < source.length {
            let unit = source.character(at: cursor)
            if [9, 32, 91, 40, 123].contains(unit) || ["-->", "---", "-.->", "==>"].contains(where: { starts(source, cursor, $0) }) { break }
            cursor += 1
        }
        let id = source.substring(with: NSRange(location: start, length: cursor - start))
        guard isValidIdentifier(id) else {
            throw MermaidFlowchartError.syntax(line: line, reason: "节点标识只能包含 Unicode 字母、数字、下划线、点或连字符。")
        }
        var shape = MermaidFlowShape.rectangle, label = id, defined = false
        if cursor < source.length && [91, 40, 123].contains(source.character(at: cursor)) {
            defined = true
            if ["[/", "[\\", "([", "{{"].contains(where: { starts(source, cursor, $0) }) {
                throw MermaidFlowchartError.syntax(line: line, reason: "暂不支持这种节点形状，请查看源码。")
            }
            let close: String
            if starts(source, cursor, "[[") { shape = .subroutine; close = "]]"; cursor += 2 }
            else if starts(source, cursor, "((") { shape = .circle; close = "))"; cursor += 2 }
            else {
                let opener = source.character(at: cursor)
                shape = opener == 91 ? .rectangle : opener == 40 ? .rounded : .diamond
                close = opener == 91 ? "]" : opener == 40 ? ")" : "}"; cursor += 1
            }
            let end = source.range(of: close, options: [], range: NSRange(location: cursor, length: source.length - cursor))
            guard end.location != NSNotFound else { throw MermaidFlowchartError.syntax(line: line, reason: "节点标签缺少右括号。") }
            label = source.substring(with: NSRange(location: cursor, length: end.location - cursor)); try checkLabel(label, line: line)
            if label.hasPrefix("\"") && label.hasSuffix("\"") && label.count >= 2 { label = String(label.dropFirst().dropLast()) }
            cursor = end.location + close.utf16.count
        }
        return ParsedNode(value: MermaidFlowNode(id: id, label: label, shape: shape), defined: defined)
    }
    private static func checkLabel(_ label: String, line: Int) throws {
        guard label.utf16.count <= maximumLabelLength else { throw MermaidFlowchartError.syntax(line: line, reason: "节点或连线标签超过 \(maximumLabelLength) 个 UTF-16 单元。") }
    }
    private static func skipSpaces(_ source: NSString, _ cursor: inout Int) { while cursor < source.length && [9, 32].contains(source.character(at: cursor)) { cursor += 1 } }
    private static func starts(_ source: NSString, _ position: Int, _ value: String) -> Bool { position >= 0 && value.utf16.count <= source.length - position && source.substring(with: NSRange(location: position, length: value.utf16.count)) == value }
}
