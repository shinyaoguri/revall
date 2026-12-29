import AppKit
import RevallCore
import RevallDesign
import SwiftUI

/// 俯瞰。全員のレポートを、山に分けて 1 画面に並べる
struct MapView: View {
    let workspace: Workspace
    /// 1 つの山を、内容で分ける画面を開く
    let sort: (Pile.ID) -> Void
    @State private var renaming: Pile.ID?
    @State private var newName = ""
    @AppStorage(MapLayout.sizeKey) private var size = MapLayout.standardSize

    var body: some View {
        let piles = workspace.piles
        let statuses = workspace.thumbStatuses
        GeometryReader { area in
            let layout = MapLayout(
                width: area.size.width, piles: piles.count + 1, isPlain: workspace.isUnsorted, size: size)
            // 最後の 1 つは、新しい山を作る枠
            let rowStarts = Array(stride(from: 0, to: piles.count + 1, by: layout.columns))
            ScrollViewReader { scroller in
                ScrollView {
                    VStack(spacing: Space.m) {
                        ForEach(rowStarts, id: \.self) { start in
                            HStack(alignment: .top, spacing: Space.m) {
                                ForEach(0..<layout.columns, id: \.self) { column in
                                    cell(start + column, in: piles, statuses: statuses, layout: layout)
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(Space.m)
                }
                // 幅が変わっても、開いたレポートを見失わない
                .onChange(of: workspace.opened.last?.place.report) { _, report in
                    guard let report else { return }
                    withAnimation { scroller.scrollTo(report) }
                }
            }
        }
        .alert("グループ名を変更", isPresented: isRenaming, presenting: renaming) { pile in
            TextField("グループ名", text: $newName)
            Button("変更") { workspace.rename(pile, to: newName) }
            Button("キャンセル", role: .cancel) {}
        }
    }

    private var isRenaming: Binding<Bool> {
        Binding {
            renaming != nil
        } set: { isShown in
            if !isShown { renaming = nil }
        }
    }

    @ViewBuilder private func cell(
        _ index: Int, in piles: [Pile], statuses: [Report.ID: ReportThumb.Status], layout: MapLayout
    ) -> some View {
        if index < piles.count {
            PileView(
                workspace: workspace, pile: piles[index], others: piles, statuses: statuses, layout: layout,
                severals: workspace.ownersOfMany,
                rename: {
                    newName = piles[index].id
                    renaming = piles[index].id
                },
                sort: { sort(piles[index].id) })
        } else if index == piles.count {
            NewPileView(workspace: workspace)
        } else {
            Color.clear.frame(maxWidth: .infinity, maxHeight: 0)
        }
    }
}

/// 1 つの山
private struct PileView: View {
    let workspace: Workspace
    let pile: Pile
    let others: [Pile]
    let statuses: [Report.ID: ReportThumb.Status]
    let layout: MapLayout
    let severals: Set<String>
    let rename: () -> Void
    let sort: () -> Void
    @State private var isTargeted = false

    private var hits: Int {
        Set(pile.reports.filter { statuses[$0.id, default: .init()].hits > 0 }.map(\.file.owner)).count
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // 1 つも分けていなければ、山の名前と箱は意味を持たない
            if !layout.isPlain { header }
            WrapLayout(cell: layout.cell) {
                ForEach(pile.reports) { report in thumb(report) }
            }
        }
        .padding(layout.isPlain ? 0 : Space.m)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(fill, in: shape)
        .contentShape(shape)
        .dropDestination(for: String.self) { ids, _ in
            workspace.move(ids, to: pile.id) != nil
        } isTargeted: {
            isTargeted = $0
        }
        .contextMenu {
            Button("内容でグループ分け…", action: sort)
                .disabled(pile.reports.count < Grouping.minimumReports)
            if pile.isAdded {
                Divider()
                Button("グループ名を変更…", action: rename)
                Button("グループを解除") { workspace.removePile(pile.id) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(pile.name)、\(pile.people)人")
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(pile.name).font(.headline).lineLimit(1).help(pile.name)
            Text("\(pile.people)人").font(.subheadline).foregroundStyle(.secondary)
            Spacer(minLength: 0)
            if hits > 0 { Text("\(hits)人が一致").font(.subheadline).fixedSize() }
        }
        .frame(height: MapLayout.headerHeight, alignment: .top)
    }

    private var fill: AnyShapeStyle {
        if isTargeted { return AnyShapeStyle(.tint.opacity(0.2)) }
        return layout.isPlain ? AnyShapeStyle(.clear) : AnyShapeStyle(.quinary)
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Space.s) }

    private func thumb(_ report: Report) -> some View {
        let status = statuses[report.id, default: .init()]
        return ReportThumb(
            image: report.thumbnail?.image, name: layout.showsNames ? report.title : nil,
            detail: severals.contains(report.file.owner) ? report.fileName : report.student?.number ?? "",
            width: layout.thumb, status: status
        )
        .onTapGesture {
            workspace.openReport(report.id, adding: NSEvent.modifierFlags.contains(.command))
        }
        .draggable(report.id)
        .help([report.title, report.subtitle].filter { !$0.isEmpty }.joined(separator: "\n"))
        .onHover { if $0 { workspace.peeked = report.id } }
        .focusable(interactions: .activate)
        .onKeyPress(keys: [.return, .space]) { press in
            workspace.openReport(report.id, adding: press.modifiers.contains(.command))
            return .handled
        }
        .contextMenu { menu(report, status) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status.hits > 0 ? "\(report.title)、\(status.hits)か所が一致" : report.title)
        .accessibilityAddTraits(status.order == nil ? .isButton : [.isButton, .isSelected])
        .accessibilityAction { workspace.openReport(report.id) }
        .id(report.id)
    }

    @ViewBuilder private func menu(_ report: Report, _ status: ReportThumb.Status) -> some View {
        Button("開く") { workspace.openReport(report.id) }
        if status.order == nil, !workspace.opened.isEmpty {
            Button("並べて表示") { workspace.openReport(report.id, adding: true) }
        }
        if status.hits > 0, workspace.shownFinding == nil {
            Divider()
            Button(status.isTarget ? "検索結果の選択を解除" : "検索結果を選択") {
                workspace.setChecked(!status.isTarget, for: report.id)
            }
        }
        Divider()
        Menu("グループに移動") {
            ForEach(others.filter { $0.id != pile.id }) { other in
                Button(other.name) { workspace.move([report.id], to: other.id) }
            }
            if let home = workspace.hiddenHome(of: report) {
                Button(Pile.name(of: home)) { workspace.move([report.id], to: home) }
            }
            Button("新規グループ") { workspace.move([report.id], to: nil) }
        }
    }
}

/// ここへ動かすと、新しい山になる
private struct NewPileView: View {
    let workspace: Workspace
    @State private var isTargeted = false

    var body: some View {
        Text("ここにドラッグして新規グループを作成")
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, minHeight: 72, maxHeight: .infinity)
            .overlay {
                RoundedRectangle(cornerRadius: Space.s)
                    .strokeBorder(
                        isTargeted ? AnyShapeStyle(.tint) : AnyShapeStyle(.tertiary),
                        style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
            }
            .contentShape(.rect)
            .dropDestination(for: String.self) { ids, _ in
                workspace.move(ids, to: nil) != nil
            } isTargeted: {
                isTargeted = $0
            }
    }
}

extension Workspace {
    /// 俯瞰の紙に出す印
    var thumbStatuses: [Report.ID: ReportThumb.Status] {
        let shown = shownReports
        let hits = Dictionary(grouping: result.matches, by: \.place.report).mapValues(\.count)
        let targets = Set(checked.map(\.report))
        let marked = Set(notebook.findings.flatMap { $0.targets.map(\.place.report) })
        let reviews = reviewStates
        let order = Dictionary(uniqueKeysWithValues: opened.enumerated().map { ($1.place.report, $0 + 1) })
        return Dictionary(
            uniqueKeysWithValues: reports.map { report in
                var status = ReportThumb.Status()
                status.hits = hits[report.id] ?? 0
                // 付けた指摘を見ているときは、対象を選ばない
                status.isTarget = shownFinding != nil || targets.contains(report.id)
                status.isDimmed = shown.map { !$0.contains(report.id) } ?? false
                status.order = order[report.id]
                status.isMarked = marked.contains(report.id)
                status.review = reviews[report.id]
                return (report.id, status)
            })
    }
}
