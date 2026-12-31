import CoreGraphics

/// PDF の 1 ページを、白い紙の上に描く
enum PageRenderer {
    /// 描けなければ `nil`
    static func draw(_ page: CGPDFPage, width: Int, space: CGColorSpace) -> CGContext? {
        let isSideways = page.rotationAngle % 180 != 0
        let crop = page.getBoxRect(.cropBox)
        let paper = isSideways ? CGSize(width: crop.height, height: crop.width) : crop.size
        guard paper.width > 0, paper.height > 0 else { return nil }
        let height = min(max(Int(CGFloat(width) * paper.height / paper.width), 1), width * 3)
        let alpha: CGImageAlphaInfo = space.model == .monochrome ? .none : .noneSkipLast
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: alpha.rawValue)
        else { return nil }
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(frame)
        context.interpolationQuality = .high
        // `getDrawingTransform` は拡大しない。小さい紙は、自分で広げる
        let scale = min(CGFloat(width) / paper.width, CGFloat(height) / paper.height)
        if scale > 1 {
            context.scaleBy(x: scale, y: scale)
            context.concatenate(
                page.getDrawingTransform(
                    .cropBox, rect: CGRect(origin: .zero, size: paper), rotate: 0, preserveAspectRatio: true))
        } else {
            context.concatenate(
                page.getDrawingTransform(.cropBox, rect: frame, rotate: 0, preserveAspectRatio: true))
        }
        context.drawPDFPage(page)
        return context
    }
}
