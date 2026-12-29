import AppKit
import Foundation

enum SupplementalProbe {
 static func run() throws {
  // Product print builder extracted verbatim. Stub theme/tab carry real ReadingDocument and image attachments.
  let source = "<svg width=\"1000\" height=\"100\"><rect width=\"1000\" height=\"100\" fill=\"red\"/></svg>\n\n![photo](photo.png)\n"
  let doc = ReadingDocument.build(text:source,kind:.markdown,palette:RenderAuditProbe.palette,fontSize:16,readingFontName:"system",lineSpacing:6,paragraphSpacing:13)
  let bitmap=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1,pixelsHigh:1,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:4,bitsPerPixel:32)!
  let png=bitmap.representation(using:.png,properties:[:])!
  let loaded=NSMutableAttributedString(attributedString:doc.attributedText)
  var imageRange:NSRange?
  loaded.enumerateAttribute(ReadingMediaLoader.referenceAttribute,in:NSRange(location:0,length:loaded.length)) { v,r,_ in if v as? String == "photo.png" { imageRange=r } }
  if let r=imageRange { loaded.replaceCharacters(in:r,with:NSAttributedString(attachment:ReadingImageAttachment(pngData:png,originalData:png,pixelSize:NSSize(width:1,height:1),reference:"photo.png",alt:"photo",width:400))) }
  let builder=StrictPrintBuilder()
  for (name,rendered) in [("without-loaded-local-image",Optional<ReadingDocument>.none),("with-loaded-local-image",Optional(doc.replacingPresentation(loaded)))] {
   let result=builder.buildPrintableAttributedString(for:ReaderTab(file:ProbeFile(text:source),kind:.markdown,rendered:rendered),contentWidth:507.28)
   var widths:[CGFloat]=[]
   result.enumerateAttribute(.attachment,in:NSRange(location:0,length:result.length)) { v,_,_ in if let a=v as? NSTextAttachment,!(a is ReadingImageAttachment) { widths.append(a.bounds.width) } }
   print("PRINT \(name): graphicWidths=\(widths) allowed=491.28")
  }
  // An actual ReadingTextView placed in a scroll view; no NSWindow is created.
  let scroll=NSScrollView(frame:NSRect(x:0,y:0,width:600,height:180))
  let view=ReadingTextView(frame:NSRect(x:0,y:0,width:580,height:6000))
  view.isVerticallyResizable=true
  view.textContainer?.widthTracksTextView=false
  view.textContainer?.containerSize=NSSize(width:540,height:100000)
  scroll.documentView=view
  let text=NSMutableAttributedString(string:"")
  for i in 0..<20 {
   text.append(NSAttributedString(string:"let value\(i) = \(i)\n",attributes:[.font:NSFont.monospacedSystemFont(ofSize:16,weight:.regular),TextFeatures.codeBlockIDAttribute:i,TextFeatures.codeLanguageAttribute:"swift",TextFeatures.codeSourceAttribute:"let value\(i) = \(i)"]))
   text.append(NSAttributedString(string:String(repeating:"plain line\n",count:12),attributes:[.font:NSFont.systemFont(ofSize:16)]))
  }
  view.textStorage?.setAttributedString(text)
  view.layoutManager?.ensureLayout(for:view.textContainer!)
  view.updateCodeBlockOverlays()
  func visibleHeaders()->Int { view.subviews.filter{$0.accessibilityIdentifier()=="CodeBlockHeaderOverlay" && $0.frame.intersects(view.visibleRect)}.count }
  print("OVERLAY initial visibleHeaders=\(visibleHeaders()) visible=\(view.visibleRect)")
  scroll.contentView.scroll(to:NSPoint(x:0,y:1800))
  scroll.reflectScrolledClipView(scroll.contentView)
  // ReaderWindow.scrolled line 1490 skips updateCodeBlockOverlays when !reading (split preview).
  print("OVERLAY after-split-preview-scroll visibleHeaders=\(visibleHeaders()) visible=\(view.visibleRect)")
  view.updateCodeBlockOverlays()
  print("OVERLAY after-explicit-refresh visibleHeaders=\(visibleHeaders()) visible=\(view.visibleRect)")
 }
}
