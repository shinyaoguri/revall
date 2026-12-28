import RevallDesign
import SwiftUI

/// 独自の部品を並べて確かめる画面
struct CatalogView: View {
    @State private var isChecked = true
    @State private var finding = "「センサー」は「センサ」と表記してください。"
    private let count = SelectionCount(people: 4, places: 5)

    var body: some View {
        Form {
            Section("MatchRow") {
                MatchRow(
                    before: "距離を測る", hit: "センサー", after: "を台車の前面に取り付けた。", page: 2,
                    isChecked: $isChecked)
            }
            Section("SelectionBar") {
                SelectionBar(count: count) {}
                SelectionBar(count: SelectionCount(people: 0, places: 0)) {}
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
