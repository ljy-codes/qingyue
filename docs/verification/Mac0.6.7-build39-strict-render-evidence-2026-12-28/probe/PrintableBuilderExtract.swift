import AppKit
import Foundation

enum ReaderThemeID { case paper }
struct ReaderTheme {
 let palette = RenderAuditProbe.palette
 init(id:ReaderThemeID,dark:Bool) {}
}
struct ProbeFile { let text:String }
struct ReaderTab { let file:ProbeFile; let kind:TextKind; let rendered:ReadingDocument? }
final class StrictPrintBuilder {
 let fontSize:CGFloat=16
 let readingFontName="system"
 let readingLineSpacing:CGFloat=6
 let readingParagraphSpacing:CGFloat=13
 func addSequenceDiagrams(_ text:NSAttributedString,source:String,forceLightForPrint:Bool)->NSAttributedString {
  StrictMermaidRenderer.renderDiagramsInto(text,source:source,fontSize:fontSize,dark:false,lineSpacing:readingLineSpacing,paragraphSpacing:readingParagraphSpacing,mutedColor:.gray).attributed
 }
    func buildPrintableAttributedString(for tab: ReaderTab, contentWidth: CGFloat) -> NSAttributedString {
        let printTheme = ReaderTheme(id: .paper, dark: false)
        var doc = ReadingDocument.build(
            text: tab.file.text,
            kind: tab.kind,
            palette: printTheme.palette,
            fontSize: min(16, max(11, fontSize)),
            readingFontName: readingFontName,
            lineSpacing: readingLineSpacing,
            paragraphSpacing: readingParagraphSpacing
        )
        if tab.kind == .markdown {
            let withDiagrams = addSequenceDiagrams(doc.attributedText, source: tab.file.text, forceLightForPrint: true)
            doc = doc.replacingPresentation(withDiagrams)
            if let existingRendered = tab.rendered?.attributedText {
                // Carry over any already-decoded local images into the print copy.
                let mutable = NSMutableAttributedString(attributedString: doc.attributedText)
                var loadedByRef: [String: ReadingImageAttachment] = [:]
                existingRendered.enumerateAttribute(.attachment, in: NSRange(location: 0, length: existingRendered.length)) { val, _, _ in
                    if let img = val as? ReadingImageAttachment {
                        loadedByRef[img.reference] = img
                    }
                }
                if !loadedByRef.isEmpty {
                    var replacements: [(NSRange, ReadingImageAttachment)] = []
                    mutable.enumerateAttribute(ReadingMediaLoader.referenceAttribute, in: NSRange(location: 0, length: mutable.length)) { refVal, range, _ in
                        if let ref = refVal as? String, let loaded = loadedByRef[ref] {
                            let clone = ReadingImageAttachment(
                                pngData: loaded.pngData,
                                originalData: loaded.originalData,
                                pixelSize: loaded.pixelSize,
                                reference: loaded.reference,
                                alt: loaded.alternativeText,
                                width: contentWidth - 16
                            )
                            replacements.append((range, clone))
                        }
                    }
                    for (range, att) in replacements.reversed() {
                        mutable.replaceCharacters(in: range, with: NSAttributedString(attachment: att))
                    }
                    return mutable
                }
            }
        }
        let mutable = NSMutableAttributedString(attributedString: doc.attributedText)
        mutable.enumerateAttribute(.attachment, in: NSRange(location: 0, length: mutable.length)) { value, _, _ in
            if let att = value as? NSTextAttachment, let image = att.image {
                let w = min(contentWidth - 16, image.size.width)
                att.bounds = NSRect(x: 0, y: 0, width: w, height: image.size.height * w / max(1, image.size.width))
            }
        }
        return mutable
    }

}
