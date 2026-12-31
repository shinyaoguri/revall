import PDFKit

/// 文字を取り出せないページが白紙かどうかを、描いて見分ける
enum PageInk {
    /// 1 ポイントがほぼ 1 画素になる幅。細くしすぎると、手書きの線が地の色に紛れる
    private static let width = 600
    /// 地の色とこれだけ違えば、書かれたものとみなす (0〜255)。スキャンした紙のむらは、これより小さい
    private static let contrast = 32
    /// これより少なければ、ほこりとみなす
    private static let least = 20

    /// 何か書かれている。確かめられないときも、見落とさないように `true` にする
    static func isWritten(_ page: PDFPage) -> Bool {
        // 書き込みは `CGPDFPage` に描かれない。リンクは目に見えない
        if page.annotations.contains(where: { !["Link", "Popup"].contains($0.type) }) { return true }
        guard let source = page.pageRef,
            let context = PageRenderer.draw(source, width: width, space: CGColorSpaceCreateDeviceGray()),
            let data = context.data
        else { return true }
        var histogram = [Int](repeating: 0, count: 256)
        for y in 0..<context.height {
            let row = UnsafeRawBufferPointer(start: data + y * context.bytesPerRow, count: context.width)
            for value in row { histogram[Int(value)] += 1 }
        }
        // 最も多い色を、紙の地とみなす
        guard let paper = histogram.indices.max(by: { histogram[$0] < histogram[$1] }) else { return true }
        let written = histogram.indices.filter { abs($0 - paper) > contrast }.map { histogram[$0] }
        return written.reduce(0, +) >= least
    }
}
