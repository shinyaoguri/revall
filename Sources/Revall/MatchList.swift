import RevallCore
import RevallDesign
import SwiftUI

/// 一致した箇所を 1 つずつ確かめる一覧。検索していなければ、レポートの一覧
struct MatchList: View {
    @Bindable var workspace: Workspace

    var body: some View {
        List(selection: selection) {
            if workspace.isShowingMatches {
                ForEach(workspace.matches) { group in
                    if group.matches.isEmpty {
                        row(group.report)
                    } else {
                        Section {
                            ForEach(group.matches) { match in
                                MatchRow(
                                    before: match.before, hit: match.hit, after: match.after,
                                    page: match.place.page + 1, number: workspace.number(at: match.place),
                                    isChecked: workspace.shownFinding == nil ? isChecked(match.id) : nil
                                )
                                .tag(match.id)
                            }
                        } header: {
                            header(group.report)
                        }
                    }
                }
            } else {
                ForEach(workspace.piles) { pile in
                    Section(pile.name) {
                        ForEach(pile.reports) { row($0) }
                    }
                }
            }
        }
        .overlay {
            if workspace.isSearching, workspace.shownFinding == nil, workspace.result.matches.isEmpty {
                ContentUnavailableView.search(text: workspace.query)
            } else if workspace.shownFinding == nil, workspace.filtered?.passing.isEmpty == true {
                ContentUnavailableView(
                    "条件に合うレポートがありません", systemImage: "line.3.horizontal.decrease",
                    description: Text("条件を外すか、字数や言葉を変えてください"))
            }
        }
    }

    /// 最後に開いた箇所。別の行を選ぶと、紙面を開く
    private var selection: Binding<Place?> {
        Binding {
            workspace.opened.last?.place
        } set: { place in
            if let place { workspace.open(place) }
        }
    }

    private func row(_ report: Report) -> some View {
        header(report).padding(.vertical, Space.xs).tag(Place.top(of: report.id))
    }

    private func header(_ report: Report) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(report.title).font(.headline).foregroundStyle(.primary)
            Text(report.subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }

    private func isChecked(_ id: Place) -> Binding<Bool> {
        Binding {
            workspace.checked.contains(id)
        } set: { isOn in
            if isOn { _ = workspace.checked.insert(id) } else { _ = workspace.checked.remove(id) }
        }
    }
}
