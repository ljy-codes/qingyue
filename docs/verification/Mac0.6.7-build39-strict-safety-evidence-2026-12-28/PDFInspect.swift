import Foundation
import PDFKit

@main
struct PDFInspect {
    static func main() throws {
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let document = PDFDocument(url: url)
        let text = document?.string ?? "<no extracted string>"
        print("PDF pages=\(document?.pageCount ?? -1), extractedUTF16=\(text.utf16.count)")
        print("PDF textPrefix=\(String(reflecting: String(text.prefix(300))))")
        print("PDF normalizedHasOriginal=\(text.filter { !$0.isWhitespace }.contains("ORIGINAL")), normalizedHasModified=\(text.filter { !$0.isWhitespace }.contains("MODIFIED"))")
    }
}
