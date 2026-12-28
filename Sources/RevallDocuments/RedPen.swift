import AppKit
import PDFKit
import RevallCore

/// 紙面に赤ペンを入れる。渡された `PDFDocument` だけを変え、ファイルには書かない
public enum RedPen {
    /// 部品の `Look.redPen` と同じ色
    static let color = NSColor(srgbRed: 215 / 255, green: 15 / 255, blue: 39 / 255, alpha: 1)

    /// 下線と番号を足す
    /// - Returns: 足したもの。取り除くときに使う
    @discardableResult
    public static func mark(_ document: PDFDocument, with targets: [NumberedTarget]) -> [PDFAnnotation] {
        // 同じ所に付けた番号どうしが重ならないように、置いた場所を覚えておく
        var boxes: [Int: [CGRect]] = [:]
        return targets.flatMap { numbered -> [PDFAnnotation] in
            guard let selection = selection(of: numbered.target.place, in: document),
                let page = selection.pages.first
            else { return [] }
            let lines = selection.selectionsByLine().map { $0.bounds(for: page) }
            guard let last = lines.last else { return [] }
            let index = numbered.target.place.page
            let paper = page.bounds(for: .cropBox)
            let box = box(for: numbered.number, after: last, in: paper, avoiding: boxes[index] ?? [])
            boxes[index, default: []].append(box)
            let added = lines.map(underline) + [number(numbered.number, in: box)]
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

    private static var numberFont: NSFont { .boldSystemFont(ofSize: 7) }

    /// 番号は、文字を隠さないように、一致した文字の右上へ小さく置く
    static func box(
        for number: Int, after text: CGRect, in page: CGRect, avoiding others: [CGRect]
    ) -> CGRect {
        let width = ("\(number)" as NSString).size(withAttributes: [.font: numberFont]).width + 6
        var box = CGRect(x: text.maxX - 2, y: text.maxY - 3, width: width, height: 10)
        box.origin.x = min(box.minX, page.maxX - width)
        while let other = others.first(where: { $0.intersects(box) }) {
            box.origin.x = other.maxX + 1
            // 右に空きが無ければ、上の段へ置く
            if box.maxX > page.maxX {
                box.origin.x = min(text.maxX - 2, page.maxX - width)
                box.origin.y = other.maxY + 1
            }
        }
        return box
    }

    private static func number(_ number: Int, in box: CGRect) -> PDFAnnotation {
        let annotation = PDFAnnotation(bounds: box, forType: .freeText, withProperties: nil)
        annotation.contents = "\(number)"
        annotation.font = numberFont
        annotation.fontColor = .white
        annotation.color = color
        annotation.alignment = .center
        return annotation
    }
}
