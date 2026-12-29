import Foundation

@main
struct TailCodecProbe {
    static func main() throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("开发空间/build/strict-probes/safety/tail-codec-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let traditional = "繁體中文測試，閱讀器"
        let big5 = try TextCodec.big5.encode(traditional)
        let big5URL = root.appendingPathComponent("traditional.txt")
        try big5.write(to: big5URL)
        let automatic = try TextFile.open(big5URL)
        let explicit = try TextFile.open(big5URL, codec: .big5)
        print("BIG5 original=\(traditional), automaticCodec=\(automatic.codec.rawValue), automaticText=\(automatic.text), exact=\(automatic.text == traditional), explicitExact=\(explicit.text == traditional)")
        let utf16URL = root.appendingPathComponent("utf16.log")
        let utf16Text = String(repeating: "Tail line ASCII\n", count: 400)
        try TextCodec.utf16LE.encode(utf16Text).write(to: utf16URL)
        print("UTF16 fullOpenExact=\(try TextFile.open(utf16URL).text == utf16Text)")
        do {
            let tail = try TextFile.openTail(utf16URL, maxBytes: 4096, codec: .utf16LE)
            print("UTF16 tailOpen=success characters=\(tail.text.count)")
        } catch { print("UTF16 tailOpen=failure error=\(error.localizedDescription)") }
        for codec in [TextCodec.utf16LE, .utf16BE] {
            let minimumText = String(repeating: "A\n", count: 1025)
            let data = try codec.encode(minimumText)
            let minimumURL = root.appendingPathComponent("minimal-\(codec.rawValue).log")
            try data.write(to: minimumURL)
            let offset = data.count - 4096
            let prefix = data.dropFirst(offset).prefix(8).map { String(format: "%02X", $0) }.joined(separator: " ")
            let full = try TextFile.open(minimumURL, codec: codec)
            print("MINIMUM \(codec.rawValue) bytes=\(data.count), startOffset=\(offset), alignedUTF16=\(offset % 2 == 0), slicePrefix=\(prefix), fullOpenExact=\(full.text == minimumText)")
            do {
                let tail = try TextFile.openTail(minimumURL, maxBytes: 4096, codec: codec)
                print("MINIMUM \(codec.rawValue) explicitTail=success characters=\(tail.text.count)")
            } catch { print("MINIMUM \(codec.rawValue) explicitTail=failure error=\(error.localizedDescription)") }
        }
        let productionURL = root.appendingPathComponent("production-utf16LE.log")
        FileManager.default.createFile(atPath: productionURL.path, contents: Data([0xFF, 0xFE]))
        let writer = try FileHandle(forWritingTo: productionURL)
        try writer.seekToEnd()
        let chunk = try TextCodec.utf16LE.encode(String(repeating: "A\n", count: 16_384), includeBOM: false)
        for _ in 0..<801 { try writer.write(contentsOf: chunk) }
        try writer.close()
        let productionBytes = (try FileManager.default.attributesOfItem(atPath: productionURL.path)[.size] as! NSNumber).intValue
        print("PRODUCTION utf16LE bytes=\(productionBytes), exceedsMaximum=\(productionBytes > TextFile.maximumSize), defaultTailBytes=\(TextFile.tailPreviewBytes), alignedUTF16=\((productionBytes - TextFile.tailPreviewBytes) % 2 == 0)")
        do {
            let tail = try TextFile.openTail(productionURL, codec: .utf16LE)
            print("PRODUCTION utf16LE explicitDefaultTail=success characters=\(tail.text.count)")
        } catch { print("PRODUCTION utf16LE explicitDefaultTail=failure error=\(error.localizedDescription)") }
        let mixedURL = root.appendingPathComponent("mixed.log")
        let mixedText = String(repeating: "alpha\r\nbeta\n", count: 600)
        try Data(mixedText.utf8).write(to: mixedURL)
        let mixedTail = try TextFile.openTail(mixedURL, maxBytes: 4096)
        do {
            try mixedTail.save(to: root.appendingPathComponent("mixed-export.log"))
            print("MIXEDTAIL export=success")
        } catch { print("MIXEDTAIL export=failure lineEnding=\(mixedTail.lineEnding.rawValue), error=\(error.localizedDescription)") }
    }
}
