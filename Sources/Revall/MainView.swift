import RevallCore
import RevallDesign
import SwiftUI

/// 主画面。全員を俯瞰し、選んだレポートを横に開いて読む。俯瞰は消さずに、左へ縮める
struct MainView: View {
    /// 左に出すもの
    private enum Face: String, CaseIterable {
        case map = "俯瞰"
        case list = "一覧"
    }

    @Bindable var workspace: Workspace
    @Binding var isChoosing: Bool
    @Binding var isExporting: Bool
    @Binding var sorting: SortScope?
    var title = "revall"
    @Environment(\.undoManager) private var undoManager
    @State private var face = Face.map
    @State private var isShowingFindings = false

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                HStack(spacing: 0) {
                    overview.frame(width: overviewWidth(in: area.size.width))
                    if !workspace.opened.isEmpty {
                        Divider()
                        ReadingView(workspace: workspace).frame(maxWidth: .infinity)
                    }
                }
            }
            .safeAreaBar(edge: .bottom) {
                if !workspace.reports.isEmpty {
                    BottomBar(workspace: workspace, showsSize: face == .map)
                }
            }
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .toolbar { toolbar }
        }
        .searchable(text: $workspace.query, placement: .toolbar, prompt: "全員のレポートを検索")
        .sheet(isPresented: $isExporting) { ExportSheet(workspace: workspace) }
        .sheet(item: $sorting) { SortSheet(workspace: workspace, scope: $0) }
        .onChange(of: undoManager, initial: true) { workspace.undoManager = undoManager }
        .alert(
            "問題がありました", isPresented: hasProblem, presenting: workspace.problem
        ) { _ in
        } message: {
            Text($0)
        }
    }

    private var hasProblem: Binding<Bool> {
        Binding {
            workspace.problem != nil
        } set: { isShown in
            if !isShown { workspace.problem = nil }
        }
    }

    private var welcome: some View {
        ContentUnavailableView {
            Label("レポートのフォルダを開く", systemImage: "folder")
        } description: {
            Text("PDFの入ったフォルダを選ぶか、ここへドラッグします。\n中のフォルダごとに、山に分かれます。")
        } actions: {
            Button("フォルダを選ぶ…") { isChoosing = true }.buttonStyle(.borderedProminent)
        }
    }

    /// 並べる数が増えるほど、俯瞰を細くする
    private func overviewWidth(in width: CGFloat) -> CGFloat {
        let widths: [CGFloat] = [440, 340, 260, 240]
        guard !workspace.opened.isEmpty else { return width }
        // 一覧は、文を読める幅を残す
        let wanted = max(widths[min(workspace.opened.count, widths.count) - 1], face == .list ? 320 : 0)
        return min(wanted, (width * 0.45).rounded())
    }

    @ViewBuilder private var overview: some View {
        if workspace.folder == nil {
            welcome.frame(maxHeight: .infinity)
        } else if let reading = workspace.reading {
            ProgressView(value: Double(reading.done), total: Double(max(reading.total, 1))) {
                Text("PDFを読んでいます（\(reading.done)/\(reading.total)）")
            }
            .frame(maxWidth: 240, maxHeight: .infinity)
        } else if workspace.reports.isEmpty {
            ContentUnavailableView(
                "PDFがありません", systemImage: "doc", description: Text("PDFの入ったフォルダを選んでください"))
        } else {
            VStack(spacing: 0) {
                notices
                switch face {
                case .map: MapView(workspace: workspace) { sorting = SortScope(pile: $0) }
                case .list: MatchList(workspace: workspace)
                }
            }
        }
    }

    private var subtitle: String {
        guard workspace.folder != nil, workspace.reading == nil else { return "" }
        guard workspace.isShowingMatches else {
            return countTitle
        }
        let found = workspace.result.matches
        let count = SelectionCount(
            people: workspace.people(Set(found.map(\.place.report))), places: found.count)
        return workspace.result.isTruncated ? "多いため、始めの\(found.count)か所だけ表示" : "\(count.title)が一致"
    }

    /// 例: 40人・42件・3つの山
    private var countTitle: String {
        let files = workspace.reports.count
        let people = Set(workspace.reports.map(\.file.owner)).count
        var parts = ["\(people)人"]
        if files != people { parts.append("\(files)件") }
        if !workspace.isUnsorted { parts.append("\(workspace.piles.count)つの山") }
        return parts.joined(separator: "・")
    }

    /// 検索に漏れがありうることと、名前を読んでいる途中であることを、黙っていない
    @ViewBuilder private var notices: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if !workspace.unread.isEmpty {
                Label(
                    "\(workspace.unread.count)件は文字を読めず、検索の対象外です。", systemImage: "exclamationmark.triangle"
                )
                .help(workspace.unread.map { "\($0.path)：\($0.reason)" }.joined(separator: "\n"))
            }
            if workspace.lostTargets > 0 {
                Label(
                    "PDFが変わったか見つからないため、\(workspace.lostTargets)か所の指摘を表示できません。",
                    systemImage: "exclamationmark.triangle")
            }
            if workspace.namesLeft > 0 {
                HStack(spacing: Space.s) {
                    Text("学生名を読み取り中（残り\(workspace.namesLeft)）")
                    ProcessingPlaceLabel(.thisMac)
                }
            } else if !workspace.canReadNames, workspace.reports.contains(where: { $0.student == nil }) {
                Text("Apple Intelligenceを使えないため、学生名の代わりにファイル名を表示しています。")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.m)
        .padding(.top, Space.s)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Picker("左に出すもの", selection: $face) {
                ForEach(Face.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(workspace.reports.isEmpty)
        }
        ToolbarItem {
            Button("内容で分ける", systemImage: "rectangle.3.group") { sorting = SortScope(pile: nil) }
                .help("全員のレポートを、使っている言葉の近さで山に分ける")
                .disabled(workspace.reports.isEmpty)
        }
        ToolbarItem {
            Menu("対象", systemImage: "checklist") {
                Button("すべて入れる") { workspace.checked = Set(workspace.result.matches.map(\.id)) }
                Button("すべて外す") { workspace.checked = [] }
            }
            .help("一致した箇所を、指摘を付ける対象に入れる")
            .disabled(
                !workspace.isSearching || workspace.shownFinding != nil || workspace.result.matches.isEmpty)
        }
        ToolbarItem {
            Button("付けた指摘", systemImage: "pencil.line") { isShowingFindings.toggle() }
                .help("付けた指摘の一覧")
                .disabled(workspace.reports.isEmpty)
                .popover(isPresented: $isShowingFindings, arrowEdge: .bottom) {
                    FindingList(workspace: workspace)
                }
        }
        ToolbarItem {
            Button("書き出す", systemImage: "square.and.arrow.up") { isExporting = true }
                .help("赤ペンを入れたPDFを、学生ごとに書き出す")
                .disabled(workspace.reports.isEmpty)
        }
    }
}
