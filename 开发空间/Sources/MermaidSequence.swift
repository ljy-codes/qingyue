import AppKit
import Foundation

enum SequenceEventKind { case message, note }

struct SequenceParticipant {
    let id: String
    let label: String
    let isActor: Bool
}

struct SequenceEvent {
    let from: String
    let to: String
    let text: String
    let kind: SequenceEventKind
    let dashed: Bool
    /// `>` is a line with no arrowhead; `>>` solid, `)` open, `x` cross.
    let arrow: String
    let placement: String
}

struct SequenceBlock {
    enum Kind: String { case alt, opt, loop }
    let kind: Kind
    let label: String
    let startEvent: Int
    var branches: [(label: String, eventIndex: Int)]
    var endEvent: Int
}

struct SequenceActivation {
    let participant: String
    let startEvent: Int
    var endEvent: Int
    let depth: Int
}

struct SequenceDiagram {
    let participants: [SequenceParticipant]
    let events: [SequenceEvent]
    let autoNumber: Bool
    var blocks: [SequenceBlock] = []
    var activations: [SequenceActivation] = []
}

enum MermaidSequenceError: LocalizedError {
    case syntax(line: Int, reason: String)
    case drawingLimit(String)
    var errorDescription: String? {
        switch self {
        case .syntax(let line, let reason): return line > 0 ? "第 \(line) 行：\(reason)" : reason
        case .drawingLimit(let reason): return reason
        }
    }
}

/// A bounded, offline sequenceDiagram subset. Neither parsing nor drawing
/// interprets HTML, runs script, downloads media, or touches the source file.
enum MermaidSequence {
    static let maximumSourceLength = 32_000
    static let maximumLines = 1_000
    static let maximumParticipants = 20
    static let maximumEvents = 200
    static let maximumBlocks = 40
    static let maximumLabelLength = 2_000
    static let maximumDrawingArea: CGFloat = 24_000_000

    static func parse(_ source: String) throws -> SequenceDiagram {
        var parser = Parser()
        return try parser.parse(source)
    }

