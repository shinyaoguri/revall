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
        return PageRenderer.draw(page, width: width, space: CGColorSpaceCreateDeviceRGB())?
            .makeImage().map(ReportThumbnail.init)
    }
}
