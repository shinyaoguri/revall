import AppKit
import PDFKit
import RevallCore

/// 紙面に赤ペンを入れる。渡された `PDFDocument` だけを変え、ファイルには書かない
@MainActor
public enum RedPen {
    /// 部品の `Look.redPen` と同じ色
    static let color = NSColor(srgbRed: 215 / 255, green: 15 / 255, blue: 39 / 255, alpha: 1)

    /// 下線と番号を足す
    /// - Returns: 足したもの。取り除くときに使う
    @discardableResult
    public static func mark(_ document: PDFDocument, with targets: [NumberedTarget]) -> [PDFAnnotation] {
        targets.flatMap { numbered -> [PDFAnnotation] in
            guard let selection = selection(of: numbered.target.place, in: document),
                let page = selection.pages.first
            else { return [] }
            let lines = selection.selectionsByLine().map { $0.bounds(for: page) }
            guard let last = lines.last else { return [] }
            let added = lines.map(underline) + [number(numbered.number, after: last)]
            added.forEach(page.addAnnotation)
            return added
        }
    }

    public static func selection(of place: Place, in document: PDFDocument) -> PDFSelection? {
        guard place.length > 0, let page = document.page(at: place.page) else { return nil }
        return page.selection(for: NSRange(location: place.location, length: place.length))
    }

    private static func underline(_ bounds: CGRect) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: bounds, forType: .underline, withProperties: nil)
        annotation.color = color
        return annotation
    }

    /// 番号は、文字を隠さないように、一致した文字の右上へ小さく置く
    private static func number(_ number: Int, after bounds: CGRect) -> PDFAnnotation {
        let font = NSFont.boldSystemFont(ofSize: 7)
        let text = "\(number)"
        let width = (text as NSString).size(withAttributes: [.font: font]).width + 6
        let box = CGRect(x: bounds.maxX - 2, y: bounds.maxY - 3, width: width, height: 10)
        let annotation = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
        annotation.contents = text
        annotation.font = font
        annotation.fontColor = .white
        annotation.color = color
        annotation.alignment = .center
        return annotation
    }
}