    /// Drawing is vector-backed: creating the preview does not preallocate a
    /// huge Retina bitmap. A caller may scale this image to fit a text column,
    /// retaining its full natural size for a horizontally scrollable viewer.
    static func render(_ source: String, fontSize: CGFloat = 14, dark: Bool = false) throws -> NSImage {
        let diagram = try parse(source)
        let plan = try layout(diagram, fontSize: fontSize)
        let palette = Palette(dark: dark)
        let image = NSImage(size: plan.size, flipped: true) { _ in
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let cardRect = NSRect(origin: .zero, size: plan.size).insetBy(dx: 0.5, dy: 0.5)
            let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: 8, yRadius: 8)
            palette.background.setFill()
            cardPath.fill()
            palette.cardBorder.setStroke()
            cardPath.lineWidth = 1
            cardPath.stroke()
            cardPath.addClip()
            let transform = NSAffineTransform()
            transform.translateX(by: plan.translation.x, yBy: plan.translation.y)
            transform.concat()
            for shape in plan.shapes { shape.draw(palette: palette) }
            return true
        }
        image.accessibilityDescription = "Mermaid 时序图：\(diagram.participants.count) 个参与者，\(diagram.events.count) 个事件"
        return image
    }

    struct Layout {
        let size: NSSize
        let translation: NSPoint
        let shapes: [Shape]
        let bounds: NSRect
    }

    enum Tone { case text, muted, accent, panel, note, frameFill, labelPill }
    enum Shape {
        case text(String, NSRect, CGFloat, Bool, NSTextAlignment, Tone)
        case box(NSRect, CGFloat, Tone, Tone)
        case pill(NSRect, CGFloat, Tone)
        case line([NSPoint], CGFloat, Bool, Tone)
        case solidArrow([NSPoint])

        var bounds: NSRect {
            switch self {
            case .text(_, let r, _, _, _, _), .box(let r, _, _, _), .pill(let r, _, _): return r
            case .line(let points, let thickness, _, _):
                return MermaidSequence.pointBounds(points).insetBy(dx: -thickness / 2, dy: -thickness / 2)
            case .solidArrow(let points): return MermaidSequence.pointBounds(points)
            }
        }
        fileprivate func draw(palette: Palette) {
            switch self {
            case .text(let value, let rect, let size, let bold, let alignment, let tone):
                (value as NSString).draw(with: rect, options: [.usesLineFragmentOrigin, .usesFontLeading],
                                        attributes: MermaidSequence.textAttributes(size: size, bold: bold, alignment: alignment, color: palette.color(tone)))
            case .box(let rect, let radius, let fill, let border):
                let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
                palette.color(fill).setFill(); p.fill()
                palette.color(border).setStroke(); p.lineWidth = 1; p.stroke()
            case .pill(let rect, let radius, let fill):
                let p = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
                palette.color(fill).setFill(); p.fill()
            case .line(let points, let width, let dashed, let tone):
                guard let first = points.first else { return }
                let p = NSBezierPath(); p.move(to: first)
                for point in points.dropFirst() { p.line(to: point) }
                p.lineWidth = width; p.lineJoinStyle = .round
                if dashed { p.setLineDash([5, 3], count: 2, phase: 0) }
                palette.color(tone).setStroke(); p.stroke()
            case .solidArrow(let points):
                guard let first = points.first else { return }
                let p = NSBezierPath(); p.move(to: first)
                for point in points.dropFirst() { p.line(to: point) }
                p.close(); palette.accent.setFill(); p.fill()
            }
        }
    }

    static func layout(_ diagram: SequenceDiagram, fontSize rawSize: CGFloat = 14) throws -> Layout {
        guard rawSize.isFinite, rawSize > 0 else { throw MermaidSequenceError.drawingLimit("时序图字号无效。") }
        let fontSize = min(30, max(10, rawSize))
        guard !diagram.participants.isEmpty, diagram.participants.count <= maximumParticipants,
              diagram.events.count <= maximumEvents,
              Set(diagram.participants.map { $0.id }).count == diagram.participants.count else {
            throw MermaidSequenceError.drawingLimit("时序图结构无效或超过绘制数量限制。")
        }
        let headerWidth = max(144, fontSize * 10 + 20)
        let lane = headerWidth + max(42, fontSize * 3)
        let indexes = Dictionary(uniqueKeysWithValues: diagram.participants.enumerated().map { ($0.element.id, $0.offset) })
        func center(_ id: String) throws -> CGFloat {
            guard let i = indexes[id] else { throw MermaidSequenceError.drawingLimit("时序图引用了未知参与者：\(id)") }
            return CGFloat(i) * lane
        }
        var shapes: [Shape] = []
        let headerHeight = diagram.participants.map { p in
            textHeight(p.label, width: headerWidth - 24, size: fontSize, bold: true) + 22 + (p.isActor ? 52 : 0)
        }.max() ?? 44
        let top: CGFloat = 0
        for (i, participant) in diagram.participants.enumerated() {
            let x = CGFloat(i) * lane
            let box = NSRect(x: x - headerWidth / 2, y: top, width: headerWidth, height: headerHeight)
            if !participant.isActor { shapes.append(.box(box, 6, .panel, .muted)) }
            else {
                let head = NSRect(x: x - 7, y: 4, width: 14, height: 14)
                shapes.append(.box(head, 7, .panel, .accent))
                shapes.append(.line([NSPoint(x: x, y: 18), NSPoint(x: x, y: 36)], 1.5, false, .accent))
                shapes.append(.line([NSPoint(x: x - 14, y: 27), NSPoint(x: x + 14, y: 27)], 1.5, false, .accent))
                shapes.append(.line([NSPoint(x: x - 12, y: 49), NSPoint(x: x, y: 36), NSPoint(x: x + 12, y: 49)], 1.5, false, .accent))
            }
            let labelRect = NSRect(x: box.minX + 12, y: participant.isActor ? 56 : 11,
                                   width: headerWidth - 24, height: headerHeight - (participant.isActor ? 62 : 20))
            shapes.append(.text(participant.label, labelRect, fontSize, true, .center, .accent))
        }
        let lifetimeStart = headerHeight + 10
        var y = lifetimeStart + 20
        var number = 0
        var eventShapes: [Shape] = []
        var eventSpans: [(top: CGFloat, arrowY: CGFloat, bottom: CGFloat)] = []
        var blockStartYs: [Int: [CGFloat]] = [:]
        var branchYs: [Int: [(String, CGFloat)]] = [:]
        var blockEndYs: [Int: CGFloat] = [:]

        func arrowHead(x: CGFloat, y: CGFloat, direction: CGFloat, token: String) {
            if token == ">" { return }
            if token == "x" {
                eventShapes.append(.line([NSPoint(x: x - 5, y: y - 5), NSPoint(x: x + 5, y: y + 5)], 1.7, false, .accent))
                eventShapes.append(.line([NSPoint(x: x - 5, y: y + 5), NSPoint(x: x + 5, y: y - 5)], 1.7, false, .accent))
            } else {
                let points = [NSPoint(x: x - direction * 9, y: y - 5), NSPoint(x: x, y: y), NSPoint(x: x - direction * 9, y: y + 5)]
                if token == ")" { eventShapes.append(.line(points, 1.6, false, .accent)) }
                else { eventShapes.append(.solidArrow(points)) }
            }
        }

        for (eventIndex, event) in diagram.events.enumerated() {
            for (blockIdx, block) in diagram.blocks.enumerated() where block.startEvent == eventIndex {
                blockStartYs[blockIdx, default: []].append(y)
                y += 30
            }
            for (blockIdx, block) in diagram.blocks.enumerated() {
                for branch in block.branches where branch.eventIndex == eventIndex {
                    y += 8
                    branchYs[blockIdx, default: []].append((branch.label, y))
                    y += 26
                }
            }
            guard event.text.utf16.count <= maximumLabelLength else { throw MermaidSequenceError.drawingLimit("时序图单条文字超过限制。") }
            let from = try center(event.from), to = try center(event.to)
            let spanTop = y
            var spanArrow = y
            if event.kind == .note {
                var width = min(320, lane - 26)
                let x: CGFloat
                switch event.placement {
                case "left": x = from - width - 18
                case "right": x = from + 18
                default:
                    width = max(headerWidth, abs(to - from) + headerWidth * 0.8)
                    x = (from + to - width) / 2
                }
                let height = textHeight(event.text, width: width - 22, size: fontSize) + 22
                eventShapes.append(.box(NSRect(x: x, y: y, width: width, height: height), 4, .note, .accent))
                eventShapes.append(.text(event.text, NSRect(x: x + 11, y: y + 11, width: width - 22, height: height - 20), fontSize, false, .left, .text))
                spanArrow = y + height / 2
                y += height + 22
            } else {
                number += 1
                let selfMessage = from == to
                let width = selfMessage ? lane - 32 : min(420, abs(to - from) - 24)
                let text = (diagram.autoNumber ? "\(number). " : "") + event.text
                let height = textHeight(text, width: width, size: fontSize)
                let x = selfMessage ? from + 12 : (from + to - width) / 2
                eventShapes.append(.text(text, NSRect(x: x, y: y, width: width, height: height), fontSize, false, .center, .text))
                let arrowY = y + height + 10
                spanArrow = arrowY
                if selfMessage {
                    let loop = max(48, lane / 3)
                    eventShapes.append(.line([NSPoint(x: from, y: arrowY), NSPoint(x: from + loop, y: arrowY), NSPoint(x: from + loop, y: arrowY + 28), NSPoint(x: from, y: arrowY + 28)], 1.6, event.dashed, .accent))
                    arrowHead(x: from, y: arrowY + 28, direction: -1, token: event.arrow)
                    y = arrowY + 54
                } else {
                    eventShapes.append(.line([NSPoint(x: from, y: arrowY), NSPoint(x: to, y: arrowY)], 1.6, event.dashed, .accent))
                    arrowHead(x: to, y: arrowY, direction: to > from ? 1 : -1, token: event.arrow)
                    y = arrowY + 28
                }
            }
            eventSpans.append((top: spanTop, arrowY: spanArrow, bottom: y - 10))
            for (blockIdx, block) in diagram.blocks.enumerated() where block.endEvent == eventIndex + 1 {
                blockEndYs[blockIdx] = y - 6
                y += 14
            }
            guard y <= 20_000 else { throw MermaidSequenceError.drawingLimit("时序图排版高度超过限制，请拆分为较小的图；源码仍可查看。") }
        }

        var frameBackgroundShapes: [Shape] = []
        var frameLabelShapes: [Shape] = []
        var lifelineOccluders: [NSRect] = []
        if !diagram.blocks.isEmpty {
            let minLaneX = -headerWidth / 2 - 18
            let maxLaneX = CGFloat(max(0, diagram.participants.count - 1)) * lane + headerWidth / 2 + 18
            for (blockIdx, block) in diagram.blocks.enumerated() {
                let topY = blockStartYs[blockIdx]?.first ?? (lifetimeStart + 12)
                let bottomY = blockEndYs[blockIdx] ?? max(topY + 36, y - 8)
                let inset = CGFloat(blockIdx % 3) * 6
                let rect = NSRect(x: minLaneX + inset, y: topY, width: max(120, maxLaneX - minLaneX - inset * 2), height: max(28, bottomY - topY))
                frameBackgroundShapes.append(.box(rect, 6, .frameFill, .muted))
                let tag = block.kind.rawValue.uppercased()
                let tagWidth = max(46, CGFloat(tag.count) * (fontSize * 0.7) + 16)
                let tagRect = NSRect(x: rect.minX, y: rect.minY, width: tagWidth, height: 22)
                frameLabelShapes.append(.box(tagRect, 4, .panel, .muted))
                frameLabelShapes.append(.text(tag, NSRect(x: tagRect.minX + 4, y: tagRect.minY + 2, width: tagRect.width - 8, height: 18), max(10, fontSize - 2), true, .center, .accent))
                lifelineOccluders.append(tagRect)
                if !block.label.isEmpty {
                    let condText = "[\(block.label)]"
                    let condSize = max(10, fontSize - 1)
                    let maxW = max(40, rect.width - tagWidth - 20)
                    let measuredW = min(maxW, ceil((condText as NSString).size(withAttributes: textAttributes(size: condSize, bold: false, alignment: .left, color: .black)).width) + 12)
                    let pillRect = NSRect(x: tagRect.maxX + 6, y: rect.minY + 1, width: measuredW, height: 20)
                    let condRect = NSRect(x: pillRect.minX + 6, y: pillRect.minY + 1, width: max(20, pillRect.width - 12), height: 18)
                    frameLabelShapes.append(.pill(pillRect, 4, .labelPill))
                    frameLabelShapes.append(.text(condText, condRect, condSize, false, .left, .text))
                    lifelineOccluders.append(pillRect)
                }
                for (branchLabel, branchY) in branchYs[blockIdx] ?? [] {
                    frameBackgroundShapes.append(.line([NSPoint(x: rect.minX, y: branchY), NSPoint(x: rect.maxX, y: branchY)], 1, true, .muted))
                    let text = branchLabel.isEmpty ? "[else]" : "[else \(branchLabel)]"
                    let branchSize = max(10, fontSize - 1)
                    let maxW = max(40, rect.width - 24)
                    let measuredW = min(maxW, ceil((text as NSString).size(withAttributes: textAttributes(size: branchSize, bold: false, alignment: .left, color: .black)).width) + 12)
                    let pillRect = NSRect(x: rect.minX + 8, y: branchY + 3, width: measuredW, height: 20)
                    let textRect = NSRect(x: pillRect.minX + 6, y: pillRect.minY + 1, width: max(20, pillRect.width - 12), height: 18)
                    frameLabelShapes.append(.pill(pillRect, 4, .labelPill))
                    frameLabelShapes.append(.text(text, textRect, branchSize, false, .left, .muted))
                    lifelineOccluders.append(pillRect)
                }
            }
        }

        // Also keep lifelines clear behind message labels and notes.
        for shape in eventShapes {
            switch shape {
            case .text(_, let rect, _, _, _, _), .box(let rect, _, _, _):
                lifelineOccluders.append(rect)
            default:
                break
            }
        }

        var activationShapes: [Shape] = []
        for activation in diagram.activations {
            guard let participantX = try? center(activation.participant) else { continue }
            let startY: CGFloat = eventSpans.indices.contains(activation.startEvent)
                ? eventSpans[activation.startEvent].arrowY
                : (lifetimeStart + 14)
            let lastIdx = max(0, min(eventSpans.count - 1, activation.endEvent - 1))
            let endY: CGFloat = eventSpans.isEmpty
                ? (startY + 24)
                : max(startY + 18, eventSpans[lastIdx].arrowY + 4)
            let shift = CGFloat(min(3, activation.depth)) * 3
            let bar = NSRect(x: participantX - 5 + shift, y: startY, width: 10, height: endY - startY)
            activationShapes.append(.box(bar, 2, .panel, .accent))
        }

        shapes += frameBackgroundShapes
        for i in diagram.participants.indices {
            let x = CGFloat(i) * lane
            let segments = lifelineSegments(x: x, startY: lifetimeStart, endY: y, occluders: lifelineOccluders)
            for seg in segments {
                shapes.append(.line([NSPoint(x: x, y: seg.0), NSPoint(x: x, y: seg.1)], 1, true, .muted))
            }
        }
        shapes += activationShapes
        shapes += frameLabelShapes
        shapes += eventShapes
        let bounds = shapes.reduce(NSRect.null) { $0.union($1.bounds) }
        let size = NSSize(width: ceil(bounds.width + 48), height: ceil(bounds.height + 48))
        guard size.width.isFinite, size.height.isFinite, size.width <= 8_000, size.height <= 20_000,
              size.width * size.height <= maximumDrawingArea else {
            throw MermaidSequenceError.drawingLimit("时序图绘制尺寸超过限制，请减少参与者或拆分图形；源码仍可查看。")
        }
        return Layout(size: size, translation: NSPoint(x: 24 - bounds.minX, y: 24 - bounds.minY), shapes: shapes, bounds: bounds)
    }

    private static func lifelineSegments(x: CGFloat, startY: CGFloat, endY: CGFloat, occluders: [NSRect]) -> [(CGFloat, CGFloat)] {
        guard endY > startY else { return [] }
        var gaps: [(CGFloat, CGFloat)] = []
        for rect in occluders {
            if x >= rect.minX - 4 && x <= rect.maxX + 4 {
                let lo = max(startY, rect.minY - 3)
                let hi = min(endY, rect.maxY + 3)
                if hi > lo { gaps.append((lo, hi)) }
            }
        }
        guard !gaps.isEmpty else { return [(startY, endY)] }
        gaps.sort { $0.0 < $1.0 }
        var merged: [(CGFloat, CGFloat)] = []
        for gap in gaps {
            if let last = merged.last, gap.0 <= last.1 {
                merged[merged.count - 1].1 = max(last.1, gap.1)
            } else {
                merged.append(gap)
            }
        }
        var segments: [(CGFloat, CGFloat)] = []
        var cursor = startY
        for gap in merged {
            if gap.0 > cursor + 1 { segments.append((cursor, gap.0)) }
            cursor = max(cursor, gap.1)
        }
        if endY > cursor + 1 { segments.append((cursor, endY)) }
        return segments
    }

    private static func pointBounds(_ points: [NSPoint]) -> NSRect {
        guard let first = points.first else { return .zero }
        var minX = first.x, minY = first.y, maxX = first.x, maxY = first.y
        for point in points.dropFirst() { minX = min(minX, point.x); minY = min(minY, point.y); maxX = max(maxX, point.x); maxY = max(maxY, point.y) }
        return NSRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
    private static func textAttributes(size: CGFloat, bold: Bool = false, alignment: NSTextAlignment = .center, color: NSColor) -> [NSAttributedString.Key: Any] {
        let style = NSMutableParagraphStyle(); style.alignment = alignment
        style.lineBreakMode = .byCharWrapping; style.lineSpacing = 3
        return [.font: NSFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular), .foregroundColor: color, .paragraphStyle: style]
    }
    private static func textHeight(_ text: String, width: CGFloat, size: CGFloat, bold: Bool = false) -> CGFloat {
        let r = (text as NSString).boundingRect(with: NSSize(width: max(10, width), height: 100_000), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: textAttributes(size: size, bold: bold, color: .black))
        return max(ceil(size * 1.5), ceil(r.height) + 3)
    }

    fileprivate struct Palette {
        let dark: Bool
        var background: NSColor { dark ? NSColor(calibratedRed: 0.17, green: 0.18, blue: 0.20, alpha: 1) : NSColor(calibratedRed: 0.976, green: 0.980, blue: 0.988, alpha: 1) }
        var cardBorder: NSColor { dark ? NSColor(calibratedWhite: 0.30, alpha: 1) : NSColor(calibratedRed: 0.86, green: 0.88, blue: 0.91, alpha: 1) }
        var accent: NSColor { dark ? NSColor(calibratedRed: 0.48, green: 0.72, blue: 1, alpha: 1) : NSColor(calibratedRed: 0.16, green: 0.36, blue: 0.7, alpha: 1) }
        func color(_ tone: Tone) -> NSColor {
            switch tone {
            case .text: return dark ? NSColor(calibratedWhite: 0.91, alpha: 1) : NSColor(calibratedWhite: 0.13, alpha: 1)
            case .muted: return dark ? NSColor(calibratedWhite: 0.56, alpha: 1) : NSColor(calibratedWhite: 0.54, alpha: 1)
            case .accent: return accent
            case .panel: return dark ? NSColor(calibratedWhite: 0.23, alpha: 1) : NSColor(calibratedWhite: 0.95, alpha: 1)
            case .note: return dark ? NSColor(calibratedRed: 0.25, green: 0.23, blue: 0.15, alpha: 1) : NSColor(calibratedRed: 1, green: 0.97, blue: 0.83, alpha: 1)
            case .frameFill: return dark ? NSColor(calibratedWhite: 0.20, alpha: 0.55) : NSColor(calibratedRed: 0.94, green: 0.96, blue: 0.99, alpha: 0.65)
            case .labelPill: return dark ? NSColor(calibratedRed: 0.20, green: 0.21, blue: 0.24, alpha: 0.98) : NSColor(calibratedRed: 0.96, green: 0.97, blue: 0.99, alpha: 0.98)
            }
        }
    }

    private struct Parser {
        var participants: [SequenceParticipant] = []
        var events: [SequenceEvent] = []
        var blocks: [SequenceBlock] = []
        var openBlocks: [Int] = []
        var activations: [SequenceActivation] = []
        var activeStacks: [String: [Int]] = [:]
        var indexes: [String: Int] = [:]
        var explicit = Set<String>()
        var autoNumber = false
        var line = 0
        let arrows = ["-->>", "-->", "--x", "--)", "->>", "->", "-x", "-)"]

        mutating func parse(_ source: String) throws -> SequenceDiagram {
            guard !source.isEmpty else { throw failure("时序图内容不能为空。") }
            guard source.utf16.count <= maximumSourceLength else { throw failure("时序图源码不能超过 32,000 个 UTF-16 单元。") }
            var input = source
            if input.first == "\u{FEFF}" { input.removeFirst() }
            let lines = input.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n").components(separatedBy: "\n")
            let lineCount = lines.count - (input.hasSuffix("\n") || input.hasSuffix("\r") ? 1 : 0)
            guard lineCount <= maximumLines else { throw failure("时序图源码不能超过 1,000 行，含空行与注释。") }
            var headerSeen = false
            for raw in lines {
                line += 1
                if raw.contains("%%{") { throw failure("不支持 Mermaid 初始化或配置指令（%%{...}%%）。") }
                var value = raw.trimmingCharacters(in: .whitespaces)
                if value.isEmpty || value.hasPrefix("%%") { continue }
                if let comment = value.range(of: "%%") {
                    let prefix = String(value[..<comment.lowerBound]).trimmingCharacters(in: .whitespaces)
                    if equal(prefix, "sequenceDiagram") || equal(prefix, "autonumber") || equal(prefix, "end") { value = prefix }
                }
                if value.contains(";") { throw failure("不支持半角分号（;）或分号分隔语句，请换行；文字可用全角“；”。") }
                if !headerSeen {
                    guard equal(value, "sequenceDiagram") else { throw failure("图必须以 sequenceDiagram 开头；当前只支持有限时序图。") }
                    headerSeen = true; continue
                }
                try statement(value)
            }
            guard openBlocks.isEmpty else { throw failure("alt / opt / loop 块缺少闭合的 end。") }
            for stack in activeStacks.values {
                for idx in stack { activations[idx].endEvent = max(activations[idx].startEvent + 1, events.count) }
            }
            guard headerSeen && !participants.isEmpty else { throw failure("时序图为空，需要参与者、消息或 Note。") }
            return SequenceDiagram(participants: participants, events: events, autoNumber: autoNumber, blocks: blocks, activations: activations)
        }

        mutating func statement(_ value: String) throws {
            var remaining = value
            let word = takeWord(&remaining)
            if equal(word, "participant") || equal(word, "actor") {
                let id = takeWord(&remaining)
                var label = id
                if !remaining.isEmpty {
                    guard equal(takeWord(&remaining), "as") else { throw failure("声明格式应为 participant/actor 标识 as 别名。") }
                    label = remaining
                }
                let display = try normalizedLabel(label)
                guard !explicit.contains(id) else { throw failure("参与者被重复声明，请使用唯一标识。") }
                try participant(id, label: display, actor: equal(word, "actor")); explicit.insert(id)
                return
            }
            if equal(word, "autonumber") {
                guard remaining.isEmpty else { throw failure("仅支持单独的 autonumber，不支持起始值、步长或 off。") }
                guard !events.contains(where: { $0.kind == .message }) else { throw failure("autonumber 必须在第一条消息之前。") }
                autoNumber = true; return
            }
            if equal(word, "note") { try note(remaining); return }
            if equal(word, "alt") || equal(word, "opt") || equal(word, "loop") {
                guard openBlocks.count < 8, blocks.count < maximumBlocks else {
                    throw failure("时序图分组块数量或嵌套层级超过限制。")
                }
                let kind = SequenceBlock.Kind(rawValue: word.lowercased())!
                let label = remaining.isEmpty ? "" : try normalizedLabel(remaining)
                blocks.append(SequenceBlock(kind: kind, label: label, startEvent: events.count, branches: [], endEvent: events.count))
                openBlocks.append(blocks.count - 1)
                return
            }
            if equal(word, "else") {
                guard let top = openBlocks.last, blocks[top].kind == .alt else {
                    throw failure("else 只能出现在 alt 分组块内部。")
                }
                let label = remaining.isEmpty ? "" : try normalizedLabel(remaining)
                blocks[top].branches.append((label: label, eventIndex: events.count))
                return
            }
            if equal(word, "end") && remaining.isEmpty {
                guard let top = openBlocks.popLast() else {
                    throw failure("end 缺少匹配的 alt / opt / loop。")
                }
                blocks[top].endEvent = events.count
                return
            }
            if equal(word, "activate") {
                let id = takeWord(&remaining)
                guard remaining.isEmpty, !id.isEmpty else { throw failure("activate 语法应为 activate 参与者标识。") }
                try participant(id)
                try pushActivation(for: id, at: events.count)
                return
            }
            if equal(word, "deactivate") {
                let id = takeWord(&remaining)
                guard remaining.isEmpty, !id.isEmpty else { throw failure("deactivate 语法应为 deactivate 参与者标识。") }
                try popActivation(for: id, at: events.count)
                return
            }
            try message(value)
        }

        mutating func pushActivation(for id: String, at eventIndex: Int) throws {
            guard activations.count < maximumEvents * 2 else { throw failure("激活区间数量超过上限。") }
            let depth = activeStacks[id]?.count ?? 0
            activations.append(SequenceActivation(participant: id, startEvent: eventIndex, endEvent: eventIndex + 1, depth: depth))
            activeStacks[id, default: []].append(activations.count - 1)
        }

        mutating func popActivation(for id: String, at eventIndex: Int) throws {
            guard var stack = activeStacks[id], let idx = stack.popLast() else {
                throw failure("参与者 \(id) 尚未激活，无法停用。")
            }
            activeStacks[id] = stack
            activations[idx].endEvent = max(activations[idx].startEvent + 1, eventIndex)
        }

        mutating func message(_ value: String) throws {
            guard let colon = value.firstIndex(of: ":") else { throw failure("无法识别语法；消息应为 A->>B: 文本。") }
            let endpoints = String(value[..<colon]).trimmingCharacters(in: .whitespaces)
            for index in endpoints.indices where endpoints[index] == "-" {
                let tail = endpoints[index...]
                for token in arrows where tail.hasPrefix(token) {
                    let from = String(endpoints[..<index]).trimmingCharacters(in: .whitespaces)
                    var rawTo = String(tail.dropFirst(token.count)).trimmingCharacters(in: .whitespaces)
                    var activationModifier: Character?
                    if rawTo.first == "+" || rawTo.first == "-" {
                        activationModifier = rawTo.removeFirst()
                        rawTo = rawTo.trimmingCharacters(in: .whitespaces)
                    }
                    let to = rawTo
                    let text = try normalizedLabel(String(value[value.index(after: colon)...]))
                    try participant(from); try participant(to)
                    let dashed = token.hasPrefix("--")
                    let currentEventIndex = events.count
                    try add(SequenceEvent(from: from, to: to, text: text, kind: .message, dashed: dashed, arrow: String(token.dropFirst(dashed ? 2 : 1)), placement: "over"))
                    if activationModifier == "+" {
                        try pushActivation(for: to, at: currentEventIndex)
                    } else if activationModifier == "-" {
                        if activeStacks[from]?.isEmpty == false {
                            try popActivation(for: from, at: currentEventIndex + 1)
                        } else if activeStacks[to]?.isEmpty == false {
                            try popActivation(for: to, at: currentEventIndex + 1)
                        } else {
                            throw failure("参与者尚未激活，无法使用 - 后缀停用。")
                        }
                    }
                    return
                }
            }
            throw failure("不支持此箭头；仅支持 ->、->>、-->、-->>、-x、--x、-) 和 --)。")
        }

        mutating func note(_ value: String) throws {
            guard let colon = value.firstIndex(of: ":") else { throw failure("Note 缺少冒号或正文。") }
            var targets = String(value[..<colon]).trimmingCharacters(in: .whitespaces)
            let placement = takeWord(&targets).lowercased()
            if placement == "left" || placement == "right" {
                guard equal(takeWord(&targets), "of") else { throw failure("Note 左右位置应为 left/right of A。") }
            } else if placement != "over" { throw failure("Note 仅支持 over、left of 或 right of。") }
            let ids = targets.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            guard ids.count <= (placement == "over" ? 2 : 1), let from = ids.first, let to = ids.last else { throw failure("Note 目标数量无效。") }
            let text = try normalizedLabel(String(value[value.index(after: colon)...]))
            try participant(from); try participant(to)
            try add(SequenceEvent(from: from, to: to, text: text, kind: .note, dashed: false, arrow: ">>", placement: placement))
        }

        mutating func participant(_ id: String, label: String? = nil, actor: Bool = false) throws {
            guard id.utf16.count <= maximumLabelLength, safeID(id) else { throw failure("参与者标识只能包含字母、数字、组合字符、下划线、点和内部连字符。") }
            if let i = indexes[id] {
                if let label = label { participants[i] = SequenceParticipant(id: id, label: label, isActor: actor) }
                return
            }
            guard participants.count < maximumParticipants else { throw failure("参与者最多 20 个，含自动声明。") }
            indexes[id] = participants.count; participants.append(SequenceParticipant(id: id, label: label ?? id, isActor: actor))
        }
        mutating func add(_ event: SequenceEvent) throws {
            guard events.count < maximumEvents else { throw failure("消息与 Note 合计最多 200 个。") }
            events.append(event)
        }
        func normalizedLabel(_ value: String) throws -> String {
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, trimmed.utf16.count <= maximumLabelLength else { throw failure("单条文字不能为空，且最多 2,000 个 UTF-16 单元。") }
            return trimmed.replacingOccurrences(of: "<br>", with: "\n", options: .caseInsensitive)
                .replacingOccurrences(of: "<br/>", with: "\n", options: .caseInsensitive)
                .replacingOccurrences(of: "<br />", with: "\n", options: .caseInsensitive)
        }
        func safeID(_ value: String) -> Bool {
            guard !value.isEmpty, !value.hasPrefix("-"), !value.hasSuffix("-"), !value.contains("--") else { return false }
            return value.unicodeScalars.allSatisfy { scalar in
                switch scalar.properties.generalCategory {
                case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
                     .decimalNumber, .letterNumber, .otherNumber, .nonspacingMark, .spacingMark, .enclosingMark, .connectorPunctuation: return true
                default: return scalar == "." || scalar == "-"
                }
            }
        }
        func equal(_ a: String, _ b: String) -> Bool { a.caseInsensitiveCompare(b) == .orderedSame }
        func takeWord(_ value: inout String) -> String {
            value = value.trimmingCharacters(in: .whitespaces)
            let word = String(value.prefix { !$0.isWhitespace })
            value = String(value.dropFirst(word.count)).trimmingCharacters(in: .whitespaces)
            return word
        }
        func failure(_ reason: String) -> MermaidSequenceError { .syntax(line: line, reason: reason) }
    }
}
