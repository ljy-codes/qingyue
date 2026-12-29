import AppKit
import Foundation

@main struct RenderAuditProbe {
 static let palette = EditorPalette(background: .white, foreground: .black, muted: .gray, accent: .systemBlue, string: .systemGreen, number: .systemOrange, comment: .systemGray, key: .systemPurple)
 static func main() throws {
  let app = NSApplication.shared
  app.setActivationPolicy(.prohibited)
  let cases: [(String,String)] = [
   ("normal", "before\n\n```mermaid\nflowchart LR\nA --> B\n```\n\nafter\n"),
   ("nested-literal", "before\n\n````markdown\n```mermaid\nflowchart LR\nA --> B\n```\n````\n\nafter\n"),
   ("longer-close", "before\n\n```mermaid\nflowchart LR\nA --> B\n````\n\nafter\n"),
   ("unknown-language", "before\n\n```mermaid-example\nflowchart LR\nA --> B\n```\n\nafter\n")
  ]
  try SupplementalProbe.run()
  for (name,source) in cases {
   let doc = ReadingDocument.build(text: source,kind: .markdown,palette: palette,fontSize: 16,readingFontName: "system",lineSpacing: 6,paragraphSpacing: 13)
   let result = StrictMermaidRenderer.renderDiagramsInto(doc.attributedText,source: source,fontSize: 16,dark: false,lineSpacing: 6,paragraphSpacing: 13,mutedColor: .gray)
   var images = 0
   result.attributed.enumerateAttribute(.attachment,in: NSRange(location:0,length:result.attributed.length)) { a,_,_ in if a is NSTextAttachment { images += 1 } }
   print("CASE \(name): attachments=\(images) notices=\(result.notices.count)")
   print("BASE \(doc.attributedText.string.debugDescription)")
   print("RESULT \(result.attributed.string.debugDescription)")
   if let data = try? JSONSerialization.data(withJSONObject: ["case":name,"source":source,"plainPreview":doc.attributedText.string,"diagramPreview":result.attributed.string,"attachments":images,"notices":result.notices], options:[.prettyPrinted,.sortedKeys]) { try data.write(to: URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent(name+".json")) }
  }
 }
}
