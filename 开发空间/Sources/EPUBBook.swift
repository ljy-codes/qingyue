import Foundation
import CryptoKit
import Darwin

struct EPUBChapter: Equatable {
    let id: String
    /// A decoded, archive-relative path; an optional fragment remains URL-encoded.
    let href: String
    let title: String
}

struct EPUBNavigationItem: Equatable {
    let title: String
    let href: String
    let children: [EPUBNavigationItem]
}

enum EPUBError: Error, LocalizedError {
    case invalidArchive(String)
    case invalidPackage(String)
    case missingResource(String)
    case unsupported(String)
    case unsafePath(String)
    case limitExceeded(String)

    var errorDescription: String? {
        switch self {
        case .invalidArchive(let detail): return "EPUB 文件损坏或格式无效：\(detail)"
        case .invalidPackage(let detail): return "EPUB 内容结构无效：\(detail)"
        case .missingResource(let path): return "EPUB 缺少资源：\(path)"
        case .unsupported(let detail): return "暂不支持此 EPUB：\(detail)"
        case .unsafePath(let path): return "EPUB 包含不安全的资源路径：\(path)"
        case .limitExceeded(let detail): return "EPUB 超出读取限制：\(detail)"
        }
    }
}

/// A local, read-only EPUB 2/3 container. Resources are decompressed only on request.
/// Nothing is extracted to disk, and the archive snapshot never changes during a session.
final class EPUBBook {
    struct Limits {
        var archiveBytes = 256 * 1_024 * 1_024
        var entryBytes = 32 * 1_024 * 1_024
        var expandedBytes = 512 * 1_024 * 1_024
        var xmlBytes = 4 * 1_024 * 1_024
        var entryCount = 20_000
        var spineCount = 5_000
    }

    let url: URL
    let title: String
    let author: String
    let identifier: String
    let fingerprint: String
    let spine: [EPUBChapter]
    let navigation: [EPUBNavigationItem]
    let coverHref: String?
    /// Reading uses the system font when an embedded font is intentionally unavailable.
    let warnings: [String]

    private let archive: EPUBArchive
    private let mediaTypes: [String: String]

    static func open(_ url: URL) throws -> EPUBBook { try EPUBBook(url: url, limits: Limits()) }

    /// The limits argument is also useful to validate untrusted import workflows.
    static func open(_ url: URL, limits: Limits) throws -> EPUBBook { try EPUBBook(url: url, limits: limits) }

