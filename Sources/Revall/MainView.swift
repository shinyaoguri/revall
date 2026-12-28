import RevallDesign
import SwiftUI

/// 主画面。左で対象を選び、中央でまとめて選択し、右で紙面を確かめる
///
/// まだ見本のデータを出すだけで、PDF の読み込みと検索はしない。
struct MainView: View {
    private enum Source: Hashable { case all, third, second, sensorSpelling, figureMention }

    @Environment(\.openWindow) private var openWindow
    @State private var source: Source? = .third
    @State private var selected: Int? = 1
    @State private var checked = Sample.checked
    @State private var query = "センサー"
    @State private var isWriting = false
    @State private var finding = "「センサー」は「センサ」と表記してください。"

    var body: some View {
        NavigationSplitView {
            sidebar.navigationSplitViewColumnWidth(min: 180, ideal: 200)
        } content: {
            matches.navigationSplitViewColumnWidth(min: 320, ideal: 380)
        } detail: {
            detail
        }
        .searchable(text: $query, placement: .toolbar, prompt: "レポートを検索")
        .toolbar {
            Button("部品の見本", systemImage: "square.grid.2x2") { openWindow(id: "catalog") }
        }
    }

    private var sidebar: some View {
        List(selection: $source) {
            Section("レポート") {
                Label("すべて", systemImage: "doc.on.doc").badge(8).tag(Source.all)
                Label("第3回 実験", systemImage: "doc.text").badge(4).tag(Source.third)
                Label("第2回 実験", systemImage: "doc.text").badge(4).tag(Source.second)
            }
            Section("保存した検索") {
                Label("センサーの表記", systemImage: "magnifyingglass").badge(6).tag(Source.sensorSpelling)
                Label("図への言及", systemImage: "magnifyingglass").badge(2).tag(Source.figureMention)
            }
        }
    }

    private var matches: some View {
        List(selection: $selected) {
            ForEach(Sample.students) { student in
                Section {
                    ForEach(student.matches) { match in
                        MatchRow(
                            before: match.before, hit: match.hit, after: match.after, page: match.page,
                            isChecked: isChecked(match.id)
                        )
                        .tag(match.id)
                    }
                } header: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                        Text(student.name).font(.headline).foregroundStyle(.primary)
                        Text(student.id).font(.subheadline).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("第3回 実験")
        .navigationSubtitle("4人・6か所が一致")
        .safeAreaBar(edge: .bottom) {
            SelectionBar(count: count) { isWriting = true }
                .popover(isPresented: $isWriting, arrowEdge: .top) {
                    FindingEditor(
                        count: count, place: .thisMac, text: $finding, dictate: nil,
                        cancel: { isWriting = false }, apply: { isWriting = false })
                }
        }
    }

    @ViewBuilder private var detail: some View {
        if let student = Sample.students.first(where: { $0.matches.contains { $0.id == selected } }),
            let match = student.matches.first(where: { $0.id == selected })
        {
            SamplePage(student: student, match: match)
        } else {
            ContentUnavailableView("箇所を選んでください", systemImage: "doc.text.magnifyingglass")
        }
    }

    private var count: SelectionCount { Sample.count(of: checked) }

    private func isChecked(_ id: Int) -> Binding<Bool> {
        Binding {
            checked.contains(id)
        } set: {
            if $0 { _ = checked.insert(id) } else { _ = checked.remove(id) }
        }
    }
}

/// PDF を表示できるようになるまでの、紙面の代わり
private struct SamplePage: View {
    let student: SampleStudent
    let match: SampleMatch

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("第3回 実験レポート").font(.title3.bold()).frame(maxWidth: .infinity)
                Text("\(student.id)　\(student.name)").frame(maxWidth: .infinity)
                Text(MatchRow.excerpt(before: match.before, hit: match.hit, after: match.after))
                HStack(spacing: Space.xs) {
                    Text("測定値と実際の距離の関係を図1に示す。").underline(color: Look.redPen)
                    RedPenMark(1)
                }
            }
            .foregroundStyle(Look.paperInk)
            .padding(36)
            .frame(width: 400, alignment: .topLeading)
            .frame(minHeight: 540, alignment: .top)
            .background(Look.paper)
            .environment(\.colorScheme, .light)
            .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            .padding(Space.l)
            .frame(maxWidth: .infinity)
        }
    }
}
