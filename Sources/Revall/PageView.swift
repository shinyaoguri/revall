import PDFKit
import RevallCore
import RevallDocuments
import SwiftUI

/// 紙面。選んだ箇所を黄色で示し、付けた指摘を赤ペンで重ねる。ファイルは変えない
struct PageView: NSViewRepresentable {
    let report: Report
    let place: Place
    let marks: [NumberedTarget]

    @MainActor final class Coordinator {
        var digest: String?
        var place: Place?
        var marks: [NumberedTarget] = []
        var annotations: [PDFAnnotation] = []
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        let shown = context.coordinator
        if shown.digest != report.text.digest {
            view.document = PDFDocument(url: report.file.url)
            shown.digest = report.text.digest
            shown.place = nil
            shown.marks = []
            shown.annotations = []
        }
        guard let document = view.document else { return }
        if shown.marks != marks {
            for annotation in shown.annotations { annotation.page?.removeAnnotation(annotation) }
            shown.annotations = RedPen.mark(document, with: marks)
            shown.marks = marks
        }
        if shown.place != place {
            shown.place = place
            if let selection = RedPen.selection(of: place, in: document) {
                selection.color = .systemYellow.withAlphaComponent(0.5)
                view.highlightedSelections = [selection]
                view.go(to: selection)
            } else {
                view.highlightedSelections = nil
                view.goToFirstPage(nil)
            }
        }
    }
}