    private init(url: URL, limits: Limits) throws {
        guard url.isFileURL else { throw EPUBError.unsupported("仅支持本地文件") }
        self.url = url
        let archive = try EPUBArchive(url: url, limits: limits)
        self.archive = archive
        let mimetype = try archive.read("mimetype", maximum: 128)
        guard String(data: mimetype, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) == "application/epub+zip" else {
            throw EPUBError.invalidArchive("mimetype 不是 application/epub+zip")
        }
        let container = try EPUBXML.parse(archive.read("META-INF/container.xml", maximum: limits.xmlBytes))
        guard let rootfile = container.descendants(named: "rootfile").first(where: {
            $0.attribute("media-type") == "application/oebps-package+xml"
        }) ?? container.descendants(named: "rootfile").first,
              let packageReference = rootfile.attribute("full-path"), !packageReference.isEmpty else {
            throw EPUBError.invalidPackage("container.xml 缺少 OPF 路径")
        }
        // Some producers percent-encode the rootfile URI; prefer the literal ZIP name
        // first so a real percent sign in a member name is not decoded twice.
        let literalPackagePath = try EPUBPath.archivePath(packageReference)
        let packagePath: String
        if archive.contains(literalPackagePath) {
            packagePath = literalPackagePath
        } else if let decoded = packageReference.removingPercentEncoding {
            packagePath = try EPUBPath.archivePath(decoded)
        } else {
            throw EPUBError.unsafePath(String(packageReference.prefix(160)))
        }
        let package = try EPUBXML.parse(archive.read(packagePath, maximum: limits.xmlBytes))
        guard package.name == "package", let manifest = package.child("manifest"), let spineNode = package.child("spine") else {
            throw EPUBError.invalidPackage("OPF 缺少 package、manifest 或 spine")
        }
        let metadata = package.child("metadata")
        let layout = metadata?.children.first(where: { $0.name == "meta" && $0.attribute("property") == "rendition:layout" })?.text
        if layout?.lowercased() == "pre-paginated" || spineNode.children.contains(where: {
            ($0.attribute("properties") ?? "").split(separator: " ").contains("rendition:layout-pre-paginated")
        }) {
            throw EPUBError.unsupported("固定版式；当前阅读器支持可重排的 EPUB")
        }
        struct ManifestItem {
            let id: String
            let path: String
            let type: String
            let properties: Set<String>
        }
        var items: [String: ManifestItem] = [:]
        var manifestIDs = Set<String>()
        var remoteIDs = Set<String>()
        var types: [String: String] = [:]
        for node in manifest.children where node.name == "item" {
            guard let id = node.attribute("id"), !id.isEmpty, let href = node.attribute("href"),
                  let type = node.attribute("media-type"), !type.isEmpty else {
                throw EPUBError.invalidPackage("manifest 条目缺少 id、href 或 media-type")
            }
            guard manifestIDs.insert(id).inserted else { throw EPUBError.invalidPackage("manifest id 重复：\(id)") }
            // Unused remote styles/media do not prevent local reading; they are never fetched.
            if EPUBPath.isRemoteReference(href) { remoteIDs.insert(id); continue }
            let path = try EPUBPath.resolve(href, relativeTo: packagePath)
            guard !path.contains("#") else { throw EPUBError.invalidPackage("manifest href 含有片段：\(href)") }
            let properties = Set((node.attribute("properties") ?? "").split(whereSeparator: { $0.isWhitespace }).map(String.init))
            items[id] = ManifestItem(id: id, path: path, type: type.lowercased(), properties: properties)
            types[path] = type.lowercased()
        }
        var ignoredFonts = Set<String>()
        if archive.contains("META-INF/encryption.xml") {
            let encryption = try EPUBXML.parse(archive.read("META-INF/encryption.xml", maximum: limits.xmlBytes))
            let encryptedEntries = encryption.descendants(named: "EncryptedData")
            guard encryption.name == "encryption", !encryptedEntries.isEmpty else {
                throw EPUBError.unsupported("无法识别的加密资源声明")
            }
            let fontAlgorithms: Set<String> = ["http://www.idpf.org/2008/embedding", "http://ns.adobe.com/pdf/enc#RC"]
            let fontTypes: Set<String> = [
                "font/ttf", "font/otf", "font/woff", "font/woff2", "font/truetype", "font/opentype",
                "application/vnd.ms-opentype", "application/font-sfnt", "application/font-woff",
                "application/x-font-ttf", "application/x-font-truetype", "application/x-font-opentype",
                "application/x-font-otf", "application/x-font-woff", "application/x-font-woff2"
            ]
            let fontExtensions: Set<String> = ["ttf", "otf", "woff", "woff2"]
            for entry in encryptedEntries {
                let methods = entry.children.filter { $0.name == "EncryptionMethod" }
                let references = entry.child("CipherData")?.children.filter { $0.name == "CipherReference" } ?? []
                guard methods.count == 1, let algorithm = methods.first?.attribute("Algorithm"), fontAlgorithms.contains(algorithm),
                      references.count == 1, let reference = references.first?.attribute("URI"),
                      !EPUBPath.isRemoteReference(reference),
                      let path = try? EPUBPath.resolve(reference, relativeTo: "rootfile"), !path.contains("#"),
                      archive.contains(path), let type = types[path], fontTypes.contains(type),
                      fontExtensions.contains(URL(fileURLWithPath: path).pathExtension.lowercased()) else {
                    throw EPUBError.unsupported("正文、图片或未知资源已加密；请使用未加密的 EPUB")
                }
                // These bytes are neither read nor transformed. Native rendering uses system fonts.
                ignoredFonts.insert(path)
            }
            for path in ignoredFonts { types.removeValue(forKey: path) }
        }
        self.mediaTypes = types
        self.warnings = ignoredFonts.isEmpty ? [] : ["已跳过混淆的嵌入字体，正文使用系统字体。"]
        var readingItems: [ManifestItem] = []
        for node in spineNode.children where node.name == "itemref" {
            guard let id = node.attribute("idref"), manifestIDs.contains(id) else {
                throw EPUBError.invalidPackage("spine 引用了不存在的 manifest 条目")
            }
            // Nonlinear resources are not next-page stops, including SVG supplement pages.
            if node.attribute("linear")?.lowercased() == "no" { continue }
            guard !remoteIDs.contains(id), let item = items[id] else {
                throw EPUBError.unsupported("远程章节；当前阅读器仅使用本地资源")
            }
            guard !ignoredFonts.contains(item.path), item.type == "application/xhtml+xml" || item.type == "text/html" else {
                throw EPUBError.unsupported("章节格式 \(item.type)")
            }
            guard archive.contains(item.path) else { throw EPUBError.missingResource(item.path) }
            readingItems.append(item)
            guard readingItems.count <= limits.spineCount else { throw EPUBError.limitExceeded("章节数量过多") }
        }
        guard !readingItems.isEmpty else { throw EPUBError.invalidPackage("没有可阅读的章节") }

        var navigation: [EPUBNavigationItem] = []
        if let nav = items.values.first(where: { $0.properties.contains("nav") }) {
            let document = try EPUBXML.parse(archive.read(nav.path, maximum: limits.xmlBytes))
            if let toc = document.descendants(named: "nav").first(where: {
                ($0.attribute("type") ?? "").split(whereSeparator: { $0.isWhitespace }).contains("toc")
                    || $0.attribute("role") == "doc-toc"
            }), let list = toc.child("ol") {
                navigation = try Self.navigationList(list, documentPath: nav.path, archive: archive)
            }
        }
        if navigation.isEmpty, let ncxID = spineNode.attribute("toc"), let ncx = items[ncxID] {
            let document = try EPUBXML.parse(archive.read(ncx.path, maximum: limits.xmlBytes))
            if let map = document.descendants(named: "navMap").first {
                navigation = try Self.ncxList(map, documentPath: ncx.path, archive: archive)
            }
        }
        var titles: [String: String] = [:]
        func collect(_ nodes: [EPUBNavigationItem]) {
            for node in nodes {
                let path = EPUBPath.withoutFragment(node.href)
                if titles[path] == nil && !node.title.isEmpty { titles[path] = node.title }
                collect(node.children)
            }
        }
        collect(navigation)
        let publicationTitle = metadata?.child("title")?.text.nonempty ?? url.deletingPathExtension().lastPathComponent
        let coverID = metadata?.children.first(where: { $0.name == "meta" && $0.attribute("name") == "cover" })?.attribute("content")
        let cover = items.values.first(where: { $0.properties.contains("cover-image") }) ?? coverID.flatMap { items[$0] }
        let coverPath = cover.flatMap { archive.contains($0.path) ? $0.path : nil }
        let coverPages = Set((package.child("guide")?.children ?? []).compactMap { reference -> String? in
            guard reference.name == "reference", reference.attribute("type")?.lowercased() == "cover",
                  let href = reference.attribute("href"),
                  let path = try? EPUBPath.resolve(href, relativeTo: packagePath) else { return nil }
            return EPUBPath.withoutFragment(path)
        })
        self.spine = readingItems.enumerated().map { index, item in
            let title = titles[item.path] ?? Self.fallbackTitle(for: item.path, archive: archive, limits: limits,
                                                               index: index, bookTitle: publicationTitle,
                                                               coverPath: coverPath, coverPages: coverPages)
            return EPUBChapter(id: item.id, href: item.path, title: title)
        }
        self.navigation = navigation.isEmpty ? self.spine.map {
            EPUBNavigationItem(title: $0.title, href: $0.href, children: [])
        } : navigation
        self.coverHref = coverPath
        self.title = publicationTitle
        self.author = metadata?.children.filter { $0.name == "creator" }
            .map { Self.cleanedCreator($0.text) }
            .compactMap { $0.nonempty }
            .joined(separator: "、") ?? ""
        let identifierID = package.attribute("unique-identifier")
        let identifierNode = metadata?.children.first(where: { $0.name == "identifier" && $0.attribute("id") == identifierID })
            ?? metadata?.child("identifier")
        self.fingerprint = archive.fingerprint
        self.identifier = identifierNode?.text.nonempty ?? archive.fingerprint
    }

