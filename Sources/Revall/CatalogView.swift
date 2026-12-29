import RevallDesign
import SwiftUI

/// 独自の部品を並べて確かめる画面
struct CatalogView: View {
    @State private var isChecked = true
    @State private var finding = "「センサー」は「センサ」と表記してください。"
    private let count = SelectionCount(people: 4, places: 5)

    /// 一致なし、対象、対象外と指摘済み、開いている
    private static let thumbs: [ReportThumb.Status] = {
        var dimmed = ReportThumb.Status()
        dimmed.isDimmed = true
        var target = ReportThumb.Status()
        target.hits = 3
        target.isTarget = true
        var marked = ReportThumb.Status()
        marked.hits = 1
        marked.isMarked = true
        marked.review = .remaining
        var opened = target
        opened.order = 1
        return [dimmed, target, marked, opened]
    }()

    var body: some View {
        Form {
            Section("MatchRow") {
                MatchRow(
                    before: "距離を測る", hit: "センサー", after: "を台車の前面に取り付けた。", page: 2,
                    isChecked: $isChecked)
            }
            Section("SelectionBar") {
                SelectionBar(count: count, gather: {}, action: {})
                SelectionBar(count: SelectionCount(people: 0, places: 0), gather: {}, action: {})
            }
            Section("ReportThumb") {
                HStack(spacing: Space.l) {
                    ForEach(Self.thumbs.indices, id: \.self) { index in
                        ReportThumb(
                            image: nil, name: "青木", detail: "k26001", width: 72, status: Self.thumbs[index])
                    }
                }
                .padding(Space.s)
            }
            Section("FindingEditor") {
                FindingEditor(
                    count: count, place: .thisMac, text: $finding, dictate: {}, cancel: {}, apply: {})
            }
            Section("StateLabel") {
                HStack(spacing: Space.l) {
                    ForEach(FindingState.allCases, id: \.self) { StateLabel($0) }
                }
            }
            Section("RedPenMark") {
                HStack(spacing: Space.s) { ForEach([1, 12, 128], id: \.self) { RedPenMark($0) } }
            }
            Section("ProcessingPlaceLabel") {
                HStack(spacing: Space.l) {
                    ProcessingPlaceLabel(.thisMac)
                    ProcessingPlaceLabel(.external(name: "Claude Code"))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 720)
    }
}
