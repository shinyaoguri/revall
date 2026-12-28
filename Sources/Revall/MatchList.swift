import RevallCore
import RevallDesign
import SwiftUI

/// 中央の列。検索していればすべての一致、していなければレポートの一覧
struct MatchList: View {
    @Bindable var workspace: Workspace
    @State private var isWriting = false
    @State private var draft = ""

    var body: some View {
        List(selection: $workspace.selected) {
            if isShowingMatches {
                ForEach(workspace.matches) { group in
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
            } else {
                ForEach(workspace.visibleReports) { report in
                    header(report).padding(.vertical, Space.xs).tag(Place.top(of: report.id))
                }
            }
        }
        .overlay { empty }
        .navigationTitle(title)
        .navigationSubtitle(subtitle)
        .safeAreaBar(edge: .top) { if let warning { notice(warning) } }
        .safeAreaBar(edge: .bottom) {
            if workspace.isSearching, workspace.shownFinding == nil, !workspace.result.matches.isEmpty {
                SelectionBar(count: workspace.selection) { isWriting = true }
                    .popover(isPresented: $isWriting, arrowEdge: .top) { editor }
            }
        }
    }

    private var isShowingMatches: Bool { workspace.isSearching || workspace.shownFinding != nil }

    private func header(_ report: Report) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(report.title).font(.headline).foregroundStyle(.primary)
            Text(report.subtitle).font(.subheadline).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }

    private var editor: some View {
        // 音声入力と文章の整形は、まだ作っていない
        FindingEditor(
            count: workspace.selection, place: .thisMac, text: $draft, dictate: nil,
            cancel: { isWriting = false },
            apply: {
                workspace.apply(draft)
                draft = ""
                isWriting = false
            })
    }

    @ViewBuilder private var empty: some View {
        if let reading = workspace.reading {
            ProgressView(value: Double(reading.done), total: Double(max(reading.total, 1))) {
                Text("PDFを読んでいます（\(reading.done)/\(reading.total)）")
            }
            .frame(maxWidth: 240)
        } else if workspace.reports.isEmpty {
            ContentUnavailableView(
                "PDFがありません", systemImage: "doc", description: Text("PDFの入ったフォルダを選んでください"))
        } else if isShowingMatches, workspace.result.matches.isEmpty {
            if workspace.shownFinding == nil { ContentUnavailableView.search(text: workspace.query) }
        }
    }

    private var title: String {
        switch workspace.scope {
        case .group(let name): name
        case .finding: workspace.shownFinding?.text ?? ""
        case .all, nil: "すべて"
        }
    }

    private var subtitle: String {
        guard isShowingMatches else { return "\(workspace.visibleReports.count)件のレポート" }
        let found = workspace.result.matches
        let count = SelectionCount(people: Set(found.map(\.place.report)).count, places: found.count)
        return workspace.result.isTruncated ? "多いため、始めの\(found.count)か所だけ表示" : "\(count.title)が一致"
    }

    /// 検索に漏れがありうることを、黙っていない
    private var warning: String? {
        var parts: [String] = []
        if !workspace.unread.isEmpty { parts.append("\(workspace.unread.count)件は文字を読めず、検索の対象外です。") }
        if workspace.lostTargets > 0 {
            parts.append("PDFが変わったか見つからないため、\(workspace.lostTargets)か所の指摘を表示できません。")
        }
        return parts.isEmpty || workspace.reading != nil ? nil : parts.joined(separator: "\n")
    }

    private func notice(_ text: String) -> some View {
        Label(text, systemImage: "exclamationmark.triangle")
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .help(workspace.unread.map { "\($0.path)：\($0.reason)" }.joined(separator: "\n"))
    }

    private func isChecked(_ id: Place) -> Binding<Bool> {
        Binding {
            workspace.checked.contains(id)
        } set: { isOn in
            if isOn { _ = workspace.checked.insert(id) } else { _ = workspace.checked.remove(id) }
        }
    }
}