    func readResource(_ path: String) throws -> Data {
        let normalized = try EPUBPath.archivePath(EPUBPath.withoutFragment(path))
        guard mediaTypes[normalized] != nil else { throw EPUBError.missingResource(normalized) }
        return try archive.read(normalized)
    }

    func mediaType(for path: String) -> String? { mediaTypes[EPUBPath.withoutFragment(path)] }

    func resolve(_ reference: String, relativeTo documentPath: String) throws -> String {
        try EPUBPath.resolve(reference, relativeTo: documentPath)
    }

    func chapterIndex(for href: String) -> Int? {
        let path = EPUBPath.withoutFragment(href)
        return spine.firstIndex { $0.href == path }
    }

    /// NCX files commonly omit title pages, dedications, quotations and split
    /// pages.  Calling those pages "第 N 章" makes the chapter picker actively
    /// misleading, so use explicit page titles and otherwise a neutral label.
    /// Never turn the start of an ordinary paragraph into a chapter title.
    /// This is deliberately best-effort: a malformed
    /// or oversized page still opens and receives a neutral label.
    private static func fallbackTitle(for path: String, archive: EPUBArchive, limits: Limits, index: Int,
                                      bookTitle: String, coverPath: String?, coverPages: Set<String>) -> String {
        if coverPages.contains(path) || coverPath == path { return "封面" }
        guard let source = try? archive.read(path, maximum: min(limits.entryBytes, limits.xmlBytes)),
              let document = try? EPUBXML.parse(source) else { return "内容 \(index + 1)" }
        let body = document.descendants(named: "body").first ?? document
        if isCoverPage(document, body: body, path: path, bookTitle: bookTitle, coverPath: coverPath) { return "封面" }
        for name in ["h1", "h2", "h3", "h4", "h5", "h6"] {
            if let heading = body.descendants(named: name).compactMap({ titleCandidate($0.text) }).first { return heading }
        }
        // Some older books use a short paragraph for a numbered chapter heading.
        // Accept that explicit form, but not arbitrary prose or a truncated intro.
        if let firstParagraph = body.descendants(named: "p").first(where: { !$0.text.isEmpty }),
           let heading = paragraphTitle(firstParagraph) { return heading }
        if let title = document.child("head")?.child("title")?.text,
           title.count <= 80, !isGenericTitle(title, bookTitle: bookTitle), let candidate = titleCandidate(title) {
            return candidate
        }
        return "内容 \(index + 1)"
    }

    private static func titleCandidate(_ value: String) -> String? {
        let normalized = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        guard !normalized.isEmpty else { return nil }
        let limit = 80
        return normalized.count > limit ? String(normalized.prefix(limit)) + "…" : normalized
    }

    private static func paragraphTitle(_ node: EPUBXMLNode) -> String? {
        let value = node.text
        guard !value.isEmpty, value.count <= 48,
              value.rangeOfCharacter(from: CharacterSet(charactersIn: "。！？.!?；;")) == nil else { return nil }
        let numberedHeading = value.range(of: "^第[0-9０-９一二三四五六七八九十百千万零〇两IVXLCDMivxlcdm]+[章节部卷篇回](?:\\s|[：:]|$)", options: .regularExpression) != nil
        guard numberedHeading || node.attribute("role")?.lowercased() == "heading" else { return nil }
        return value
    }

    private static func isGenericTitle(_ value: String, bookTitle: String) -> Bool {
        let normalized = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
        let normalizedBook = bookTitle.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").lowercased()
        return normalized.isEmpty || normalized == normalizedBook || [
            "cover", "cover page", "coverpage", "title", "title page", "titlepage", "untitled", "untitled document",
            "document", "chapter", "section", "封面", "扉页", "无标题", "未命名"
        ].contains(normalized)
    }

    private static func isCoverPage(_ document: EPUBXMLNode, body: EPUBXMLNode, path: String,
                                    bookTitle: String, coverPath: String?) -> Bool {
        if document.descendants(named: "meta").contains(where: {
            $0.attribute("name")?.lowercased() == "calibre:cover" && $0.attribute("content")?.lowercased() == "true"
        }) { return true }
        let sections = [body] + body.descendants(named: "section") + body.descendants(named: "div")
        if sections.contains(where: {
            ($0.attribute("type") ?? "").lowercased().split(whereSeparator: { $0.isWhitespace }).contains("cover")
                || $0.attribute("role")?.lowercased() == "doc-cover"
        }) { return true }
        guard isGenericTitle(body.text, bookTitle: bookTitle) else { return false }
        let images = body.descendants(named: "img") + body.descendants(named: "image")
        guard !images.isEmpty else { return false }
        if let coverPath, images.contains(where: { image in
            guard let reference = image.attribute("src") ?? image.attribute("href"),
                  let resolved = try? EPUBPath.resolve(reference, relativeTo: path) else { return false }
            return EPUBPath.withoutFragment(resolved) == coverPath
        }) { return true }
        let stem = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent.lowercased()
        return ["cover", "coverpage", "cover-page", "cover_page", "titlepage", "title-page", "title_page"].contains(stem)
    }

