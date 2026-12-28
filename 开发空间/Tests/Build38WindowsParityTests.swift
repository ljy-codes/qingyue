import AppKit
import Foundation

@main
struct Build38WindowsParityTests {
    private static var checks = 0
    private static let darkPalette = EditorPalette(
        background: NSColor(deviceRed: 0.11, green: 0.12, blue: 0.14, alpha: 1),
        foreground: NSColor(deviceRed: 0.90, green: 0.91, blue: 0.93, alpha: 1),
        muted: NSColor(deviceRed: 0.55, green: 0.58, blue: 0.62, alpha: 1),
        accent: .systemBlue,
        string: .systemGreen,
        number: .systemOrange,
        comment: .systemGray,
        key: .systemPurple
    )
    private static let lightPalette = EditorPalette(
        background: .white,
        foreground: .black,
        muted: .gray,
        accent: .systemBlue,
        string: .systemGreen,
        number: .systemOrange,
        comment: .gray,
        key: .systemPurple
    )

    static func main() throws {
        NSApplication.shared.setActivationPolicy(.prohibited)
        try testCodeSpanBackslashAndTableSplitting()
        try testSVGStyleCommentsAndTallDiagram()
        try testWideMultiColumnTableExpansion()
        print("Build38WindowsParityTests: \(checks) checks passed")
    }

    // MARK: - 1. Code Span Literal Backslash & Table Splitting (aligns Windows d7954ab)

