import RevallCore
import RevallDesign
import SwiftUI
import UniformTypeIdentifiers

/// 主画面。全員を俯瞰し、選んだレポートを横に開いて読む。俯瞰は消さずに、左へ縮める
struct MainView: View {
    /// 左に出すもの
    private enum Face: String, CaseIterable {
        case map = "アイコン"
        case list = "リスト"
        /// 前回と比べているときだけ選べる
        case review = "修正の確認"
    }

    @Bindable var workspace: Workspace
    let asking: Asking
    @Binding var isChoosing: Bool
    @Binding var isExporting: Bool
    @Binding var sorting: SortScope?
    @Binding var isChoosingPrevious: Bool
    var title = "revall"
    @Environment(\.undoManager) private var undoManager
    @State private var face = Face.map
    @State private var isShowingFindings = false
    @State private var isShowingUnreadPages = false
    @State private var isAsking = false

    var body: some View {
        NavigationStack {
            GeometryReader { area in
                HStack(spacing: 0) {
                    overview.frame(width: overviewWidth(in: area.size.width))
                    if face == .review {
                        if let item = workspace.reviewing {
                            Divider()
                            ReviewView(workspace: workspace, item: item).frame(maxWidth: .infinity)
                        }
                    } else if !workspace.opened.isEmpty {
                        Divider()
                        ReadingView(workspace: workspace).frame(maxWidth: .infinity)
                    }
                }
            }
            .safeAreaBar(edge: .top) {
                if showsFilter, !workspace.reports.isEmpty {
                    FilterBar(workspace: workspace, asking: asking, close: stopAsking)
                }
            }
            .fileImporter(isPresented: $isChoosingPrevious, allowedContentTypes: [.folder]) { choice in
                switch choice {
                case .success(let url):
                    workspace.compare(with: url)
                    if workspace.previous != nil { face = .review }
                case .failure(let error):
                    workspace.problem = "フォルダを選択できませんでした。\(error.localizedDescription)"
                }
            }
            .fileDialogDefaultDirectory(workspace.folder?.url.deletingLastPathComponent())
            .safeAreaBar(edge: .bottom) {
                if workspace.reports.isEmpty {
                    EmptyView()
                } else if face == .review {
                    ReviewBar(workspace: workspace)
                } else {
                    BottomBar(workspace: workspace, showsSize: face == .map)
                }
            }
            .onChange(of: workspace.previous == nil) { _, isAlone in
                if isAlone, face == .review { face = .map }
            }
            .onChange(of: face) {
                if face == .review { asking.interrupt("「修正の確認」に切り替えたため、音声入力を停止しました。") }
            }
            .navigationTitle(title)
            .navigationSubtitle(subtitle)
            .toolbar { toolbar }
            .safeAreaBar(edge: .top) { UpdateBar() }
        }
        .searchable(text: $workspace.query, placement: .toolbar, prompt: "すべてのレポートを検索")
        .sheet(isPresented: $isExporting) { ExportSheet(workspace: workspace) }
        .sheet(item: $sorting) { SortSheet(workspace: workspace, scope: $0) }
        .onChange(of: undoManager, initial: true) { workspace.undoManager = undoManager }
        .alert(
            "問題が発生しました", isPresented: hasProblem, presenting: workspace.problem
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

    /// 修正の確認は、条件で絞り込まない
    private var showsFilter: Bool { isAsking && face != .review }

    /// 見えない条件で絞り込まれたままにしない
    private func stopAsking() {
        isAsking = false
        asking.cancel()
        asking.phrase = ""
        workspace.filter = ReportFilter()
    }

    private var welcome: some View {
        ContentUnavailableView {
            Label("レポートのフォルダを開く", systemImage: "folder")
        } description: {
            Text("PDFが入ったフォルダを選択するか、ここにドラッグしてください。")
        } actions: {
            Button("フォルダを選択…") { isChoosing = true }.buttonStyle(.borderedProminent)
        }
    }

    /// 並べる数が増えるほど、俯瞰を細くする
    private func overviewWidth(in width: CGFloat) -> CGFloat {
        let widths: [CGFloat] = [440, 340, 260, 240]
        if face == .review { return workspace.reviewing == nil ? width : min(440, (width * 0.4).rounded()) }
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
                Text("PDFを読み込み中…（\(reading.done)/\(reading.total)）")
            }
            .frame(maxWidth: 240, maxHeight: .infinity)
        } else if workspace.reports.isEmpty {
            ContentUnavailableView(
                "PDFがありません", systemImage: "doc", description: Text("PDFが入ったフォルダを選択してください。"))
        } else {
            VStack(spacing: 0) {
                notices
                switch face {
                case .map: MapView(workspace: workspace) { sorting = SortScope(pile: $0) }
                case .list: MatchList(workspace: workspace)
                case .review: ReviewList(workspace: workspace)
                }
            }
        }
    }

