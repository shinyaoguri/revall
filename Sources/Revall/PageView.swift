import PDFKit
import RevallCore
import RevallDocuments
import SwiftUI

/// 紙面。一致した箇所を黄色で示し、付けた指摘を赤ペンで重ねる。ファイルは変えない
struct PageView: NSViewRepresentable {
    let report: Report
    /// 見せる箇所
    let place: Place
    /// 一致したすべての箇所
    let hits: [Place]
    /// 隣の紙面と、見出しの高さをそろえる
    let isAligned: Bool
    let marks: [NumberedTarget]

    @MainActor final class Coordinator {
        /// 開いているファイルと、その中身の指紋
        var source: [String] = []
        var place: Place?
        var hits: [Place] = []
        var marks: [NumberedTarget] = []
        var annotations: [PDFAnnotation] = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PaperView {
        let view = PaperView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateNSView(_ view: PaperView, context: Context) {
        let shown = context.coordinator
        let source = [report.id, report.text.digest]
        if shown.source != source {
            view.document = PDFDocument(url: report.file.url)
            shown.source = source
            shown.place = nil
            shown.hits = []
            shown.marks = []
            shown.annotations = []
        }
        guard let document = view.document else { return }
        if shown.marks != marks {
            for annotation in shown.annotations { annotation.page?.removeAnnotation(annotation) }
            shown.annotations = RedPen.mark(document, with: marks)
            shown.marks = marks
        }
        guard shown.place != place || shown.hits != hits else { return }
        view.highlightedSelections = highlights(in: document)
        if shown.place != place, let destination = destination(in: document) { view.show(destination) }
        shown.place = place
        shown.hits = hits
    }

    /// 見せる箇所は濃く、ほかの一致は薄くする
    private func highlights(in document: PDFDocument) -> [PDFSelection] {
        (hits.filter { $0 != place } + [place]).compactMap { hit in
            let selection = RedPen.selection(of: hit, in: document)
            selection?.color = .systemYellow.withAlphaComponent(hit == place ? 0.5 : 0.25)
            return selection
        }
    }

    private func destination(in document: PDFDocument) -> PDFDestination? {
        guard let selection = RedPen.selection(of: place, in: document),
            let page = selection.pages.first
        else {
            // 文字を読み取れないページは、位置が無いのでページの上端を見せる
            guard let page = document.page(at: place.page) ?? document.page(at: 0) else { return nil }
            return PDFDestination(page: page, at: Self.point(page.bounds(for: .cropBox).maxY))
        }
        // 一致した箇所は、前の文も読めるように上を空ける
        let margin: CGFloat = isAligned ? 12 : 120
        let top = min(selection.bounds(for: page).maxY + margin, page.bounds(for: .cropBox).maxY)
        return PDFDestination(page: page, at: Self.point(top))
    }

    private static func point(_ y: CGFloat) -> CGPoint { CGPoint(x: kPDFDestinationUnspecifiedValue, y: y) }
}

/// 大きさと倍率が決まってから、見せる箇所へ移る
final class PaperView: PDFView {
    private var pending: PDFDestination?

    func show(_ destination: PDFDestination) {
        pending = destination
        needsLayout = true
    }

    override func layout() {
        super.layout()
        guard let destination = pending, bounds.width > 0 else { return }
        pending = nil
        go(to: destination)
    }
}