    private static func testCodeSpanBackslashAndTableSplitting() throws {
        let markdown = """
        | 用例编号 | 场景 | 前置条件 | 操作步骤 | 预期结果 |
        | --- | --- | --- | --- | --- |
        | TC-01 | 基础 | 准备数据 | 执行查询 | 正常返回 |
        | TC-05 | `wildcard` 转义 | 含 `*`/`?`/`\\`/`%`/`_` 文本 | 用 `keyword` 查询 | `*`/`?`/`\\` 转义不报错，`%`/`_` 字面量匹配 |
        | TC-06 | 管道与未闭合反引号 | a\\|b 与 `c|d` 与孤立 ` 字符 | 校验列数 | 保持完整 5 列 |
        """
        let doc = ReadingDocument.build(text: markdown, kind: .markdown, palette: lightPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
        let text = doc.attributedText

        // Collect native NSTextTable blocks
        var tables = Set<ObjectIdentifier>()
        var cellsByRow: [Int: Set<Int>] = [:]
        var cellRanges: [String: NSRange] = [:]
        text.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let style = value as? NSParagraphStyle,
                  let block = style.textBlocks.compactMap({ $0 as? NSTextTableBlock }).first else { return }
            tables.insert(ObjectIdentifier(block.table))
            cellsByRow[block.startingRow, default: []].insert(block.startingColumn)
            let key = "\(block.startingRow),\(block.startingColumn)"
            if let existing = cellRanges[key] {
                cellRanges[key] = NSUnionRange(existing, range)
            } else {
                cellRanges[key] = range
            }
        }
        try expect(tables.count == 1, "table with `\\` inside code span stays a single native table")
        try expect(cellsByRow.count == 4, "header plus all 3 body rows survive (got \(cellsByRow.count))")
        for row in 0..<4 {
            try expect(cellsByRow[row]?.count == 5, "row \(row) preserves all 5 columns")
        }

        let tc05Cell2Range = try require(cellRanges["2,2"], "TC-05 precondition cell exists")
        let tc05Cell2 = text.attributedSubstring(from: tc05Cell2Range)
        try expect(tc05Cell2.string.contains("含 */?/\\/%/_ 文本"), "TC-05 backslash code span renders cleanly without eating closing backtick: \(tc05Cell2.string)")

        let nsCell2 = tc05Cell2.string as NSString
        let slashPos = nsCell2.range(of: "\\").location
        let percentPos = nsCell2.range(of: "%").location
        try expect(slashPos != NSNotFound && percentPos != NSNotFound, "both \\ and % appear in TC-05 cell")
        let slashFont = try require(tc05Cell2.attribute(.font, at: slashPos, effectiveRange: nil) as? NSFont, "backslash has font")
        let percentFont = try require(tc05Cell2.attribute(.font, at: percentPos, effectiveRange: nil) as? NSFont, "percent has font")
        try expect(NSFontManager.shared.traits(of: slashFont).contains(.fixedPitchFontMask), "backslash inside `\\` renders with monospace code font")
        try expect(NSFontManager.shared.traits(of: percentFont).contains(.fixedPitchFontMask), "following `%` code span stays styled with monospace code font")

        let tc06Cell2Range = try require(cellRanges["3,2"], "TC-06 cell exists")
        let tc06Cell2 = text.attributedSubstring(from: tc06Cell2Range).string
        try expect(tc06Cell2.contains("a|b") && tc06Cell2.contains("c|d") && tc06Cell2.contains("孤立 ` 字符"), "escaped pipe, pipe in code span, and stray backtick coexist in TC-06 cell")

        // Editor table alignment must parse the exact same 4x5 layout
        let storage = NSTextStorage(string: markdown)
        let editorTables = TextFeatures.applyEditorTables(to: storage, kind: .markdown, palette: lightPalette, font: .monospacedSystemFont(ofSize: 14, weight: .regular))
        try expect(editorTables.count == 1 && editorTables[0].columnCount == 5 && editorTables[0].rows.count == 5, "editor pipe-table layout preserves 5 columns across header, delimiter and 3 body rows")

        // Quote prose with literal backslashes in code spans
        let quote = "> 规则：`\\` -> `\\\\`、`*` -> `\\*`、`?` -> `\\?`；`%` 与 `_` 无需转义。"
        let quoteDoc = ReadingDocument.build(text: quote, kind: .markdown, palette: lightPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
        let quoteVisible = quoteDoc.attributedText.string.trimmingCharacters(in: .whitespacesAndNewlines)
        try expect(quoteVisible == "规则：\\ -> \\\\、* -> \\*、? -> \\?；% 与 _ 无需转义。", "inline code spans with backslashes close accurately in prose: \(quoteVisible)")
        try expect((quoteDoc.attributedText.attribute(TextFeatures.quoteDepthAttribute, at: 0, effectiveRange: nil) as? Int) == 1, "blockquote carries native quote depth attribute")

        // Syntax highlighter marks both `\` and `%` as code spans and ignores escaped \`
        let hlText = "`\\` 和 `%` 以及 \\`普通文本`"
        let hlStorage = NSTextStorage(string: hlText)
        TextFeatures.highlight(hlStorage, kind: .markdown, palette: lightPalette, font: .monospacedSystemFont(ofSize: 14, weight: .regular))
        let hlNS = hlText as NSString
        let firstCodeColor = hlStorage.attribute(.foregroundColor, at: hlNS.range(of: "`\\`").location + 1, effectiveRange: nil) as? NSColor
        let secondCodeColor = hlStorage.attribute(.foregroundColor, at: hlNS.range(of: "`%`").location + 1, effectiveRange: nil) as? NSColor
        let escapedPos = hlNS.range(of: "普通文本").location
        let escapedColor = hlStorage.attribute(.foregroundColor, at: escapedPos, effectiveRange: nil) as? NSColor
        try expect(firstCodeColor == lightPalette.string && secondCodeColor == lightPalette.string, "syntax highlighter marks both `\\` and `%` as code spans")
        try expect(escapedColor != lightPalette.string, "escaped opening backtick does not start a code span")
    }

    // MARK: - 2. Inline SVG <style>, XML Comments & Tall Diagram Scaling (aligns Windows d7954ab)

    private static func testSVGStyleCommentsAndTallDiagram() throws {
        let styled = """
        <svg width="1170" height="1130" viewBox="0 0 1170 1130" xmlns="http://www.w3.org/2000/svg" role="img" aria-labelledby="t1">
          <title id="t1">纵向流程图样式与注释回归</title>
          <style>
            /* CSS 注释应被安全剥离 */
            text { fill: #dce0df; font: 14px "Microsoft YaHei", "PingFang SC", sans-serif; }
            .diagram-box { fill: #242a2b; stroke: #424b4c; stroke-width: 1; }
            .diagram-dash { fill: none; stroke: #d5c39d; stroke-width: 2; stroke-dasharray: 5 4; }
            .diagram-arrow { fill: #b0b9b8; stroke: none; }
            .diagram-label { fill: #d5c39d; font-size: 13px; font-weight: 700; paint-order: stroke; stroke: #1c2122; stroke-width: 3px; stroke-linejoin: round; }
          </style>
          <rect x="0" y="0" width="1170" height="1130" fill="#1c2122"/>
          <defs>
            <marker id="q-arrow" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="6" markerHeight="6" orient="auto-start-reverse">
              <path d="M 0 1 L 10 5 L 0 9 z" class="diagram-arrow"/>
            </marker>
          </defs>

          <!-- 分区注释：不应阻断解析，也不应出现在正文中 -->
          <rect class="diagram-box" x="100" y="40" width="320" height="60" rx="4"/>
          <text x="260" y="75" text-anchor="middle">入口校验</text>

          <path class="diagram-dash" d="M 260 100 L 260 220" marker-end="url(#q-arrow)"/>
          <text x="276" y="165" class="diagram-label">虚线分支</text>
        </svg>
        """
        for (label, palette) in [("dark", darkPalette), ("light", lightPalette)] {
            let doc = ReadingDocument.build(text: styled, kind: .markdown, palette: palette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
            let rendered = doc.attributedText
            var images: [NSImage] = []
            rendered.enumerateAttribute(.attachment, in: NSRange(location: 0, length: rendered.length)) { value, _, _ in
                if let attachment = value as? NSTextAttachment, let image = attachment.image { images.append(image) }
            }
            try expect(images.count == 1, "styled tall SVG with XML comments renders in \(label) palette")
            try expect(!rendered.string.contains("分区注释") && !rendered.string.contains("diagram-box"), "SVG comments and style block never leak into reading text (\(label))")
            let image = images[0]
            try expect(abs(image.size.width - 1170) < 0.5 && abs(image.size.height - 1130) < 0.5, "tall SVG preserves natural size 1170x1130 (\(label))")
            let bitmap = try require(image.representations.compactMap { $0 as? NSBitmapImageRep }.first, "tall SVG has bitmap rep")
            try expect(bitmap.pixelsWide > 1500 && bitmap.pixelsWide * bitmap.pixelsHigh <= 4_000_000, "tall SVG scales smoothly within 4M pixel cap: \(bitmap.pixelsWide)x\(bitmap.pixelsHigh)")

            // Verify explicit dark background #1c2122 and box fill #242a2b survived style resolution
            let bgColor = try require(bitmap.colorAt(x: 10, y: 10)?.usingColorSpace(.deviceRGB), "sample background pixel")
            try expect(bgColor.redComponent < 0.2 && bgColor.greenComponent < 0.2 && bgColor.blueComponent < 0.2, "explicit SVG background #1c2122 renders accurately in \(label)")
            let boxX = Int(Double(bitmap.pixelsWide) * (150.0 / 1170.0))
            let boxY = Int(Double(bitmap.pixelsHigh) * (55.0 / 1130.0))
            let boxColor = try require(bitmap.colorAt(x: boxX, y: boxY)?.usingColorSpace(.deviceRGB), "sample box pixel")
            try expect(boxColor.redComponent > bgColor.redComponent + 0.01 && boxColor.redComponent < 0.25, "CSS .diagram-box fill #242a2b applies accurately in \(label)")
        }

        // Security rejections for malicious or malformed comments / style blocks
        let rejected: [(String, String)] = [
            ("unclosed comment", "<svg width=\"20\" height=\"20\"><!-- unclosed<rect width=\"10\" height=\"10\"/></svg>"),
            ("style with @import", "<svg width=\"20\" height=\"20\"><style>@import url(https://invalid.test/a.css);</style><rect width=\"10\" height=\"10\"/></svg>"),
            ("style with url()", "<svg width=\"20\" height=\"20\"><style>.a { fill: url(https://invalid.test/a); }</style><rect class=\"a\" width=\"10\" height=\"10\"/></svg>"),
            ("style with nested element", "<svg width=\"20\" height=\"20\"><style><rect/></style><rect width=\"10\" height=\"10\"/></svg>"),
            ("style with unclosed CSS comment", "<svg width=\"20\" height=\"20\"><style>/* unclosed .a { fill: red; }</style><rect width=\"10\" height=\"10\"/></svg>"),
            ("CDATA section", "<svg width=\"20\" height=\"20\"><![CDATA[bad]]><rect width=\"10\" height=\"10\"/></svg>")
        ]
        for (name, input) in rejected {
            let doc = ReadingDocument.build(text: input, kind: .markdown, palette: lightPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
            var count = 0
            doc.attributedText.enumerateAttribute(.attachment, in: NSRange(location: 0, length: doc.attributedText.length)) { value, _, _ in
                if value is NSTextAttachment { count += 1 }
            }
            try expect(count == 0 && doc.attributedText.string.contains("<svg"), "disallowed SVG rejected safely: \(name)")
        }
    }

    // MARK: - 3. Wide Multi-Column Markdown & CSV Tables Auto-Expand (aligns Windows 25b9407)

    private static func testWideMultiColumnTableExpansion() throws {
        let wideMD = """
        | 序号 | 接口路径 | 请求字段 | SQL 过滤 | 前端调用方 | 后端调用方 | 源码位置 |
        | --- | --- | --- | --- | --- | --- | --- |
        | 10 | POST /pt/process/getInstancesByKeywords (@Deprecated) | ProcessInstanceQuery.companyId (Integer) | SQL 过滤 company_id = #{filter.companyId} | union ✗; baseService ☑ (CarpoFeign.getInstancesByKeywords Feign 直连) | carpo-web ✗; 待确认其余前端是否存在直接调用点 | ProcessInstanceController.java:78-84、CarpoFeign.java:218 |
        | 11 | POST /pt/process/getNextTodoInstancesTask (@Deprecated) | ProcessInstanceQuery.companyId (Integer) | SQL 过滤 company_id = #{filter.companyId} | union ✗; baseService ☑ (CarpoFeign.getNextTodoInstancesTask Feign 直连) | carpo-web ✗; 待确认其余前端是否存在直接调用点 | ProcessInstanceController.java:92-98、CarpoFeign.java:231 |

        表后说明
        """
        let doc = ReadingDocument.build(text: wideMD, kind: .markdown, palette: darkPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
        let effective2200 = ReaderWindow.effectiveReadingWidth(in: doc.attributedText, baseWidth: 680, available: 2200, fontSize: 16, isLiteral: false, isCSV: false)
        try expect(effective2200 >= 1500 && effective2200 <= 2136, "wide 7-col table expands to fill 2200pt viewport (got \(effective2200))")

        // Verify real TextKit layout at 2200pt: index "10" stays on a single line
        let wideView = NSTextView(frame: NSRect(x: 0, y: 0, width: 2200, height: 900))
        wideView.isEditable = false; wideView.isRichText = true
        wideView.textStorage?.setAttributedString(doc.attributedText)
        let margin2200 = max(24, (2200 - effective2200) / 2)
        wideView.textContainerInset = NSSize(width: margin2200, height: 26)
        wideView.textContainer?.widthTracksTextView = false
        wideView.textContainer?.containerSize = NSSize(width: effective2200, height: CGFloat.greatestFiniteMagnitude)
        let lm = try require(wideView.layoutManager, "layoutManager exists")
        let tc = try require(wideView.textContainer, "textContainer exists")
        lm.ensureLayout(for: tc)
        let nsText = doc.attributedText.string as NSString
        let idx10 = nsText.range(of: "\n10\n").location + 1
        try expect(idx10 > 0, "row index 10 located in rendered table")
        let g1 = lm.glyphIndexForCharacter(at: idx10)
        let g2 = lm.glyphIndexForCharacter(at: idx10 + 1)
        let r1 = lm.lineFragmentRect(forGlyphAt: g1, effectiveRange: nil)
        let r2 = lm.lineFragmentRect(forGlyphAt: g2, effectiveRange: nil)
        try expect(abs(r1.minY - r2.minY) < 1, "index digits '10' stay on a single line in wide 7-column table (\(r1.minY) vs \(r2.minY))")

        // Verify narrow viewport 420pt reflows without horizontal overflow
        let narrowWidth = min(max(100, 420 - 48), ReaderWindow.effectiveReadingWidth(in: doc.attributedText, baseWidth: 680, available: 420, fontSize: 16, isLiteral: false, isCSV: false))
        let narrowView = NSTextView(frame: NSRect(x: 0, y: 0, width: 420, height: 1200))
        narrowView.isEditable = false; narrowView.isRichText = true
        narrowView.textStorage?.setAttributedString(doc.attributedText)
        narrowView.textContainer?.widthTracksTextView = false
        narrowView.textContainer?.containerSize = NSSize(width: narrowWidth, height: CGFloat.greatestFiniteMagnitude)
        let nlm = try require(narrowView.layoutManager, "narrow layoutManager")
        let ntc = try require(narrowView.textContainer, "narrow textContainer")
        nlm.ensureLayout(for: ntc)
        let headerRange = nsText.range(of: "源码位置")
        let headerGlyphs = nlm.glyphRange(forCharacterRange: headerRange, actualCharacterRange: nil)
        let headerRect = nlm.boundingRect(forGlyphRange: headerGlyphs, in: ntc)
        try expect(headerRect.maxX <= narrowWidth + 1, "narrow 420pt 7-col table stays within container width (\(headerRect.maxX) <= \(narrowWidth))")

        // Source-to-display mapping stays intact around wide table
        let sourceNS = wideMD as NSString
        for token in ["getInstancesByKeywords", "CarpoFeign.java:231", "表后说明"] {
            let srcRange = sourceNS.range(of: token)
            try expect(srcRange.location != NSNotFound, "source contains \(token)")
            let dispRange = doc.displayRange(forSourceOffset: srcRange.location)
            try expect(nsText.substring(with: dispRange).contains(token), "displayRange maps accurately for \(token)")
            let backRange = doc.sourceRange(forDisplayOffset: dispRange.location)
            try expect(backRange.location <= srcRange.location && NSMaxRange(backRange) >= NSMaxRange(srcRange), "sourceRange maps back accurately for \(token)")
        }

        // Compact 2-column table preserves standard readingWidth (680pt) on wide screen
        let compactMD = "| 键 | 值 |\n| --- | --- |\n| 主题 | 经典 |\n"
        let compactDoc = ReadingDocument.build(text: compactMD, kind: .markdown, palette: darkPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
        let compactWidth = ReaderWindow.effectiveReadingWidth(in: compactDoc.attributedText, baseWidth: 680, available: 2200, fontSize: 16, isLiteral: false, isCSV: false)
        try expect(abs(compactWidth - 680) < 0.5, "compact 2-column table preserves standard 680pt width on 2200pt viewport (got \(compactWidth))")

        // 4-column wide table expands on >= 1200pt viewport, stays compact on 1000pt viewport
        let fourColMD = """
        | 字段名称 | 业务定义与详细说明 | 下游消费方与依赖链路 | 变更注意事项与兼容性要求 |
        | --- | --- | --- | --- |
        | companyId | 租户企业唯一标识，用于多租户数据隔离与权限校验过滤条件 | baseService、carpo-web、报表汇总服务及外部同步任务 | 禁止删除旧字段，历史调用方需在双写期完成后逐步切换 |
        """
        let fourColDoc = ReadingDocument.build(text: fourColMD, kind: .markdown, palette: darkPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
        let fourColWide = ReaderWindow.effectiveReadingWidth(in: fourColDoc.attributedText, baseWidth: 680, available: 1600, fontSize: 16, isLiteral: false, isCSV: false)
        let fourColMid = ReaderWindow.effectiveReadingWidth(in: fourColDoc.attributedText, baseWidth: 680, available: 1000, fontSize: 16, isLiteral: false, isCSV: false)
        try expect(fourColWide > 1000, "4-column wide table expands on >=1200pt viewport (got \(fourColWide))")
        try expect(abs(fourColMid - 680) < 0.5, "4-column table keeps standard width on <1200pt viewport (got \(fourColMid))")

        // Wide 7-column CSV expands beyond the legacy 940pt cap on large viewports
        let wideCSV = """
        序号,接口路径,请求字段,SQL过滤,前端调用方,后端调用方,源码位置
        10,POST /pt/process/getInstancesByKeywords,ProcessInstanceQuery.companyId,company_id = filter.companyId,baseService Feign 直连,carpo-web 待确认,ProcessInstanceController.java:78-84
        11,POST /pt/process/getNextTodoInstancesTask,ProcessInstanceQuery.companyId,company_id = filter.companyId,baseService Feign 直连,carpo-web 待确认,ProcessInstanceController.java:92-98
        """
        let csvDoc = ReadingDocument.build(text: wideCSV, kind: .csv, palette: darkPalette, fontSize: 16, readingFontName: "PingFang SC", lineSpacing: 5)
        let csvWidth = ReaderWindow.effectiveReadingWidth(in: csvDoc.attributedText, baseWidth: 680, available: 2200, fontSize: 16, isLiteral: false, isCSV: true)
        try expect(csvWidth >= 1400, "wide 7-column CSV expands beyond legacy 940pt cap on 2200pt viewport (got \(csvWidth))")
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw NSError(domain: "Build38WindowsParityTests", code: 1, userInfo: [NSLocalizedDescriptionKey: message]) }
        return value
    }

    private static func expect(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        guard condition() else { throw NSError(domain: "Build38WindowsParityTests", code: 2, userInfo: [NSLocalizedDescriptionKey: message]) }
        checks += 1
    }
}