    private static func cleanedCreator(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasSuffix("]"),
              let marker = trimmed.range(of: " [Producer", options: .caseInsensitive) else {
            return trimmed
        }
        return String(trimmed[..<marker.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func navigationList(_ list: EPUBXMLNode, documentPath: String, archive: EPUBArchive) throws -> [EPUBNavigationItem] {
        try list.children.filter { $0.name == "li" }.compactMap { li in
            let label = li.children.first(where: { $0.name == "a" || $0.name == "span" })
            let children = try li.child("ol").map { try navigationList($0, documentPath: documentPath, archive: archive) } ?? []
            let href = localNavigationHref(label?.attribute("href"), documentPath: documentPath, archive: archive)
                ?? children.first?.href
            guard let href else { return nil }
            return EPUBNavigationItem(title: label?.text.nonempty ?? "目录", href: href, children: children)
        }
    }

    private static func ncxList(_ parent: EPUBXMLNode, documentPath: String, archive: EPUBArchive) throws -> [EPUBNavigationItem] {
        try parent.children.filter { $0.name == "navPoint" }.compactMap { point in
            let children = try ncxList(point, documentPath: documentPath, archive: archive)
            let href = localNavigationHref(point.child("content")?.attribute("src"), documentPath: documentPath, archive: archive)
                ?? children.first?.href
            guard let href else { return nil }
            return EPUBNavigationItem(title: point.child("navLabel")?.text.nonempty ?? "目录", href: href, children: children)
        }
    }

    private static func localNavigationHref(_ reference: String?, documentPath: String, archive: EPUBArchive) -> String? {
        guard let reference, !reference.isEmpty,
              let path = try? EPUBPath.resolve(reference, relativeTo: documentPath),
              archive.contains(EPUBPath.withoutFragment(path)) else { return nil }
        return path
    }

}

private extension String {
    var nonempty: String? { isEmpty ? nil : self }
}

private enum EPUBPath {
    static func isRemoteReference(_ reference: String) -> Bool {
        // Only network URLs are skippable; file URLs and malformed local paths remain errors.
        let value = reference.lowercased()
        return value.hasPrefix("https://") || value.hasPrefix("http://") || value.hasPrefix("//")
    }

    static func withoutFragment(_ path: String) -> String { String(path.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)[0]) }

    static func archivePath(_ path: String, allowDirectory: Bool = false) throws -> String {
        guard !path.isEmpty, path.utf8.count <= 4_096, !path.hasPrefix("/"), !path.contains("\\"),
              !path.contains(":"), !path.unicodeScalars.contains(where: { $0.value < 32 }), !path.contains("#"), !path.contains("?") else {
            throw EPUBError.unsafePath(String(path.prefix(160)))
        }
        let components = path.split(separator: "/", omittingEmptySubsequences: false)
        guard components.allSatisfy({ $0 != ".." && $0 != "." && (!$0.isEmpty || (allowDirectory && path.hasSuffix("/"))) }) else {
            throw EPUBError.unsafePath(String(path.prefix(160)))
        }
        return allowDirectory && path.hasSuffix("/") ? String(path.dropLast()) : path
    }

    static func resolve(_ reference: String, relativeTo documentPath: String) throws -> String {
        let document = try archivePath(withoutFragment(documentPath))
        guard reference.utf8.count <= 8_192 else { throw EPUBError.unsafePath("资源引用过长") }
        let parts = reference.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
        let fragment = parts.count == 2 ? "#" + parts[1] : ""
        let pathPart = String(parts[0].split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)[0])
        guard let decoded = pathPart.removingPercentEncoding, !decoded.hasPrefix("/"), !decoded.contains("\\"), !decoded.contains(":"),
              !decoded.unicodeScalars.contains(where: { $0.value < 32 }), !decoded.contains("#"), !decoded.contains("?") else {
            throw EPUBError.unsafePath(String(reference.prefix(160)))
        }
        if decoded.isEmpty { return document + fragment }
        var components = document.split(separator: "/").dropLast().map(String.init)
        for component in decoded.split(separator: "/", omittingEmptySubsequences: false) {
            if component == "." { continue }
            if component == ".." {
                guard !components.isEmpty else { throw EPUBError.unsafePath(String(reference.prefix(160))) }
                components.removeLast()
            } else {
                guard !component.isEmpty else { throw EPUBError.unsafePath(String(reference.prefix(160))) }
                components.append(String(component))
            }
        }
        return try archivePath(components.joined(separator: "/")) + fragment
    }
}

private final class EPUBXMLNode {
    let name: String
    let attributes: [String: String]
    var children: [EPUBXMLNode] = []
    var contents = ""
    // Text is accumulated in document order, including inline element text.
    var text: String { contents.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ") }
    init(name: String, attributes: [String: String]) { self.name = name; self.attributes = attributes }
    func child(_ name: String) -> EPUBXMLNode? { children.first { $0.name == name } }
    func attribute(_ name: String) -> String? {
        attributes[name] ?? attributes.first(where: { String($0.key.split(separator: ":").last ?? "") == name })?.value
    }
    func descendants(named name: String) -> [EPUBXMLNode] {
        (self.name == name ? [self] : []) + children.flatMap { $0.descendants(named: name) }
    }
}

final class EPUBXML: NSObject, XMLParserDelegate {
    private var stack: [EPUBXMLNode] = []
    private var root: EPUBXMLNode?
    private var count = 0
    private var failure: Error?

