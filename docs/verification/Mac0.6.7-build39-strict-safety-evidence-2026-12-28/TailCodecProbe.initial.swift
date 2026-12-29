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