    private var subtitle: String {
        guard workspace.folder != nil, workspace.reading == nil else { return "" }
        guard workspace.isShowingMatches else {
            return countTitle
        }
        if workspace.shownFinding == nil, !workspace.isSearching {
            guard face != .review else { return countTitle }
            return workspace.filtered.map { "\($0.passing.count)件のレポートが条件に一致" } ?? ""
        }
        let found = workspace.result.matches
        let count = SelectionCount(
            people: workspace.people(Set(found.map(\.place.report))), places: found.count)
        return workspace.result.isTruncated ? "結果が多いため、最初の\(found.count)か所のみ表示" : "\(count.title)が一致"
    }

    /// 例: 40人・42件・3グループ
    private var countTitle: String {
        let files = workspace.reports.count
        let people = Set(workspace.reports.map(\.file.owner)).count
        var parts = ["\(people)人"]
        if files != people { parts.append("\(files)件") }
        if !workspace.isUnsorted { parts.append("\(workspace.piles.count)グループ") }
        return parts.joined(separator: "・")
    }

    /// 検索に漏れがありうることと、名前を読んでいる途中であることを、黙っていない
    @ViewBuilder private var notices: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if !workspace.unread.isEmpty {
                Label(
                    "\(workspace.unread.count)件は文字を読み取れないため、検索できません。", systemImage: "exclamationmark.triangle"
                )
                .help(workspace.unread.map { "\($0.path)：\($0.reason)" }.joined(separator: "\n"))
            }
            if !workspace.partlyUnread.isEmpty { partlyUnreadNotice }
            if workspace.lostTargets > 0 {
                Label(
                    "PDFが変更されたか見つからないため、\(workspace.lostTargets)か所のコメントを表示できません。",
                    systemImage: "exclamationmark.triangle")
            }
            if workspace.namesLeft > 0 {
                HStack(spacing: Space.s) {
                    Text("学生名を読み取り中（残り\(workspace.namesLeft)件）")
                    ProcessingPlaceLabel(.thisMac)
                }
            } else if !workspace.canReadNames, workspace.reports.contains(where: { $0.student == nil }) {
                Text("Apple Intelligenceを使用できないため、学生名の代わりにファイル名を表示しています。")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Space.m)
        .padding(.top, Space.s)
    }

    private var partlyUnreadNotice: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Label(
                "\(workspace.partlyUnread.count)件は一部のページの文字を読み取れないため、検索とフィルタから漏れることがあります。",
                systemImage: "exclamationmark.triangle")
            Button("ページを確認…") { isShowingUnreadPages = true }
                .popover(isPresented: $isShowingUnreadPages, arrowEdge: .bottom) {
                    UnreadPageList(reports: workspace.partlyUnread) { place in
                        isShowingUnreadPages = false
                        // 「修正の確認」には、選んだレポートを開く場所が無い
                        if face == .review { face = .map }
                        workspace.open(place)
                    }
                }
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Picker("表示方法", selection: $face) {
                ForEach(Face.allCases.filter { $0 != .review || workspace.previous != nil }, id: \.self) {
                    Text($0.rawValue).tag($0)
                }
            }
            .pickerStyle(.segmented)
            .disabled(workspace.reports.isEmpty)
        }
        ToolbarItem {
            Button("内容でグループ分け", systemImage: "rectangle.3.group") { sorting = SortScope(pile: nil) }
                .help("内容が似ているレポートをグループにまとめる")
                .disabled(workspace.reports.isEmpty)
        }
        ToolbarItem {
            Button("前回のレポートと比較", systemImage: "arrow.left.arrow.right") { isChoosingPrevious = true }
                .help("前回のコメントが修正されたかを確認")
                .disabled(workspace.reports.isEmpty)
        }
        ToolbarItem {
            Menu("選択", systemImage: "checklist") {
                Button("すべてを選択") { workspace.checked = Set(workspace.result.matches.map(\.id)) }
                Button("すべての選択を解除") { workspace.checked = [] }
            }
            .help("コメントを追加する検索結果を選択")
            .disabled(!workspace.canChoose)
        }
        ToolbarItem {
            Button("フィルタ", systemImage: "line.3.horizontal.decrease") {
                if isAsking { stopAsking() } else { isAsking = true }
            }
            .help("条件を指定してレポートを絞り込む")
            .keyboardShortcut("f", modifiers: [.command, .shift])
            .disabled(workspace.reports.isEmpty || face == .review)
        }
        ToolbarItem {
            Button("コメント", systemImage: "pencil.line") { isShowingFindings.toggle() }
                .help("コメントの一覧を表示")
                .disabled(workspace.reports.isEmpty)
                .popover(isPresented: $isShowingFindings, arrowEdge: .bottom) {
                    FindingList(workspace: workspace)
                }
        }
        ToolbarItem {
            Button("書き出す", systemImage: "square.and.arrow.up") { isExporting = true }
                .help("コメント付きPDFを書き出す")
                .disabled(workspace.reports.isEmpty)
        }
    }
}
