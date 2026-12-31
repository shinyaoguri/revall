import CoreGraphics
import CoreText
import Foundation
import Testing

/// 架空のレポートの 1 ページ
enum SamplePage {
    case text([String])
    /// 文字を画像にしたページ。スキャンと同じく、文字を取り出せない。行が無ければ、白紙をスキャンしたもの
    case scan([String])
}

/// 架空のレポートを PDF にする
func writePDF(_ pages: [[String]], to url: URL) throws {
    try writePDF(pages.map(SamplePage.text), to: url)
}

func writePDF(_ pages: [SamplePage], to url: URL) throws {
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    let context = try #require(CGContext(url as CFURL, mediaBox: &box, nil))
    for page in pages {
        context.beginPDFPage(nil)
        switch page {
        case .text(let lines): draw(lines, in: context)
        case .scan(let lines): context.draw(try scan(lines, size: box.size), in: box)
        }
        context.endPDFPage()
    }
    context.closePDF()
}

private func draw(_ lines: [String], in context: CGContext) {
    let font = CTFontCreateWithName("Hiragino Sans" as CFString, 14, nil)
    for (index, line) in lines.enumerated() {
        let text = NSAttributedString(
            string: line, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
        context.textPosition = CGPoint(x: 60, y: 740 - CGFloat(index) * 30)
        CTLineDraw(CTLineCreateWithAttributedString(text), context)
    }
}

/// 紙の地は、スキャンしたときのように真っ白にせず、わずかなむらを付ける
private func scan(_ lines: [String], size: CGSize) throws -> CGImage {
    let context = try #require(
        CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
    for y in 0..<Int(size.height) {
        context.setFillColor(gray: y.isMultiple(of: 2) ? 0.95 : 0.93, alpha: 1)
        context.fill(CGRect(x: 0, y: CGFloat(y), width: size.width, height: 1))
    }
    context.setFillColor(gray: 0.2, alpha: 1)
    draw(lines, in: context)
    return try #require(context.makeImage())
}

func temporaryFolder() -> URL {
    FileManager.default.temporaryDirectory.appending(path: "Revall-\(UUID().uuidString)")
}
