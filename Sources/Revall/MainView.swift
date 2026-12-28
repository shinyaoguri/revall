import RevallCore
import RevallDesign
import SwiftUI
import UniformTypeIdentifiers

/// 主画面。左で対象を選び、中央でまとめて選択し、右で紙面を確かめる
struct MainView: View {
    @Bindable var workspace: Workspace
    @Binding var isChoosing: Bool
    @Binding var isExporting: Bool
    @AppStorage("lastFolder") private var lastFolder = ""

    var body: some View {
        NavigationSplitView {
            SidebarView(workspace: workspace).navigationSplitViewColumnWidth(min: 180, ideal: 220)
        } content: {
            Group {
                if workspace.folder == nil { welcome } else { MatchList(workspace: workspace) }
            }
            .navigationSplitViewColumnWidth(min: 320, ideal: 400)
        } detail: {
            detail
        }
        .searchable(text: $workspace.query, placement: .toolbar, prompt: "全員のレポートを検索")
        .toolbar { toolbar }
        .sheet(isPresented: $isExporting) { ExportSheet(workspace: workspace) }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { choice in
            switch choice {
            case .success(let url): open(url)
            case .failure(let error): workspace.problem = "フォルダを選べませんでした。\(error.localizedDescription)"
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            guard let folder = urls.first(where: \.hasDirectoryPath) else { return false }
            open(folder)
            return true
        }
        .alert(
            "問題がありました", isPresented: hasProblem, presenting: workspace.problem
        ) { _ in
        } message: {
            Text($0)
        }
        .onAppear {
            if workspace.folder == nil, FileManager.default.fileExists(atPath: lastFolder) {
                open(URL(filePath: lastFolder, directoryHint: .isDirectory))
            }
        }
    }

    private var hasProblem: Binding<Bool> {
        Binding {
            workspace.problem != nil
        } set: { isShown in
            if !isShown { workspace.problem = nil }
        }
    }

    private func open(_ url: URL) {
        workspace.open(url)
        if let path = workspace.folder?.url.path, path != lastFolder { lastFolder = path }
    }

    private var welcome: some View {
        ContentUnavailableView {
            Label("レポートのフォルダを開く", systemImage: "folder")
        } description: {
            Text("PDFの入ったフォルダを選ぶか、ここへドラッグします。\nテーマごとに分ける場合は、中にフォルダを作ります。")
        } actions: {
            Button("フォルダを選ぶ…") { isChoosing = true }.buttonStyle(.borderedProminent)
        }
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        ToolbarItem {
            Button("書き出す", systemImage: "square.and.arrow.up") { isExporting = true }
                .help("赤ペンを入れたPDFを、学生ごとに書き出す")
                .disabled(workspace.reports.isEmpty)
        }
        ToolbarItem {
            Menu("選択", systemImage: "checklist") {
                Button("すべて選ぶ") { workspace.checked = Set(workspace.result.matches.map(\.id)) }
                Button("すべて外す") { workspace.checked = [] }
            }
            .disabled(
                !workspace.isSearching || workspace.shownFinding != nil || workspace.result.matches.isEmpty)
        }
    }

    @ViewBuilder private var detail: some View {
        if let place = workspace.selected, let report = workspace.report(place.report) {
            PageView(report: report, place: place, marks: workspace.marks(on: report))
        } else {
            ContentUnavailableView("レポートを選んでください", systemImage: "doc.text.magnifyingglass")
        }
    }
}
