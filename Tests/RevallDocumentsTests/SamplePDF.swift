import CoreGraphics
import CoreText
import Foundation
import Testing

/// 架空のレポートを PDF にする
func writePDF(_ pages: [[String]], to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    let font = CTFontCreateWithName("Hiragino Sans" as CFString, 14, nil)
    for lines in pages {
        context.beginPDFPage(nil)
        for (index, line) in lines.enumerated() {
            let text = NSAttributedString(
                string: line, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            context.textPosition = CGPoint(x: 60, y: 740 - CGFloat(index) * 30)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        context.endPDFPage()
    }
    context.closePDF()
}

func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "Revall-\(UUID().uuidString)")
}