    /// Normalize only the fixed HTML4 character vocabulary. No DTD or entity is loaded.
    /// Shared by metadata/navigation parsing and native chapter rendering.
    static func normalizedSource(_ data: Data) throws -> String {
        let prefix = Array(data.prefix(4))
        let encoding: String.Encoding
        if prefix.starts(with: [0xff, 0xfe]) || prefix.starts(with: [0xfe, 0xff]) {
            encoding = .utf16
        } else if prefix.starts(with: [0x3c, 0x00]) {
            encoding = .utf16LittleEndian
        } else if prefix.starts(with: [0x00, 0x3c]) {
            encoding = .utf16BigEndian
        } else {
            encoding = .utf8
        }
        guard var source = String(data: data, encoding: encoding), !source.contains("\0") else {
            throw EPUBError.invalidPackage("XML 编码或实体声明不受支持")
        }
        if source.first == "\u{feff}" { source.removeFirst() }
        // XMLParser receives UTF-8 below, irrespective of the source's original encoding.
        if source.hasPrefix("<?xml"), let end = source.range(of: "?>") {
            let declaration = String(source[..<end.upperBound])
            let normalized = declaration.replacingOccurrences(of: "encoding\\s*=\\s*(['\"])[^'\"]*\\1", with: "encoding=\"UTF-8\"", options: .regularExpression)
            source.replaceSubrange(source.startIndex..<end.upperBound, with: normalized)
        }
        let bytes = Array(source.utf8)
        var result: [UInt8] = []
        result.reserveCapacity(bytes.count)
        var position = 0
        var quote: UInt8?
        var inMarkup = false
        var doctypeDepth: Int?
        func matches(_ token: [UInt8], at offset: Int, insensitive: Bool = false) -> Bool {
            guard offset <= bytes.count - token.count else { return false }
            for index in token.indices {
                let value = bytes[offset + index]
                if (insensitive && value >= 97 && value <= 122 ? value - 32 : value) != token[index] { return false }
            }
            return true
        }
        func endOf(_ terminator: [UInt8], after offset: Int) -> Int {
            var cursor = offset
            while cursor < bytes.count {
                if matches(terminator, at: cursor) { return cursor + terminator.count }
                cursor += 1
            }
            return bytes.count // The XML parser reports an unterminated lexical region.
        }
        let commentStart = Array("<!--".utf8), commentEnd = Array("-->".utf8)
        let cdataStart = Array("<![CDATA[".utf8), cdataEnd = Array("]]>".utf8)
        let instructionStart = Array("<?".utf8), instructionEnd = Array("?>".utf8)
        let entityStart = Array("<!ENTITY".utf8), doctypeStart = Array("<!DOCTYPE".utf8)
        while position < bytes.count {
            if quote == nil && bytes[position] == 60 {
                let end: Int?
                if matches(commentStart, at: position) { end = endOf(commentEnd, after: position + 4) }
                else if matches(cdataStart, at: position) { end = endOf(cdataEnd, after: position + 9) }
                else if matches(instructionStart, at: position) { end = endOf(instructionEnd, after: position + 2) }
                else { end = nil }
                if let end { result.append(contentsOf: bytes[position..<end]); position = end; continue }
                if matches(entityStart, at: position, insensitive: true) {
                    throw EPUBError.invalidPackage("XML 不允许实体声明")
                }
                if matches(doctypeStart, at: position, insensitive: true) { doctypeDepth = 0 }
            }
            let byte = bytes[position]
            if inMarkup {
                if byte == 34 || byte == 39 {
                    if quote == byte { quote = nil } else if quote == nil { quote = byte }
                }
            } else if byte == 60 { inMarkup = true }
            if quote == nil {
                if let depth = doctypeDepth {
                    if byte == 91 { doctypeDepth = depth + 1 }
                    else if byte == 93 { doctypeDepth = max(0, depth - 1) }
                    else if byte == 62 && depth == 0 { doctypeDepth = nil; inMarkup = false }
                } else if byte == 62 { inMarkup = false }
            }
            if byte == 38, doctypeDepth == nil {
                var end = position + 1
                while end < bytes.count && end - position <= 32 && ((bytes[end] >= 65 && bytes[end] <= 90) || (bytes[end] >= 97 && bytes[end] <= 122) || (bytes[end] >= 48 && bytes[end] <= 57)) { end += 1 }
                if end < bytes.count, bytes[end] == 59,
                   let name = String(bytes: bytes[(position + 1)..<end], encoding: .utf8),
                   let codepoint = html4Entities[name] {
                    result.append(contentsOf: "&#\(codepoint);".utf8)
                    position = end + 1
                    continue
                }
            }
            result.append(byte)
            position += 1
        }
        return String(decoding: result, as: UTF8.self)
    }

    fileprivate static func parse(_ data: Data) throws -> EPUBXMLNode {
        let source = try normalizedSource(data)
        let delegate = EPUBXML()
        let parser = XMLParser(data: Data(source.utf8))
        parser.delegate = delegate
        parser.shouldProcessNamespaces = true
        parser.shouldResolveExternalEntities = false
        parser.externalEntityResolvingPolicy = .never
        guard parser.parse(), delegate.failure == nil, let root = delegate.root else {
            throw delegate.failure ?? EPUBError.invalidPackage("XML 解析失败：\(parser.parserError?.localizedDescription ?? "空文档")")
        }
        return root
    }

