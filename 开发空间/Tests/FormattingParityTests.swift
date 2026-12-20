import AppKit
import Foundation

@main
struct FormattingParityTests {
    private static var checks = 0
    static func main() throws {
        let outline = "1\n 1.1\n1.2\n 2\n2.1"
        let organized = "1\n  1.1\n  1.2\n\n2\n  2.1"
        try expect(try TextFormatting.format(outline, kind: "plain") == organized, "number-only hierarchy")
        try expect(try TextFormatting.format(organized, kind: "plain") == organized, "stable hierarchy")
        let literals = "3.14\n1.2.3\n192.168.1.1\n2026.12.17\n```\n1\n1.1\n```"
        try expect(try TextFormatting.format(literals, kind: "plain") == literals, "literal numbers and fences")
        let grid = "|名字|ID|\n|---|---:|\n|A|1|"
        let aligned = try TextFormatting.format(grid, kind: "markdown")
        expect(aligned == "| 名字 | ID   |\n| ---- | ---: |\n| A    | 1    |", "Markdown table formatting keeps columns rectangular")
        try expect(try TextFormatting.format(aligned, kind: "markdown") == aligned, "table formatting is stable")
        try expect(try TextFormatting.format(grid, kind: "plain") == grid, "TXT leaves pipe text literal")
        let irregular = "| 表头1 | 表头2 | 表头3 |\n| :---: | --- | --- |\n| 看过 | | |\n| | | |"
        guard let normalized = MarkdownTableEditing.normalize(text: irregular, selection: NSRange(location: 2, length: 0)) else { fatalError("normalize irregular table") }
        let normalizedText = (irregular as NSString).replacingCharacters(in: normalized.range, with: normalized.replacement)
        expect(normalizedText == "| 表头1 | 表头2 | 表头3 |\n| :---: | ----- | ----- |\n| 看过  |       |       |\n|       |       |       |", "empty cells remain rectangular without adding extra blank lines")
        let point = NSRange(location: outline.utf16.count, length: 0)
        expect(TextFormatting.headingEdit(outline, selection: point, action: .newline, width: 2)?.replacement == "2.1\n  2.2  ", "continue numeric outline")
        expect(TextFormatting.headingEdit(outline, selection: point, action: .outdent, width: 2)?.replacement == "3  ", "promote last heading")
        let huge = "9007199254740993123456789012345678901234567890"
        let json = "{\"key\":\(huge),\"key\":1.200E+009,\"s\":\"中文 😀\\u4f60\",\"a\":[true,null]}"
        let formatted = try TextFormatting.format(json, kind: "json")
        expect(formatted.contains(huge) && formatted.contains("1.200E+009"), "JSON retains original number spelling")
        expect(formatted.components(separatedBy: "\"key\"").count == 3, "JSON retains duplicate keys")
        expect(TextFeatures.diagnostic(formatted, kind: .json) == nil, "Formatted JSON validates")

        let jsonc = "/*头部 😀*/{\"same\":\(huge),//行内注释\n\"same\":-0.000,\"items\":[1,/*中间*/2,],\"url\":\"https://example.invalid/a//b\",} //尾注释"
        let rendered = try TextFormatting.format(jsonc, kind: "jsonc")
        expect(TextFeatures.diagnostic(rendered, kind: .jsonc) == nil, "Formatted JSONC remains valid")
        expect(rendered.contains("/*头部 😀*/") && rendered.contains("//行内注释") && rendered.contains("/*中间*/") && rendered.contains("//尾注释"), "Every JSONC comment survives")
        expect(rendered.contains(huge) && rendered.contains("-0.000") && rendered.contains("https://example.invalid/a//b"), "JSONC leaves lexemes alone")
        try expect(try TextFormatting.format(rendered, kind: "jsonc") == rendered, "JSONC formatting is idempotent")
        for invalid in ["{x:1}", "[1,,2]", "[01]", "{\"x\":}", "{\"x\" 1}", "/* open", "{\"x\":\"\\q\"}", "{\"a\":1} true"] {
            expectThrows("Reject invalid JSONC: " + invalid) { _ = try TextFormatting.format(invalid, kind: "jsonc") }
        }
        let commentPositions = ["{/*a*/\"x\"/*b*/:/*c*/1/*d*/,/*e*/}", "[/*a*/1,//b\n2,/*c*/]", "//only\ntrue//tail"]
        for input in commentPositions {
            let result = try TextFormatting.format(input, kind: "jsonc")
            expect(TextFeatures.diagnostic(result, kind: .jsonc) == nil, "Comment relocation never swallows punctuation")
        }
        expectThrows("Standard JSON rejects JSONC") { _ = try TextFormatting.format(jsonc, kind: "json") }
        expectThrows("Input has explicit limit") { _ = try TextFormatting.format(String(repeating: "a", count: 500_001), kind: "plain") }

        try expect(try TextFormatting.format("  alpha  beta \t\r\n\t中文 😀\t\r\n\r\n\r\nlast\t", kind: "plain") == "  alpha  beta\n  中文 😀\n\nlast", "TXT trims trailing whitespace and expands leading Tabs at two-column stops")
        for (input, expected) in [("\t中文 😀", "  中文 😀"), (" \t中文", "  中文"), ("\t\t中文", "    中文"), ("  \t中文", "    中文"), ("   \t中文", "    中文"), ("    原有四空格", "    原有四空格"), ("\t x\ty", "   x\ty")] {
            let output = try TextFormatting.format(input, kind: "plain")
            expect(output == expected, "TXT indentation uses the next two-column stop while preserving explicit spaces and inline Tabs")
            try expect(try TextFormatting.format(output, kind: "plain") == expected, "TXT two-column indentation remains stable on repeated organization")
        }
        try expect(try TextFormatting.format("a\n\n\nb\n", kind: "txt") == "a\n\nb\n", "TXT preserves paragraphs and final newline")
        try expect(try TextFormatting.format("a  b \t\nb\t", kind: "python") == "a  b\nb", "Generic cleanup retains inline and indentation semantics")
        let codeMD = "---\ntitle:  x  \n---\n\n#   标题\n\n```md\n#   literal  \n\n\nraw  \n```\n\n正文  \nnext\n\n| a | b |\n| --- | --- |\n| 1 | 2 |\n"
        let md = try TextFormatting.format(codeMD, kind: "markdown")
        expect(md.contains("# 标题"), "Independent Markdown heading normalized")
        expect(md.contains("title:  x  ") && md.contains("#   literal  \n\n\nraw  "), "Frontmatter and fences byte content preserved")
        expect(md.contains("正文  \nnext"), "Markdown hard line break preserved")
        let tableBefore = MarkdownTableEditing.table(in: codeMD, at: (codeMD as NSString).range(of: "| a | b |").location)
        let tableAfter = MarkdownTableEditing.table(in: md, at: (md as NSString).range(of: "| a").location)
        expect(tableBefore?.rows == tableAfter?.rows, "Markdown table cell content and alignment preserved")
        let continued = "-   first\n    continuation\n\n-   next\n"
        try expect(try TextFormatting.format(continued, kind: "markdown").hasPrefix("-   first\n    continuation"), "List continuation indentation not changed")
        let htmlMD = "<pre>\n#   literal\n\n\n</pre>"
        try expect(try TextFormatting.format(htmlMD, kind: "markdown") == htmlMD, "HTML blocks left unchanged")
        let quoteMD = "> ```md\n> #   literal\n> ```\n\n#   heading"
        try expect(try TextFormatting.format(quoteMD, kind: "markdown").contains("> #   literal"), "Container fence content protected")

        let xml = "<?xml version=\"1.0\"?><root><item a=\"&amp;\">中文 😀</item><empty/></root>"
        let formattedXML = try TextFormatting.format(xml, kind: "xml")
        expect(formattedXML.contains("\n  <item a=\"&amp;\">中文 😀</item>\n  <empty/>\n</root>"), "XML indents element children and retains raw attributes/content")
        for mixed in ["<p>Hello <b>bold</b> world</p>", "<p> <x/> </p>", "<r xml:space='preserve'><x/><y/></r>", "<r><![CDATA[a<b  ]]><x/></r>"] {
            try expect(try TextFormatting.format(mixed, kind: "xml") == mixed, "XML preserves mixed/space-preserve/CDATA content")
        }
        expectThrows("XML rejects external DTD") { _ = try TextFormatting.format("<!DOCTYPE x SYSTEM \"file:///etc/passwd\"><x/>", kind: "xml") }
        expectThrows("XML rejects internal entities") { _ = try TextFormatting.format("<!DOCTYPE x [<!ENTITY z \"hello\">]><x>&z;</x>", kind: "xml") }
        expectThrows("XML rejects malformed nesting") { _ = try TextFormatting.format("<x><y></x>", kind: "xml") }
        expectThrows("XML depth bounded") { _ = try TextFormatting.format(String(repeating: "<x>", count: 140) + String(repeating: "</x>", count: 140), kind: "xml") }

        try qualityCases()
        if CommandLine.arguments.count > 1 { try privateFixture(URL(fileURLWithPath: CommandLine.arguments[1])) }

        let tree = try JSONStructureNode.parse("{\"same\":\(huge),\"same\":1.200E+009,\"😀\":{\"escaped\\nkey\":[\"x\",false,null]}}", allowComments: false)
        expect(tree.kind == .object && tree.children.count == 3, "JSON tree retains duplicate object fields")
        expect(tree.children[0].key == "same" && tree.children[1].key == "same", "Both duplicate field labels retained")
        expect(tree.children[0].rawValue == huge && tree.children[1].rawValue == "1.200E+009", "Tree scalar numbers are lexemes")
        expect(tree.children[2].children[0].key == "escaped\nkey", "Key decoding supports escaped strings")
        expect(tree.children[2].children[0].children.map { $0.key } == ["[0]", "[1]", "[2]"], "Arrays use stable indexed rows")
        let commentsTree = try JSONStructureNode.parse("/*c*/[1,2,]", allowComments: true)
        expect(commentsTree.children.count == 2, "JSONC structure accepts comments/trailing comma")
        expectThrows("Strict JSON tree rejects trailing comma") { _ = try JSONStructureNode.parse("[1,]", allowComments: false) }
        expectThrows("Structure node count bounded") { _ = try JSONStructureNode.parse("[" + Array(repeating: "0", count: 10_001).joined(separator: ",") + "]", allowComments: false) }
        expectThrows("Structure depth bounded") { _ = try JSONStructureNode.parse(String(repeating: "[", count: 140) + "0" + String(repeating: "]", count: 140), allowComments: false) }
        expectThrows("Structure size bounded") { _ = try JSONStructureNode.parse(String(repeating: " ", count: 2_000_001), allowComments: false) }
        let controller = try JSONStructureController(text: json, allowComments: false)
        expect(controller.rootNode.children.count == 4 && controller.window?.title == "JSON 只读结构", "Native outline controller builds without changing source")

        expect(LineChanges.marks(original: "a\nb", saved: "a\nb", current: "a\nb").isEmpty, "No change marks on clean initial text")
        expect(LineChanges.marks(original: "a\nb", saved: "a\nb", current: "a\nx") == [LineChange(line: 2, saved: false)], "Modified line orange")
        expect(LineChanges.marks(original: "a\nb", saved: "a\nx", current: "a\nx") == [LineChange(line: 2, saved: true)], "Save turns modified line green")
        expect(LineChanges.marks(original: "a\nb", saved: "a\nx", current: "z\na\nx") == [LineChange(line: 1, saved: false), LineChange(line: 3, saved: true)], "Saved changes follow later line insertion")
        expect(LineChanges.marks(original: "a\nb\nc", saved: "a\nb\nc", current: "a\nc").contains(LineChange(line: 2, saved: false, deletion: true)), "Deletion anchored to next line")
        expect(LineChanges.marks(original: "a\nb\nc", saved: "a\nb\nc", current: "a\nb").contains(LineChange(line: 2, saved: false, deletion: true)), "EOF deletion anchored to last line")
        expect(LineChanges.marks(original: "甲😀\r\n乙", saved: "甲😀\n乙", current: "甲😀\n乙").isEmpty, "Line endings are display equivalent")
        expect(!LineChanges.marks(original: "é", saved: "é", current: "e\u{301}").isEmpty, "Unicode normalization edit remains visible")
        expect(LineChanges.marks(original: "a\nb", saved: "a\nx", current: "a\ny") == [LineChange(line: 2, saved: false)], "Unsaved orange takes priority over saved green")
        let large = (0..<25_000).map { "row \($0)" }
        var changed = large; changed[12_345] = "changed"; changed.insert("inserted", at: 900)
        let began = ProcessInfo.processInfo.systemUptime
        let marks = LineChanges.marks(original: large.joined(separator: "\n"), saved: large.joined(separator: "\n"), current: changed.joined(separator: "\n"))
        expect(marks.contains(LineChange(line: 901, saved: false)) && marks.contains(LineChange(line: 12_347, saved: false)), "Large local changes retain precise lines")
        expect(ProcessInfo.processInfo.systemUptime - began < 6, "Large line diff has bounded work")
        expect(LineChanges.marks(original: "", saved: "", current: String(repeating: "x", count: 2_000_001)).isEmpty, "Very large text suspends line decoration without allocating a diff")
        expect(LineChanges.marks(original: "", saved: "", current: String(repeating: "\n", count: 100_001)).isEmpty, "Pathological line count suspends decoration")
        for size in 1...50 {
            let base = (0..<size).map { "中文😀 \($0)" }
            var insertion = base; insertion.insert("new", at: size / 2)
            let changes = LineChanges.marks(original: base.joined(separator: "\n"), saved: base.joined(separator: "\n"), current: insertion.joined(separator: "\n"))
            expect(changes == [LineChange(line: size / 2 + 1, saved: false)], "Insertion diff remains precise for \(size) lines")
        }
        // Unrelated repeated lines exhaust the bounded Myers budget. The fallback
        // must stay safe and conservative, not allocate a quadratic matrix.
        let unrelated = LineChanges.marks(original: Array(repeating: "old", count: 1000).joined(separator: "\n"), saved: Array(repeating: "old", count: 1000).joined(separator: "\n"), current: Array(repeating: "new", count: 1000).joined(separator: "\n"))
        expect(unrelated.count == 1000 && unrelated.first?.line == 1 && unrelated.last?.line == 1000, "Wholesale rewrites use a bounded conservative band")
        for count in 2...40 {
            let original = (0..<count).map { "line \($0)" }
            var updated = original
            updated.remove(at: count / 2)
            updated.insert("inserted", at: 0)
            let result = LineChanges.marks(original: original.joined(separator: "\n"), saved: original.joined(separator: "\n"), current: updated.joined(separator: "\n"))
            expect(result.allSatisfy { $0.line >= 1 && $0.line <= updated.count }, "Diff line indices remain in range after insertion and deletion")
            expect(result.contains { $0.line == 1 && !$0.saved }, "Inserted leading line remains marked after another deletion")
        }
        print("FormattingParityTests: \(checks) checks passed")
    }
    private static func qualityCases() throws {
        let html = "#   Before\n\n<div class=\"note\">HTML  原样</div>\n\n##   After\n\n-   First\n-    Second\n"
        let htmlExpected = "# Before\n\n<div class=\"note\">HTML  原样</div>\n\n## After\n\n- First\n- Second\n"
        try expect(try TextFormatting.format(html, kind: "markdown") == htmlExpected, "HTML protects only its own block and remaining Markdown improves")
        let svg = "<svg viewBox=\"0 0 10 10\" data-note=\"</svg>\">\n<!-- </svg> fake -->\n<text><![CDATA[</svg>]]></text>\n<svg><path d=\"M 0 0 L 1 1\"/></svg>\n</svg>"
        let svgDocument = "#   Diagram\n\n" + svg + "\n\n##   Tail\n"
        let svgResult = try TextFormatting.analyze(svgDocument, kind: "markdown")
        expect(svgResult.text.contains(svg) && svgResult.text.hasPrefix("# Diagram") && svgResult.text.hasSuffix("## Tail\n"), "Nested SVG including quoted close tags comments CDATA remains byte identical")
        expect(svgResult.skipped.contains { $0.reason.contains("SVG") }, "Protected SVG reports its reason")
        try expect(try TextFormatting.format(svgResult.text, kind: "markdown") == svgResult.text, "SVG-containing Markdown is idempotent")
        let autolink = "<https://example.test/a>\n\n#   Title\n"
        try expect(try TextFormatting.format(autolink, kind: "markdown").hasSuffix("# Title\n"), "Autolink is not an unclosed HTML root")
        let nested = "-   Parent\n    -   [ ]   Child\n    -  Next\n\n-   Continued\n    keep  continuation  \n\n    ```md\n    #   code  \n    ```\n"
        let nestedResult = try TextFormatting.format(nested, kind: "markdown")
        expect(nestedResult.contains("-   Parent\n    - [ ] Child\n    - Next"), "Nested leaf lists and task spacing normalize without moving ancestor content columns")
        expect(nestedResult.contains("-   Continued\n    keep  continuation  ") && nestedResult.contains("    #   code  "), "List continuations and fenced source remain unchanged")
        try expect(try TextFormatting.format(nestedResult, kind: "markdown") == nestedResult, "Nested list formatting is stable")
        let listCode = "- parent\n\n      -   literal\n      1.   code  \n      [ ]   content\n\n#   Outside\n"
        let listCodeResult = try TextFormatting.analyze(listCode, kind: "markdown")
        expect(listCodeResult.text == listCode.replacingOccurrences(of: "#   Outside", with: "# Outside"), "List-relative indented code with list-looking markers stays byte identical")
        expect(listCodeResult.skipped.contains { $0.reason.contains("缩进代码") }, "List-relative code protection reports a reason")
        try expect(try TextFormatting.format(listCodeResult.text, kind: "markdown") == listCodeResult.text, "List-relative code protection is idempotent")
        for math in ["$$\n#   literal\n-   raw\n$$", "\\[\n#   literal\n-   raw\n\\]", "$$ #   one-line $$", "\\[ -   one-line \\]"] {
            let source = "#   Before\n\n" + math + "\n\n##   After\n"
            let mathResult = try TextFormatting.analyze(source, kind: "markdown")
            expect(mathResult.text == "# Before\n\n" + math + "\n\n## After\n", "Explicit math fences preserve literal content while surrounding Markdown improves")
            expect(mathResult.skipped.contains { $0.reason.contains("数学") }, "Math protection reports its reason")
        }
        for opening in ["$$", "\\["] {
            let unclosedMath = "#   Before\n\n" + opening + "\n#   keep\n-   literal\n"
            try expect(try TextFormatting.format(unclosedMath, kind: "markdown") == "# Before\n\n" + opening + "\n#   keep\n-   literal\n", "Unclosed math fences retain all remaining source")
        }
        let simpleTable = "| a | longer |\n| --- | --- |\n| xx | z |"
        let expectedTable = "| a   | longer |\n| --- | ------ |\n| xx  | z      |"
        try expect(try TextFormatting.format(simpleTable, kind: "markdown") == expectedTable, "Simple table has exact expected source alignment")
        let richTable = "| 名称 | 值 |\n| :--- | ---: |\n| 中文 | `a|b` |\n| e\\|f | 👨‍👩‍👧‍👦 |"
        let richResult = try TextFormatting.format(richTable, kind: "markdown")
        expect(MarkdownTableEditing.table(in: richTable, at: 0)?.rows == MarkdownTableEditing.table(in: richResult, at: 0)?.rows, "Chinese emoji code-pipes escaped pipes and alignment survive table formatting")
        try expect(try TextFormatting.format(richResult, kind: "markdown") == richResult, "Unicode table formatting is idempotent")
        let largeTable = "| \(String(repeating: "长", count: 130)) | value |\n| --- | --- |"
        let largeTableResult = try TextFormatting.analyze(largeTable, kind: "markdown")
        expect(largeTableResult.text == largeTable && !largeTableResult.skipped.isEmpty, "Unreliably wide table is preserved with reason")
        for protected in ["第一行  \n第二行\\\n", "#不是标题\n", "[^note]:  keep  note\n", "[ref]: https://example.test \"two  spaces\"\n", "> quote  \n> next\n", "```mermaid\nflowchart LR\n A-->B\n```\n"] {
            try expect(try TextFormatting.format(protected, kind: "markdown") == protected, "Markdown protection retains source: " + String(protected.prefix(20)))
        }
        var plainOptions = TextFormatting.Options()
        plainOptions.trimTrailingWhitespace = false; plainOptions.collapseBlankLines = false; plainOptions.expandLeadingTabs = false
        let rawTXT = "\tAlpha  \n\n\n  Beta\t"
        try expect(try TextFormatting.format(rawTXT, kind: "plain", options: plainOptions) == rawTXT, "All disabled TXT rules preserve original content")
        var article = TextFormatting.Options(); article.joinWrappedLines = true
        let wrapped = "这是一段复制后被截断的\n中文正文。\n\nhello\nworld.\n\nword-\npart\n\n第十二章 标题\n标题后的正文\n\n- Item\n  continuation\n\nname  age\nAlice  20\n"
        let unwrapped = try TextFormatting.format(wrapped, kind: "plain", options: article)
        expect(unwrapped.contains("这是一段复制后被截断的中文正文。") && unwrapped.contains("hello world.") && unwrapped.contains("word-part"), "Opt-in wrapped-line joining obeys CJK Latin and preserved-hyphen boundaries")
        expect(unwrapped.contains("第十二章 标题\n标题后的正文") && unwrapped.contains("- Item\n  continuation") && unwrapped.contains("name  age\nAlice  20"), "Joining never crosses chapter list indent or column boundaries")
        article.indentParagraphs = true
        let indented = try TextFormatting.format("第一段\n\n第二段\n", kind: "txt", options: article)
        expect(indented == "　　第一段\n\n　　第二段\n", "Paragraph indent uses two full-width spaces")
        try expect(try TextFormatting.format(indented, kind: "txt", options: article) == indented, "Article rules are idempotent")
        var jsonOptions = TextFormatting.Options(); jsonOptions.indentWidth = 4; jsonOptions.compactArrays = true
        let customJSON = "{\"a\":[1,2,3],\"same\":900719925474099312345,\"same\":-0.000E+02,\"s\":\"\\u4F60\"}\n"
        let customResult = try TextFormatting.format(customJSON, kind: "json", options: jsonOptions)
        expect(customResult.contains("\n    \"a\": [1, 2, 3],") && customResult.hasSuffix("\n"), "JSON options provide four-space indentation compact arrays and preserve final newline")
        expect(customResult.contains("900719925474099312345") && customResult.contains("-0.000E+02") && customResult.contains("\\u4F60") && customResult.components(separatedBy: "\"same\"").count == 3, "Configured JSON retains every original value spelling and duplicate key")
        try expect(try TextFormatting.format(customResult, kind: "json", options: jsonOptions) == customResult, "Configured JSON is idempotent")
        jsonOptions.appendFinalNewline = true
        try expect(try TextFormatting.format("{}", kind: "json", options: jsonOptions) == "{}\n", "Final newline can be explicitly added")
        let associated = "{\n\"a\":1, // a trailing\n// b leading\n\"b\":2 /* b trailing */\n}"
        let associatedResult = try TextFormatting.format(associated, kind: "jsonc")
        expect(associatedResult.contains("\"a\": 1, // a trailing\n") && associatedResult.contains("// b leading\n  \"b\": 2 /* b trailing */"), "JSONC trailing and leading comments retain original association")
        for fixture in ["{\"a\":}\n", "[01]", "/* open", String(repeating: "[", count: 130) + "0" + String(repeating: "]", count: 130)] {
            let diagnostic = TextFeatures.diagnostic(fixture, kind: .jsonc)
            do { _ = try TextFormatting.format(fixture, kind: "jsonc"); fatalError("invalid fixture accepted") }
            catch { expect(error.localizedDescription == diagnostic, "Formatting and diagnostics share the same parser error") }
        }
        for (fixture, kind) in [(html, "markdown"), (customJSON, "json"), ("é  \n😀e\u{301}  \r\n", "plain"), ("a\n\n\nb\n", "plain"), ("a\n", "plain"), ("\n\n", "plain")] {
            let result = try TextFormatting.analyze(fixture, kind: kind)
            let rebuilt = NSMutableString(string: fixture)
            for edit in result.edits.reversed() { rebuilt.replaceCharacters(in: edit.range, with: edit.replacement) }
            expect((rebuilt as String).utf8.elementsEqual(result.text.utf8), "Complete UTF16 edits exactly rebuild output including CRLF emoji and combining marks")
            expect(result.changedCount == result.edits.count, "Change count is the number of nonoverlapping edits")
        }
        for kind in ["plain", "markdown", "json", "jsonc", "xml", "python"] {
            var polls = 0
            let input = kind == "json" || kind == "jsonc" ? "[" + Array(repeating: "1", count: 20_000).joined(separator: ",") + "]" : kind == "xml" ? "<root>" + String(repeating: "<x/>", count: 10_000) + "</root>" : String(repeating: "line  \n", count: 10_000)
            do { _ = try TextFormatting.analyze(input, kind: kind, cancelled: { polls += 1; return polls > 8 }); fatalError("cancellation ignored for " + kind) }
            catch is CancellationError { expect(polls <= 10, "Cancellation is polled during " + kind + " processing") }
        }
        for kind in ["plain", "markdown", "xml", "python"] {
            var ending = TextFormatting.Options(); ending.appendFinalNewline = true
            let source = kind == "xml" ? "<root/>" : "正文"
            try expect(try TextFormatting.format(source, kind: kind, options: ending) == source + "\n", "Append final newline applies to " + kind)
            try expect(try TextFormatting.format(source + "\n", kind: kind).hasSuffix("\n"), "Default options preserve the final newline for " + kind)
        }
        try expect(try TextFormatting.analyze("<root/>", kind: "xml").skipped.isEmpty, "Unchanged simple XML is not falsely reported as protected")
        let mixed = try TextFormatting.analyze("<p>Hello <b>bold</b> world</p>", kind: "xml")
        expect(mixed.skipped.count == 1 && mixed.skipped[0].reason.contains("混合"), "Mixed XML reports the actual protected subtree")
        let cdata = try TextFormatting.analyze("<r><a/><p><![CDATA[  keep  ]]></p></r>", kind: "xml")
        expect(cdata.skipped.count == 1 && cdata.skipped[0].range.location == 7 && cdata.skipped[0].reason.contains("CDATA"), "XML protected ranges refer to the original nested source")
        // A broad rewrite exercises bounded-diff fallback without losing output.
        let many = String(repeating: "  line  \n", count: 55_000)
        let started = ProcessInfo.processInfo.systemUptime
        let manyResult = try TextFormatting.analyze(many, kind: "plain")
        expect(manyResult.text == String(repeating: "  line\n", count: 55_000), "Large formatting produces complete output")
        expect(ProcessInfo.processInfo.systemUptime - started < 8, "Near-limit repeated-line work is bounded")
    }
    /// Optional real document remains local and read-only; no fixture content or
    /// source path is copied into test output or repository artifacts.
    private static func privateFixture(_ url: URL) throws {
        _ = NSApplication.shared
        let bytes = try Data(contentsOf: url)
        let text = String(decoding: bytes, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let result = try TextFormatting.analyze(text, kind: "markdown")
        let protectedSVG = result.skipped.filter { $0.reason.contains("SVG") && (text as NSString).substring(with: $0.range).contains("<svg") }
        expect(!protectedSVG.isEmpty, "Local real-document SVG protection is recognized")
        for skip in protectedSVG {
            let original = (text as NSString).substring(with: skip.range)
            expect(result.text.contains(original), "Local real-document SVG source remains identical after LF normalization")
        }
        let palette = EditorPalette(background: .white, foreground: .black, muted: .gray,
            accent: .systemBlue, string: .systemGreen, number: .systemOrange, comment: .gray, key: .systemPurple)
        let original = TextFeatures.markdownPreview(text, palette: palette, fontSize: 16)
        let formatted = TextFeatures.markdownPreview(result.text, palette: palette, fontSize: 16)
        func imageSizes(_ value: NSAttributedString) -> [NSSize] {
            var sizes: [NSSize] = []
            value.enumerateAttribute(.attachment, in: NSRange(location: 0, length: value.length)) { attachment, _, _ in
                if let attachment = attachment as? NSTextAttachment, let image = attachment.image { sizes.append(image.size) }
            }
            return sizes
        }
        let beforeImages = imageSizes(original), afterImages = imageSizes(formatted)
        expect(!beforeImages.isEmpty && beforeImages == afterImages, "Local real-document graphics render at unchanged dimensions")
        try expect(try TextFormatting.format(result.text, kind: "markdown") == result.text, "Local real-document formatting is idempotent")
        try expect(try Data(contentsOf: url) == bytes, "Local real-document disk bytes remain untouched")
    }
    private static func expect(_ condition: @autoclosure () throws -> Bool, _ detail: String) rethrows {
        guard try condition() else { fatalError(detail) }; checks += 1
    }
    private static func expectThrows(_ detail: String, _ action: () throws -> Void) {
        do { try action(); fatalError(detail) } catch { checks += 1 }
    }
}
