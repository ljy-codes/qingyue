import Foundation
import Darwin

@main
struct EPUBBookTests {
    static var checks = 0
    static var root: URL!

    static func main() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("EPUBBookTests-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        try testEPUB3()
        try testEPUB2()
        try testFallbackTitles()
        try testMissingAndUnsupported()
        try testPathsAndLimits()
        try testNamedEntitiesAndLiterals()
        try testCompatibleResourcesAndNavigation()
        try testFontFallback()
        print("EPUBBookTests: \(checks) checks passed")
    }

    static let container = """
    <?xml version="1.0" encoding="UTF-8"?>
    <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0"><rootfiles><rootfile full-path="OPS/book.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
    """

    static func package(version: String = "3.0", extraMetadata: String = "", extraManifest: String = "", extraSpine: String = "", toc: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" unique-identifier="book-id" version="\(version)">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>测试 &amp; 阅读</dc:title><dc:creator>甲作者</dc:creator><dc:creator>乙作者</dc:creator><dc:identifier id="wrong-id">wrong</dc:identifier><dc:identifier id="book-id">urn:test:epub</dc:identifier>\(extraMetadata)</metadata>
        <manifest><item id="second" href="text/two.xhtml" media-type="application/xhtml+xml"/><item id="first" href="text/one.xhtml" media-type="application/xhtml+xml"/><item id="style" href="styles/main.css" media-type="text/css"/><item id="cover" href="images/cover.png" media-type="image/png" properties="cover-image"/>\(extraManifest)</manifest>
        <spine \(toc)><itemref idref="first"/><itemref idref="second"/>\(extraSpine)</spine></package>
        """
    }

    static func entries(opf: String? = nil) -> [(String, Data)] {
        [
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(container.utf8)),
            ("OPS/book.opf", Data((opf ?? package()).utf8)),
            ("OPS/text/one.xhtml", Data("<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><h1 id=\"start\">第一章</h1><p>只读正文😀</p></body></html>".utf8)),
            ("OPS/text/two.xhtml", Data("<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>第二章</p></body></html>".utf8)),
            ("OPS/styles/main.css", Data("body { color: #123456; }".utf8)),
            ("OPS/images/cover.png", Data([137, 80, 78, 71]))
        ]
    }

    static func testEPUB3() throws {
        let nav = """
        <!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml" xmlns:epub="http://www.idpf.org/2007/ops"><body>
        <nav epub:type="landmarks"><ol><li><a href="../text/two.xhtml">不用的目录</a></li></ol></nav>
        <nav epub:type="toc"><ol><li><a href="../text/one.xhtml#start">第一<span>章</span></a><ol><li><a href="../text/two.xhtml">第二章</a></li></ol></li></ol></nav>
        </body></html>
        """
        let opf = package(extraManifest: "<item id=\"nav\" href=\"navigation/nav.xhtml\" media-type=\"application/xhtml+xml\" properties=\"nav\"/>")
        let all = entries(opf: opf) + [("OPS/navigation/nav.xhtml", Data(nav.utf8))]
        let storedURL = try writeZIP("stored.epub", all)
        let book = try EPUBBook.open(storedURL)
        expect(book.title == "测试 & 阅读", "Unicode metadata and XML entities")
        expect(book.author == "甲作者、乙作者", "Multiple authors")
        expect(book.identifier == "urn:test:epub", "Unique identifier selects the named dc:identifier")
        expect(book.fingerprint.count == 64, "Stable SHA-256 file identity")
        expect(book.spine.map(\.id) == ["first", "second"], "Spine order wins over manifest order")
        expect(book.spine.map(\.title) == ["第一章", "第二章"], "Navigation supplies readable chapter titles")
        expect(book.navigation.count == 1 && book.navigation[0].children.count == 1, "Nested EPUB3 toc is retained")
        expect(book.navigation[0].href == "OPS/text/one.xhtml#start", "Nested navigation path and fragment")
        expect(book.coverHref == "OPS/images/cover.png", "EPUB3 cover-image metadata")
        expect(book.mediaType(for: "OPS/styles/main.css") == "text/css", "Manifest MIME types")
        expect(book.chapterIndex(for: "OPS/text/two.xhtml#paragraph") == 1, "Fragment links locate their spine chapter")
        let relativeCSS = try book.resolve("../styles/main.css?cache=1#sheet", relativeTo: "OPS/text/one.xhtml")
        expect(relativeCSS == "OPS/styles/main.css#sheet", "Relative CSS references normalize locally")
        let fragment = try book.resolve("#start", relativeTo: "OPS/text/one.xhtml")
        expect(fragment == "OPS/text/one.xhtml#start", "Fragment-only references")
        let encoded = try book.resolve("../text/%6Fne.xhtml", relativeTo: "OPS/navigation/nav.xhtml")
        expect(encoded == "OPS/text/one.xhtml", "Percent-encoded href")
        let firstResource = try book.readResource(book.spine[0].href)
        expect(firstResource == all.first(where: { $0.0 == "OPS/text/one.xhtml" })!.1, "Stored ZIP resource reads exact bytes")
        let repeatedFingerprint = try EPUBBook.open(storedURL).fingerprint
        expect(repeatedFingerprint == book.fingerprint, "Repeated opens preserve identity")
        // Exercise the system deflate decoder with a ZIP created by the operating system.
        let deflatedURL = try writeDeflatedZIP("deflated.epub", all)
        let deflated = try EPUBBook.open(deflatedURL)
        let deflatedResource = try deflated.readResource("OPS/text/one.xhtml")
        let storedResource = try book.readResource("OPS/text/one.xhtml")
        expect(deflatedResource == storedResource, "Deflated ZIP reads exact resource bytes")
        let deflatedBytes = try Data(contentsOf: deflatedURL)
        expect(deflatedBytes.range(of: Data([0x08, 0x00])) != nil, "Deflate archive contains compression method 8")
        try Data("changed".utf8).write(to: storedURL)
        let snapshotResource = try book.readResource("OPS/styles/main.css")
        expect(snapshotResource == Data("body { color: #123456; }".utf8), "Open book keeps an immutable snapshot when source changes")
        expectError("Non-manifest resource is unavailable") { _ = try book.readResource("OPS/book.opf") }
    }

    static func testEPUB2() throws {
        let ncx = """
        <?xml version="1.0"?><!DOCTYPE ncx PUBLIC "-//NISO//DTD ncx 2005-1//EN" "http://www.daisy.org/z3986/2005/ncx-2005-1.dtd">
        <ncx xmlns="http://www.daisy.org/z3986/2005/ncx/"><navMap><navPoint id="a"><navLabel><text>旧版 第一章</text></navLabel><content src="../text/one.xhtml#start"/><navPoint id="b"><navLabel><text>旧版 第二章</text></navLabel><content src="../text/two.xhtml"/></navPoint></navPoint></navMap></ncx>
        """
        let opf = package(version: "2.0", extraMetadata: "<meta name=\"cover\" content=\"cover\"/>", extraManifest: "<item id=\"ncx\" href=\"toc/toc.ncx\" media-type=\"application/x-dtbncx+xml\"/>", extraSpine: "<itemref idref=\"first\" linear=\"no\"/>", toc: "toc=\"ncx\"")
            .replacingOccurrences(of: " properties=\"cover-image\"", with: "")
        let url = try writeZIP("epub2.epub", entries(opf: opf) + [("OPS/toc/toc.ncx", Data(ncx.utf8))])
        let book = try EPUBBook.open(url)
        expect(book.navigation.first?.title == "旧版 第一章", "EPUB2 NCX label")
        expect(book.navigation.first?.children.first?.href == "OPS/text/two.xhtml", "Nested NCX navigation")
        expect(book.spine.map(\.title) == ["旧版 第一章", "旧版 第二章"], "NCX titles take precedence over page headings")
        expect(book.spine.count == 2, "Nonlinear item does not interrupt normal reading order")
        expect(book.coverHref == "OPS/images/cover.png", "EPUB2 cover id is recognized")
        let withoutNav = try EPUBBook.open(writeZIP("no-nav.epub", entries()))
        expect(withoutNav.navigation.map(\.href) == withoutNav.spine.map(\.href), "Spine is a usable fallback table of contents")
        expect(withoutNav.spine.map(\.title) == ["第一章", "第二章"], "Fallback chapter labels use page headings or text")
    }

    static func testFallbackTitles() throws {
        func page(_ body: String, title: String = "测试 &amp; 阅读", head: String = "") -> String {
            "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head><title>\(title)</title>\(head)</head><body>\(body)</body></html>"
        }
        func book(_ name: String, _ first: String, _ second: String, opf: String? = nil) throws -> EPUBBook {
            let resources = entries(opf: opf).map { path, data -> (String, Data) in
                if path == "OPS/text/one.xhtml" { return (path, Data(first.utf8)) }
                if path == "OPS/text/two.xhtml" { return (path, Data(second.utf8)) }
                return (path, data)
            }
            return try EPUBBook.open(writeZIP(name, resources))
        }
        let prose = String(repeating: "这是一段用于测试的普通正文，不是标题。", count: 30)
        let neutral = try book("fallback-prose.epub", page("<p>\(prose)</p>"), page("<p>普通的简短开场白</p>"))
        expect(neutral.spine.map(\.title) == ["内容 1", "内容 2"], "Neither long nor short ordinary prose becomes a chapter title")
        expect(neutral.navigation.map(\.title) == ["内容 1", "内容 2"], "Missing navigation uses the same neutral page labels")
        let generic = try book("fallback-generic.epub", page("<p>\(prose)</p>", title: "Cover"), page("<p>\(prose)</p>", title: "Untitled Document"))
        expect(generic.spine.map(\.title) == ["内容 1", "内容 2"], "Generic document titles are ignored without cover evidence")
        let documentTitle = try book("fallback-document-title.epub", page("<p>\(prose)</p>", title: "独立附录"), page("<p>\(prose)</p>", title: String(repeating: "过长标题", count: 40)))
        expect(documentTitle.spine.map(\.title) == ["独立附录", "内容 2"], "Meaningful document titles are accepted within a fixed length")
        let lowHeadings = try book("fallback-h5-h6.epub", page("<h5>第五级标题</h5><p>\(prose)</p>"), page("<h6>第六级标题</h6><p>\(prose)</p>"))
        expect(lowHeadings.spine.map(\.title) == ["第五级标题", "第六级标题"], "All six XHTML heading levels are recognized")
        let longHeading = try book("fallback-long-heading.epub", page("<h1>\(String(repeating: "很长的正式标题", count: 30))</h1>"), page("<p>开场内容</p><p>第三章 后文提及的章名</p>"))
        expect(longHeading.spine[0].title.count == 81 && longHeading.spine[0].title.hasSuffix("…"), "Explicit headings have a bounded display length")
        expect(longHeading.spine[1].title == "内容 2", "A later paragraph cannot relabel an ordinary content page")
        let cover = try book("fallback-cover.epub", page("<svg xmlns=\"http://www.w3.org/2000/svg\" xmlns:xlink=\"http://www.w3.org/1999/xlink\"><image xlink:href=\"../images/cover.png\"/></svg>", title: "Cover"), page("<img src=\"../images/other.png\"/>", title: "Cover"))
        expect(cover.spine.map(\.title) == ["封面", "内容 2"], "The metadata cover image identifies an SVG cover without mislabeling other image pages")
        let calibreCover = try book("fallback-calibre-cover.epub", page("<p>封面文字</p>", head: "<meta name=\"calibre:cover\" content=\"true\"/>"), page("<p role=\"heading\">附录资料</p>"))
        expect(calibreCover.spine.map(\.title) == ["封面", "附录资料"], "Explicit cover metadata and semantic paragraph headings are retained")
        let guidePackage = package().replacingOccurrences(of: "</package>", with: "<guide><reference type=\"cover\" href=\"text/one.xhtml\"/></guide></package>")
        let guideCover = try book("fallback-guide-cover.epub", page("<p>封面文字</p>"), page("<p>第二章</p>"), opf: guidePackage)
        expect(guideCover.spine[0].title == "封面", "EPUB2 guide metadata identifies a cover document")
        let creatorPackage = package().replacingOccurrences(of: "甲作者", with: "[美] 原创作者 [Producer, Source]")
        let creator = try book("producer-metadata.epub", page("<h1>一</h1>"), page("<h2>二</h2>"), opf: creatorPackage)
        expect(creator.author == "[美] 原创作者、乙作者", "Calibre Producer suffix is removed without discarding the author")
    }

    static func testMissingAndUnsupported() throws {
        let missing = entries().filter { $0.0 != "OPS/text/two.xhtml" }
        expectError("Missing spine resource is rejected") { _ = try EPUBBook.open(writeZIP("missing.epub", missing)) }
        let missingCSS = try EPUBBook.open(writeZIP("missing-css.epub", entries().filter { $0.0 != "OPS/styles/main.css" }))
        expectError("Missing optional asset fails explicitly when requested") { _ = try missingCSS.readResource("OPS/styles/main.css") }
        expectError("Encryption metadata is rejected") { _ = try EPUBBook.open(writeZIP("encrypted.epub", entries() + [("META-INF/encryption.xml", Data("<encryption/>".utf8))])) }
        expectError("Fixed layout is rejected") { _ = try EPUBBook.open(writeZIP("fixed.epub", entries(opf: package(extraMetadata: "<meta property=\"rendition:layout\">pre-paginated</meta>")))) }
        let remote = try EPUBBook.open(writeZIP("remote.epub", entries(opf: package(extraManifest: "<item id=\"remote\" href=\"https://example.test/style.css\" media-type=\"text/css\"/>"))))
        expect(remote.spine.count == 2, "Unused remote resources are skipped without fetching")
        let malicious = package().replacingOccurrences(of: "<package ", with: "<!DOCTYPE package [<!ENTITY attack SYSTEM 'file:///etc/passwd'>]><package ")
        expectError("External entity declarations never resolve") { _ = try EPUBBook.open(writeZIP("entity.epub", entries(opf: malicious))) }
        let expansion = package().replacingOccurrences(of: "<package ", with: "<!DOCTYPE package [<!ENTITY a '123'><!ENTITY b '&a;&a;'>]><package ")
        expectError("Internal entity declarations are rejected before expansion") { _ = try EPUBBook.open(writeZIP("expansion.epub", entries(opf: expansion))) }
        expectError("Encrypted ZIP flag is rejected") { _ = try EPUBBook.open(writeZIP("encrypted-flag.epub", entries(), encrypted: true)) }
        expectError("Corrupt ZIP is rejected") { _ = try EPUBBook.open(writeZIP("corrupt.epub", [("not an epub", Data([1]))])) }
        let utf16 = entries().map { $0.0 == "OPS/book.opf" ? ($0.0, package().replacingOccurrences(of: "UTF-8", with: "UTF-16").data(using: .utf16)!) : $0 }
        let utf16Book = try EPUBBook.open(writeZIP("utf16.epub", utf16))
        expect(utf16Book.title == "测试 & 阅读", "UTF-16 package XML is supported securely")
    }

    static func testPathsAndLimits() throws {
        for (index, path) in ["../escape", "/absolute", "OPS/../../escape", "OPS\\escape", "C:/escape", "OPS/./one", "OPS//one"].enumerated() {
            expectError("Unsafe ZIP member \(path) is rejected") { _ = try EPUBBook.open(writeZIP("path-\(index).epub", entries() + [(path, Data([1]))])) }
        }
        expectError("Duplicate ZIP members are rejected") { _ = try EPUBBook.open(writeZIP("duplicate.epub", entries() + [("mimetype", Data([1]))])) }
        let book = try EPUBBook.open(writeZIP("paths.epub", entries()))
        for path in ["../../../escape", "https://example.test/book", "//example.test/book", "/absolute", "%2e%2e/%2e%2e/%2e%2e/escape", "%2Fabsolute", "..%5cescape", "file:///etc/passwd"] {
            expectError("Unsafe reference \(path) is rejected") { _ = try book.resolve(path, relativeTo: "OPS/text/one.xhtml") }
        }
        var limits = EPUBBook.Limits()
        limits.entryCount = 2
        expectError("Entry count budget") { _ = try EPUBBook.open(writeZIP("count.epub", entries()), limits: limits) }
        limits = EPUBBook.Limits(); limits.entryBytes = 40
        expectError("Individual expanded entry budget") { _ = try EPUBBook.open(writeZIP("entry.epub", entries()), limits: limits) }
        limits = EPUBBook.Limits(); limits.expandedBytes = 50
        expectError("Total expansion budget") { _ = try EPUBBook.open(writeZIP("expanded.epub", entries()), limits: limits) }
        limits = EPUBBook.Limits(); limits.xmlBytes = 20
        expectError("XML document budget") { _ = try EPUBBook.open(writeZIP("xml-limit.epub", entries()), limits: limits) }
        limits = EPUBBook.Limits(); limits.archiveBytes = 10
        expectError("Compressed archive budget") { _ = try EPUBBook.open(writeZIP("archive-limit.epub", entries()), limits: limits) }
        expectError("Huge declared size rejected without allocating expanded bytes") { _ = try EPUBBook.open(writeZIP("declared.epub", entries(), declaredSize: UInt32.max)) }
        let deep = String(repeating: "<x>", count: 140) + String(repeating: "</x>", count: 140)
        expectError("XML nesting budget") { _ = try EPUBBook.open(writeZIP("deep.epub", entries().map { $0.0 == "META-INF/container.xml" ? ($0.0, Data(deep.utf8)) : $0 })) }
    }

    static func testNamedEntitiesAndLiterals() throws {
        let names = "&nbsp;&mdash;&ndash;&ldquo;&rdquo;&lsquo;&rsquo;&hellip;&copy;&middot;&eacute;&Alpha;&sum;"
        let normalized = try EPUBXML.normalizedSource(Data(("<p title='&copy;'>" + names + "&amp;&lt;&gt;&quot;&apos;&#169;&#xA9;</p>").utf8))
        expect(normalized.contains("title='&#169;'"), "Named character references in attributes are normalized")
        expect(normalized.contains("&#160;&#8212;&#8211;&#8220;&#8221;&#8216;&#8217;&#8230;&#169;&#183;&#233;&#913;&#8721;"), "HTML4 punctuation, spaces, accents, Greek and symbols use a fixed vocabulary")
        expect(normalized.contains("&amp;&lt;&gt;&quot;&apos;&#169;&#xA9;"), "XML predefined and numeric references retain their spelling")
        let literal = "<p><!-- <!ENTITY note '1'> &nbsp; --><![CDATA[<!ENTITY sample '1'> &copy;]]>&copy;</p>"
        let literalNormalized = try EPUBXML.normalizedSource(Data(literal.utf8))
        expect(literalNormalized == literal.replacingOccurrences(of: "]]>&copy;", with: "]]>&#169;"), "CDATA and comments retain literal entity-like text")
        let instruction = "<?example text=\"<!ENTITY sample '1'>\"?><p>&copy;</p>"
        try expect(try EPUBXML.normalizedSource(Data(instruction.utf8)).contains("text=\"<!ENTITY sample '1'>\""), "Processing-instruction text is not a declaration")
        let safeOPF = package().replacingOccurrences(of: "测试 &amp; 阅读", with: "<![CDATA[指南 <!ENTITY sample '1'> &nbsp;]]>")
            .replacingOccurrences(of: "<manifest>", with: "<!-- <!ENTITY documentation 'example'> --><manifest>")
        let literalBook = try EPUBBook.open(writeZIP("entity-literals.epub", entries(opf: safeOPF)))
        expect(literalBook.title == "指南 <!ENTITY sample '1'> &nbsp;", "Literal entity declaration examples remain readable in metadata")
        for declaration in ["<!ENTITY a 'value'>", "<!ENTITY a SYSTEM 'file:///etc/passwd'>", "<!ENTITY % a SYSTEM 'https://example.test/dtd'>"] {
            expectError("Actual declarations remain forbidden after a comment") {
                _ = try EPUBXML.normalizedSource(Data(("<!DOCTYPE package [<!-- safe <!ENTITY literal -->" + declaration + "]><package/>").utf8))
            }
        }
        let namedOPF = package().replacingOccurrences(of: "测试 &amp; 阅读", with: "书名&mdash;&ldquo;引用&rdquo;&copy; &eacute;")
        let entityBook = try EPUBBook.open(writeZIP("entity-metadata.epub", entries(opf: namedOPF)))
        expect(entityBook.title == "书名—“引用”© é", "OPF HTML4 entities reach metadata without dropped text")
        let page = "<!DOCTYPE html PUBLIC '-//W3C//DTD XHTML 1.1//EN' 'http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd'><html><body><h1>第一章&mdash;&ldquo;标题&rdquo;&copy;</h1></body></html>"
        let pageEntries = entries().map { $0.0 == "OPS/text/one.xhtml" ? ($0.0, Data(page.utf8)) : $0 }
        let pageBook = try EPUBBook.open(writeZIP("entity-fallback-title.epub", pageEntries))
        expect(pageBook.spine[0].title == "第一章—“标题”©", "External XHTML DTD is unnecessary for a complete fallback heading")
        for encoding in [String.Encoding.utf16, .utf16LittleEndian, .utf16BigEndian] {
            let text = namedOPF.replacingOccurrences(of: "UTF-8", with: "UTF-16")
            let resources = entries().map { $0.0 == "OPS/book.opf" ? ($0.0, text.data(using: encoding)!) : $0 }
            let book = try EPUBBook.open(writeZIP("entity-utf16-\(encoding.rawValue).epub", resources))
            expect(book.title == "书名—“引用”© é", "UTF-16 variants normalize entities before parsing")
            let attack = "<?xml version='1.0' encoding='UTF-16'?><!DOCTYPE x [<!ENTITY a 'no'>]><x/>"
            expectError("UTF-16 entity declarations are rejected") { _ = try EPUBXML.normalizedSource(attack.data(using: encoding)!) }
        }
        expectError("NUL in decoded XML is rejected") { _ = try EPUBXML.normalizedSource(Data("<x>\0</x>".utf8)) }
    }

    static func testCompatibleResourcesAndNavigation() throws {
        let nav = """
        <html xmlns:epub="http://www.idpf.org/2007/ops"><body><nav epub:type="toc"><ol>
        <li><a href="text/one.xhtml#start">第一&mdash;章</a></li>
        <li><a href="missing.xhtml">坏链接</a></li><li><a href="https://example.test/">外链</a></li>
        <li><a href="missing.xhtml">分组&nbsp;标题</a><ol><li><a href="text/two.xhtml">第二&copy;章</a></li></ol></li>
        <li><span>空分组</span></li><li><a href="../../outside.xhtml">越界</a></li>
        </ol></nav></body></html>
        """
        let navOPF = package(extraManifest: "<item id='nav' href='nav.xhtml' media-type='application/xhtml+xml' properties='nav'/>")
        let navBook = try EPUBBook.open(writeZIP("tolerant-nav.epub", entries(opf: navOPF) + [("OPS/nav.xhtml", Data(nav.utf8))]))
        expect(navBook.navigation.count == 2, "Bad, empty and external NAV items are filtered individually")
        expect(navBook.navigation[0].title == "第一—章", "NAV named entities preserve labels")
        expect(navBook.navigation[1].children.first?.title == "第二©章", "Valid children survive a broken parent link")
        expect(navBook.navigation[1].href == "OPS/text/two.xhtml", "A structural navigation group targets its valid child")
        let ncx = """
        <ncx><navMap><navPoint><navLabel><text>坏</text></navLabel><content src='gone.xhtml'/></navPoint>
        <navPoint><navLabel><text>第一&mdash;章</text></navLabel><content src='text/one.xhtml#start'/></navPoint>
        <navPoint><navLabel><text>外部</text></navLabel><content src='https://example.test'/><navPoint><navLabel><text>第二&copy;章</text></navLabel><content src='text/two.xhtml'/></navPoint></navPoint></navMap></ncx>
        """
        let ncxOPF = package(version: "2.0", extraManifest: "<item id='ncx' href='toc.ncx' media-type='application/x-dtbncx+xml'/>", toc: "toc='ncx'")
        let ncxBook = try EPUBBook.open(writeZIP("tolerant-ncx.epub", entries(opf: ncxOPF) + [("OPS/toc.ncx", Data(ncx.utf8))]))
        expect(ncxBook.navigation.count == 2 && ncxBook.navigation[1].children.first?.title == "第二©章", "NCX filters bad links while retaining valid labels and descendants")
        let remoteManifest = "<item id='remote' href='https://example.test/chapter.xhtml' media-type='application/xhtml+xml'/>"
        expectError("A remote linear spine chapter remains unsupported") { _ = try EPUBBook.open(writeZIP("remote-spine.epub", entries(opf: package(extraManifest: remoteManifest, extraSpine: "<itemref idref='remote'/>")))) }
        expectError("Duplicate IDs remain invalid even when a remote resource was skipped") { _ = try EPUBBook.open(writeZIP("remote-duplicate.epub", entries(opf: package(extraManifest: remoteManifest + remoteManifest)))) }
        expectError("Local file URLs are not treated as optional network resources") { _ = try EPUBBook.open(writeZIP("local-file-url.epub", entries(opf: package(extraManifest: "<item id='file' href='file:///etc/passwd' media-type='text/css'/>")))) }
        let supplements = "<item id='svg' href='supplement.svg' media-type='image/svg+xml'/>" + remoteManifest
        let nonlinear = try EPUBBook.open(writeZIP("nonlinear-supplement.epub", entries(opf: package(extraManifest: supplements, extraSpine: "<itemref idref='svg' linear='no'/><itemref idref='remote' linear='no'/>"))))
        expect(nonlinear.spine.count == 2, "Nonlinear SVG and remote supplements do not block normal reading")
        let encodedContainer = container.replacingOccurrences(of: "OPS/book.opf", with: "OPS/my%20book.opf")
        let encoded = entries().map { path, data in
            path == "META-INF/container.xml" ? (path, Data(encodedContainer.utf8)) : (path == "OPS/book.opf" ? ("OPS/my book.opf", data) : (path, data))
        }
        try expect(try EPUBBook.open(writeZIP("encoded-container.epub", encoded)).spine.count == 2, "Percent-encoded container paths fall back to a decoded ZIP member")
        let literalPercent = encoded.map { $0.0 == "OPS/my book.opf" ? ("OPS/my%20book.opf", $0.1) : $0 }
        try expect(try EPUBBook.open(writeZIP("literal-percent-container.epub", literalPercent)).spine.count == 2, "A literal percent-encoded ZIP name takes precedence")
        let traversal = entries().map { $0.0 == "META-INF/container.xml" ? ($0.0, Data(container.replacingOccurrences(of: "OPS/book.opf", with: "OPS/%2e%2e/%2e%2e/book.opf").utf8)) : $0 }
        expectError("Container decoding never permits traversal") { _ = try EPUBBook.open(writeZIP("encoded-container-escape.epub", traversal)) }
    }

    static func testFontFallback() throws {
        let fontPath = "OPS/fonts/embedded.otf"
        let font = "<item id='font' href='fonts/embedded.otf' media-type='font/otf'/>"
        func encrypted(_ algorithm: String, path: String = "OPS/fonts/embedded.otf") -> Data {
            Data("<encryption xmlns='urn:oasis:names:tc:opendocument:xmlns:container'><EncryptedData xmlns='http://www.w3.org/2001/04/xmlenc#'><EncryptionMethod Algorithm='\(algorithm)'/><CipherData><CipherReference URI='\(path)'/></CipherData></EncryptedData></encryption>".utf8)
        }
        for (index, algorithm) in ["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"].enumerated() {
            let resources = entries(opf: package(extraManifest: font)) + [(fontPath, Data([1, 2, 3, 4])), ("META-INF/encryption.xml", encrypted(algorithm))]
            let book = try EPUBBook.open(writeZIP("font-fallback-\(index).epub", resources))
            expect(book.spine.count == 2 && book.warnings.count == 1, "Known font obfuscation allows system-font reading and reports the fallback")
            expect(book.mediaType(for: fontPath) == nil, "An obfuscated embedded font is not a readable publication resource")
            expectError("Skipped font bytes cannot be requested") { _ = try book.readResource(fontPath) }
            try expect(try book.readResource("OPS/text/one.xhtml").contains(Data("只读正文".utf8)), "Readable chapter bytes remain intact")
        }
        for (index, target) in ["OPS/text/one.xhtml", "OPS/images/cover.png", "OPS/styles/main.css", "OPS/missing.otf", "../outside.otf"].enumerated() {
            let resources = entries(opf: package(extraManifest: font)) + [(fontPath, Data([1, 2])), ("META-INF/encryption.xml", encrypted("http://www.idpf.org/2008/embedding", path: target))]
            expectError("Non-font and invalid encrypted targets remain rejected") { _ = try EPUBBook.open(writeZIP("encrypted-nonfont-\(index).epub", resources)) }
        }
        let unknown = entries(opf: package(extraManifest: font)) + [(fontPath, Data([1, 2])), ("META-INF/encryption.xml", encrypted("urn:example:unknown"))]
        expectError("Unknown protection algorithms remain unsupported") { _ = try EPUBBook.open(writeZIP("unknown-protection.epub", unknown)) }
        let disguised = entries(opf: package(extraManifest: font.replacingOccurrences(of: "font/otf", with: "application/xhtml+xml"))) + [(fontPath, Data([1, 2])), ("META-INF/encryption.xml", encrypted("http://www.idpf.org/2008/embedding"))]
        expectError("A font-shaped filename does not bypass its manifest media type") { _ = try EPUBBook.open(writeZIP("disguised-font.epub", disguised)) }
        var limits = EPUBBook.Limits(); limits.xmlBytes = 2_048
        let largeEncryption = encrypted("http://www.idpf.org/2008/embedding") + Data(String(repeating: " ", count: 2_048).utf8)
        let largeMetadata = entries(opf: package(extraManifest: font)) + [(fontPath, Data([1, 2])), ("META-INF/encryption.xml", largeEncryption)]
        expectError("Encryption XML remains subject to the XML budget") { _ = try EPUBBook.open(writeZIP("font-xml-budget.epub", largeMetadata), limits: limits) }
    }

    static func expect(_ condition: @autoclosure () throws -> Bool, _ message: String) rethrows {
        checks += 1
        if try !condition() { fputs("FAIL: \(message)\n", stderr); exit(1) }
    }

    static func expectError(_ message: String, _ action: () throws -> Void) {
        checks += 1
        do { try action(); fputs("FAIL: \(message) did not throw\n", stderr); exit(1) }
        catch { guard error is EPUBError else { fputs("FAIL: \(message): unexpected \(error)\n", stderr); exit(1) } }
    }

    /// Minimal stored ZIP builder; the fixtures contain no existing book content.
    static func writeZIP(_ name: String, _ entries: [(String, Data)], encrypted: Bool = false, declaredSize: UInt32? = nil) throws -> URL {
        var bytes = Data(), central = Data()
        for (path, contents) in entries {
            let name = Data(path.utf8), offset = UInt32(bytes.count), crc = crc32(contents)
            let size = declaredSize ?? UInt32(contents.count), flags: UInt16 = encrypted ? 0x0801 : 0x0800
            bytes.le(UInt32(0x04034b50)); bytes.le(UInt16(20)); bytes.le(flags); bytes.le(UInt16(0)); bytes.le(UInt16(0)); bytes.le(UInt16(0))
            bytes.le(crc); bytes.le(UInt32(contents.count)); bytes.le(size); bytes.le(UInt16(name.count)); bytes.le(UInt16(0)); bytes.append(name); bytes.append(contents)
            central.le(UInt32(0x02014b50)); central.le(UInt16(20)); central.le(UInt16(20)); central.le(flags); central.le(UInt16(0)); central.le(UInt16(0)); central.le(UInt16(0))
            central.le(crc); central.le(UInt32(contents.count)); central.le(size); central.le(UInt16(name.count)); central.le(UInt16(0)); central.le(UInt16(0)); central.le(UInt16(0)); central.le(UInt16(0)); central.le(UInt32(0)); central.le(offset); central.append(name)
        }
        let centralOffset = UInt32(bytes.count); bytes.append(central)
        bytes.le(UInt32(0x06054b50)); bytes.le(UInt16(0)); bytes.le(UInt16(0)); bytes.le(UInt16(entries.count)); bytes.le(UInt16(entries.count)); bytes.le(UInt32(central.count)); bytes.le(centralOffset); bytes.le(UInt16(0))
        let url = root.appendingPathComponent(name); try bytes.write(to: url); return url
    }

    static func writeDeflatedZIP(_ name: String, _ entries: [(String, Data)]) throws -> URL {
        let directory = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        for (path, data) in entries {
            let url = directory.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        let url = root.appendingPathComponent(name)
        let process = Process(); process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.arguments = ["-q", "-9", "-X", url.path] + entries.map { $0.0 }
        process.currentDirectoryURL = directory
        try process.run(); process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw EPUBError.invalidArchive("Fixture ZIP creation failed") }
        return url
    }

    static func crc32(_ data: Data) -> UInt32 {
        var value = UInt32.max
        for byte in data {
            value ^= UInt32(byte)
            for _ in 0..<8 { value = value & 1 == 0 ? value >> 1 : (value >> 1) ^ 0xedb88320 }
        }
        return ~value
    }
}

private extension Data {
    mutating func le<T: FixedWidthInteger>(_ value: T) {
        var little = value.littleEndian
        Swift.withUnsafeBytes(of: &little) { append(contentsOf: $0) }
    }
}