    // Static HTML 4 / XHTML character entities; deliberately excludes user declarations.
    private static let html4Entities: [String: Int] = [
        "AElig": 198, "Aacute": 193, "Acirc": 194, "Agrave": 192, "Alpha": 913,
        "Aring": 197, "Atilde": 195, "Auml": 196, "Beta": 914, "Ccedil": 199,
        "Chi": 935, "Dagger": 8225, "Delta": 916, "ETH": 208, "Eacute": 201,
        "Ecirc": 202, "Egrave": 200, "Epsilon": 917, "Eta": 919, "Euml": 203,
        "Gamma": 915, "Iacute": 205, "Icirc": 206, "Igrave": 204, "Iota": 921,
        "Iuml": 207, "Kappa": 922, "Lambda": 923, "Mu": 924, "Ntilde": 209,
        "Nu": 925, "OElig": 338, "Oacute": 211, "Ocirc": 212, "Ograve": 210,
        "Omega": 937, "Omicron": 927, "Oslash": 216, "Otilde": 213, "Ouml": 214,
        "Phi": 934, "Pi": 928, "Prime": 8243, "Psi": 936, "Rho": 929,
        "Scaron": 352, "Sigma": 931, "THORN": 222, "Tau": 932, "Theta": 920,
        "Uacute": 218, "Ucirc": 219, "Ugrave": 217, "Upsilon": 933, "Uuml": 220,
        "Xi": 926, "Yacute": 221, "Yuml": 376, "Zeta": 918, "aacute": 225,
        "acirc": 226, "acute": 180, "aelig": 230, "agrave": 224, "alefsym": 8501,
        "alpha": 945, "and": 8743, "ang": 8736, "aring": 229, "asymp": 8776,
        "atilde": 227, "auml": 228, "bdquo": 8222, "beta": 946, "brvbar": 166,
        "bull": 8226, "cap": 8745, "ccedil": 231, "cedil": 184, "cent": 162,
        "chi": 967, "circ": 710, "clubs": 9827, "cong": 8773, "copy": 169,
        "crarr": 8629, "cup": 8746, "curren": 164, "dArr": 8659, "dagger": 8224,
        "darr": 8595, "deg": 176, "delta": 948, "diams": 9830, "divide": 247,
        "eacute": 233, "ecirc": 234, "egrave": 232, "empty": 8709, "emsp": 8195,
        "ensp": 8194, "epsilon": 949, "equiv": 8801, "eta": 951, "eth": 240,
        "euml": 235, "euro": 8364, "exist": 8707, "fnof": 402, "forall": 8704,
        "frac12": 189, "frac14": 188, "frac34": 190, "frasl": 8260, "gamma": 947,
        "ge": 8805, "hArr": 8660, "harr": 8596, "hearts": 9829, "hellip": 8230,
        "iacute": 237, "icirc": 238, "iexcl": 161, "igrave": 236, "image": 8465,
        "infin": 8734, "int": 8747, "iota": 953, "iquest": 191, "isin": 8712,
        "iuml": 239, "kappa": 954, "lArr": 8656, "lambda": 955, "lang": 9001,
        "laquo": 171, "larr": 8592, "lceil": 8968, "ldquo": 8220, "le": 8804,
        "lfloor": 8970, "lowast": 8727, "loz": 9674, "lrm": 8206, "lsaquo": 8249,
        "lsquo": 8216, "macr": 175, "mdash": 8212, "micro": 181, "middot": 183,
        "minus": 8722, "mu": 956, "nabla": 8711, "nbsp": 160, "ndash": 8211,
        "ne": 8800, "ni": 8715, "not": 172, "notin": 8713, "nsub": 8836,
        "ntilde": 241, "nu": 957, "oacute": 243, "ocirc": 244, "oelig": 339,
        "ograve": 242, "oline": 8254, "omega": 969, "omicron": 959, "oplus": 8853,
        "or": 8744, "ordf": 170, "ordm": 186, "oslash": 248, "otilde": 245,
        "otimes": 8855, "ouml": 246, "para": 182, "part": 8706, "permil": 8240,
        "perp": 8869, "phi": 966, "pi": 960, "piv": 982, "plusmn": 177,
        "pound": 163, "prime": 8242, "prod": 8719, "prop": 8733, "psi": 968,
        "rArr": 8658, "radic": 8730, "rang": 9002, "raquo": 187, "rarr": 8594,
        "rceil": 8969, "rdquo": 8221, "real": 8476, "reg": 174, "rfloor": 8971,
        "rho": 961, "rlm": 8207, "rsaquo": 8250, "rsquo": 8217, "sbquo": 8218,
        "scaron": 353, "sdot": 8901, "sect": 167, "shy": 173, "sigma": 963,
        "sigmaf": 962, "sim": 8764, "spades": 9824, "sub": 8834, "sube": 8838,
        "sum": 8721, "sup": 8835, "sup1": 185, "sup2": 178, "sup3": 179,
        "supe": 8839, "szlig": 223, "tau": 964, "there4": 8756, "theta": 952,
        "thetasym": 977, "thinsp": 8201, "thorn": 254, "tilde": 732, "times": 215,
        "trade": 8482, "uArr": 8657, "uacute": 250, "uarr": 8593, "ucirc": 251,
        "ugrave": 249, "uml": 168, "upsih": 978, "upsilon": 965, "uuml": 252,
        "weierp": 8472, "xi": 958, "yacute": 253, "yen": 165, "yuml": 255,
        "zeta": 950, "zwj": 8205, "zwnj": 8204
    ]

    func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String]) {
        count += 1
        guard count <= 100_000, stack.count < 128 else {
            failure = EPUBError.limitExceeded("XML 层级或节点数量过多"); parser.abortParsing(); return
        }
        let node = EPUBXMLNode(name: elementName, attributes: attributeDict)
        if let parent = stack.last { parent.children.append(node) } else { root = node }
        stack.append(node)
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) { for node in stack { node.contents += string } }
    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let value = String(data: CDATABlock, encoding: .utf8) { for node in stack { node.contents += value } }
    }
    func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) { if !stack.isEmpty { stack.removeLast() } }
    func parser(_ parser: XMLParser, resolveExternalEntityName name: String, systemID: String?) -> Data? { nil }
    func parser(_ parser: XMLParser, foundInternalEntityDeclarationWithName name: String, value: String?) {
        failure = EPUBError.invalidPackage("XML 不允许实体声明"); parser.abortParsing()
    }
    func parser(_ parser: XMLParser, foundExternalEntityDeclarationWithName name: String, publicID: String?, systemID: String?) {
        failure = EPUBError.invalidPackage("XML 不允许外部实体"); parser.abortParsing()
    }
}

