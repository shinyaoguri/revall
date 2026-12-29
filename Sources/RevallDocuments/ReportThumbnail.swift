import CoreGraphics
import Foundation

/// 俯瞰に並べる、1 ページ目の小さな画像
public struct ReportThumbnail: @unchecked Sendable {
    /// 作った後に変えない
    public let image: CGImage

    /// 初めの大きさで見せる幅の 2 倍より、少し大きい。数百人分を持つので、これ以上は細かくしない
    static let width = 256

    /// 描けなければ `nil`。画像が無くても、レポートは読める
    public static func draw(_ url: URL) -> ReportThumbnail? {
        guard let document = CGPDFDocument(url as CFURL), let page = document.page(at: 1) else { return nil }
        let isSideways = page.rotationAngle % 180 != 0
        let crop = page.getBoxRect(.cropBox)
        let paper = isSideways ? CGSize(width: crop.height, height: crop.width) : crop.size
        guard paper.width > 0, paper.height > 0 else { return nil }
        let height = min(max(Int(CGFloat(width) * paper.height / paper.width), 1), width * 3)
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(frame)
        context.interpolationQuality = .high
        context.concatenate(
            page.getDrawingTransform(.cropBox, rect: frame, rotate: 0, preserveAspectRatio: true))
        context.drawPDFPage(page)
        return context.makeImage().map(ReportThumbnail.init)
    }
}