/// System libarchive is loaded dynamically, so direct swiftc builds need no linker changes.
private final class EPUBArchive {
    private let data: Data
    private let limits: EPUBBook.Limits
    private var sizes: [String: Int] = [:]
    let fingerprint: String

    init(url: URL, limits: EPUBBook.Limits) throws {
        self.limits = limits
        guard limits.archiveBytes > 0, limits.entryBytes > 0, limits.expandedBytes > 0,
              limits.xmlBytes > 0, limits.entryCount > 0, limits.spineCount > 0 else {
            throw EPUBError.limitExceeded("读取预算无效")
        }
        let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
        guard let bytes = attributes[.size] as? NSNumber, bytes.int64Value <= Int64(limits.archiveBytes) else {
            throw EPUBError.limitExceeded("压缩文件大于 \(limits.archiveBytes / 1_024 / 1_024) MB")
        }
        // A copy prevents changes to the source file from altering this session's archive.
        self.data = try Data(contentsOf: url, options: [])
        guard data.count <= limits.archiveBytes else { throw EPUBError.limitExceeded("压缩文件过大") }
        // libarchive normalizes some ZIP member names (notably backslashes)
        // before exposing them. Validate the central-directory spelling first
        // so a traversal-shaped name cannot become an apparently safe path.
        if let rawNames = Self.centralDirectoryNames(data) {
            for rawName in rawNames {
                let directory = rawName.hasSuffix("/")
                _ = try EPUBPath.archivePath(rawName, allowDirectory: directory)
            }
        }
        self.fingerprint = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        var expanded: Int64 = 0
        var entryCount = 0
        var paths = Set<String>()
        var indexedSizes: [String: Int] = [:]
        try withReader { api, reader in
            while let entry = try api.next(reader) {
                entryCount += 1
                guard entryCount <= limits.entryCount else { throw EPUBError.limitExceeded("ZIP 条目数量过多") }
                guard let raw = api.entryPath(entry), let pathString = String(validatingUTF8: raw) else {
                    throw EPUBError.invalidArchive("ZIP 路径不是有效的 UTF-8")
                }
                let fileType = api.entryType(entry)
                let directory = fileType == 0o040000 || pathString.hasSuffix("/")
                let path = try EPUBPath.archivePath(pathString, allowDirectory: directory)
                guard paths.insert(path).inserted else { throw EPUBError.invalidArchive("ZIP 路径重复：\(path)") }
                guard api.entryEncrypted(entry) <= 0 else { throw EPUBError.unsupported("ZIP 条目已加密") }
                guard (fileType == 0o100000 || fileType == 0 || fileType == 0o040000),
                      api.entrySymlink(entry) == nil, api.entryHardlink(entry) == nil else {
                    throw EPUBError.unsafePath(path)
                }
                let size = api.entrySize(entry)
                guard size >= 0, size <= Int64(limits.entryBytes) else { throw EPUBError.limitExceeded("ZIP 条目过大：\(path)") }
                expanded += size
                guard expanded <= Int64(limits.expandedBytes) else { throw EPUBError.limitExceeded("ZIP 展开总量过大") }
                if !directory { indexedSizes[path] = Int(size) }
                try api.skip(reader)
            }
        }
        self.sizes = indexedSizes
    }

    private static func centralDirectoryNames(_ data: Data) -> [String]? {
        let bytes = [UInt8](data)
        guard bytes.count >= 22 else { return nil }
        var eocd: Int?
        var cursor = bytes.count - 22
        while cursor >= max(0, bytes.count - 65_557) {
            if bytes[cursor] == 0x50, bytes[cursor + 1] == 0x4b,
               bytes[cursor + 2] == 0x05, bytes[cursor + 3] == 0x06 {
                eocd = cursor; break
            }
            if cursor == 0 { break }
            cursor -= 1
        }
        guard let eocd else { return nil }
        func u16(_ offset: Int) -> Int { Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 }
        func u32(_ offset: Int) -> Int { Int(bytes[offset]) | Int(bytes[offset + 1]) << 8 | Int(bytes[offset + 2]) << 16 | Int(bytes[offset + 3]) << 24 }
        let count = u16(eocd + 10)
        let size = u32(eocd + 12)
        let start = u32(eocd + 16)
        guard start >= 0, size >= 0, start <= bytes.count, size <= bytes.count - start else { return nil }
        var position = start
        var names: [String] = []
        for _ in 0..<count {
            guard position + 46 <= bytes.count,
                  bytes[position] == 0x50, bytes[position + 1] == 0x4b,
                  bytes[position + 2] == 0x01, bytes[position + 3] == 0x02 else { return nil }
            let nameLength = u16(position + 28), extraLength = u16(position + 30), commentLength = u16(position + 32)
            let nameStart = position + 46
            guard nameStart + nameLength <= bytes.count,
                  let name = String(bytes: bytes[nameStart..<(nameStart + nameLength)], encoding: .utf8) else { return nil }
            names.append(name)
            let next = nameStart + nameLength + extraLength + commentLength
            guard next > position, next <= bytes.count else { return nil }
            position = next
        }
        return names
    }

    func contains(_ path: String) -> Bool { sizes[path] != nil }

    func read(_ path: String, maximum: Int? = nil) throws -> Data {
        guard let size = sizes[path] else { throw EPUBError.missingResource(path) }
        let budget = min(maximum ?? limits.entryBytes, limits.entryBytes)
        guard size <= budget else { throw EPUBError.limitExceeded("资源过大：\(path)") }
        return try withReader { api, reader in
            while let entry = try api.next(reader) {
                if let raw = api.entryPath(entry), String(cString: raw) == path {
                    var output = Data()
                    output.reserveCapacity(size)
                    var buffer = [UInt8](repeating: 0, count: 64 * 1_024)
                    while true {
                        let count = api.readData(reader, &buffer, buffer.count)
                        guard count >= 0 else { throw api.error(reader) }
                        if count == 0 { break }
                        guard count <= budget - output.count else { throw EPUBError.limitExceeded("资源实际展开量过大：\(path)") }
                        output.append(contentsOf: buffer.prefix(count))
                    }
                    guard output.count == size else { throw EPUBError.invalidArchive("资源长度不一致：\(path)") }
                    return output
                }
                try api.skip(reader)
            }
            throw EPUBError.missingResource(path)
        }
    }

    private func withReader<T>(_ body: (EPUBArchiveAPI, OpaquePointer) throws -> T) throws -> T {
        let api = try EPUBArchiveAPI.shared.get()
        guard let reader = api.newReader() else { throw EPUBError.invalidArchive("无法创建 ZIP 读取器") }
        defer { _ = api.freeReader(reader) }
        guard api.supportZIP(reader) == 0, api.supportNoFilter(reader) == 0 else { throw api.error(reader) }
        return try data.withUnsafeBytes { bytes in
            guard api.openMemory(reader, bytes.baseAddress, bytes.count) == 0 else { throw api.error(reader) }
            return try body(api, reader)
        }
    }
}

private final class EPUBArchiveAPI {
    typealias NewReader = @convention(c) () -> OpaquePointer?
    typealias ReaderStatus = @convention(c) (OpaquePointer?) -> Int32
    typealias OpenMemory = @convention(c) (OpaquePointer?, UnsafeRawPointer?, Int) -> Int32
    typealias NextHeader = @convention(c) (OpaquePointer?, UnsafeMutablePointer<OpaquePointer?>?) -> Int32
    typealias EntryPath = @convention(c) (OpaquePointer?) -> UnsafePointer<CChar>?
    typealias EntrySize = @convention(c) (OpaquePointer?) -> Int64
    typealias EntryType = @convention(c) (OpaquePointer?) -> UInt32
    typealias ReadData = @convention(c) (OpaquePointer?, UnsafeMutableRawPointer?, Int) -> Int
    static let shared: Result<EPUBArchiveAPI, Error> = Result { try EPUBArchiveAPI() }
    private let handle: UnsafeMutableRawPointer
    let newReader: NewReader
    let freeReader: ReaderStatus
    let supportZIP: ReaderStatus
    let supportNoFilter: ReaderStatus
    let openMemory: OpenMemory
    let nextHeader: NextHeader
    let entryPath: EntryPath
    let entrySize: EntrySize
    let entryType: EntryType
    let entryEncrypted: ReaderStatus
    let entrySymlink: EntryPath
    let entryHardlink: EntryPath
    let readData: ReadData
    let skipData: ReaderStatus
    let errorString: EntryPath

    init() throws {
        guard let handle = dlopen("/usr/lib/libarchive.2.dylib", RTLD_NOW | RTLD_LOCAL)
            ?? dlopen("/usr/lib/libarchive.dylib", RTLD_NOW | RTLD_LOCAL) else {
            throw EPUBError.unsupported("系统 ZIP 读取组件不可用")
        }
        self.handle = handle
        func symbol<T>(_ name: String, _ type: T.Type) throws -> T {
            guard let pointer = dlsym(handle, name) else { throw EPUBError.unsupported("系统 ZIP 接口缺失：\(name)") }
            return unsafeBitCast(pointer, to: type)
        }
        newReader = try symbol("archive_read_new", NewReader.self)
        freeReader = try symbol("archive_read_free", ReaderStatus.self)
        supportZIP = try symbol("archive_read_support_format_zip", ReaderStatus.self)
        supportNoFilter = try symbol("archive_read_support_filter_none", ReaderStatus.self)
        openMemory = try symbol("archive_read_open_memory", OpenMemory.self)
        nextHeader = try symbol("archive_read_next_header", NextHeader.self)
        entryPath = try symbol("archive_entry_pathname_utf8", EntryPath.self)
        entrySize = try symbol("archive_entry_size", EntrySize.self)
        entryType = try symbol("archive_entry_filetype", EntryType.self)
        entryEncrypted = try symbol("archive_entry_is_encrypted", ReaderStatus.self)
        entrySymlink = try symbol("archive_entry_symlink", EntryPath.self)
        entryHardlink = try symbol("archive_entry_hardlink", EntryPath.self)
        readData = try symbol("archive_read_data", ReadData.self)
        skipData = try symbol("archive_read_data_skip", ReaderStatus.self)
        errorString = try symbol("archive_error_string", EntryPath.self)
    }
    deinit { dlclose(handle) }
    func next(_ reader: OpaquePointer) throws -> OpaquePointer? {
        var entry: OpaquePointer?
        let status = nextHeader(reader, &entry)
        if status == 1 { return nil }
        guard status == 0, let entry = entry else { throw error(reader) }
        return entry
    }
    func skip(_ reader: OpaquePointer) throws {
        let status = skipData(reader)
        guard status == 0 || status == 1 else { throw error(reader) }
    }
    func error(_ reader: OpaquePointer) -> EPUBError {
        .invalidArchive(errorString(reader).map { String(cString: $0) } ?? "ZIP 读取失败")
    }
}
