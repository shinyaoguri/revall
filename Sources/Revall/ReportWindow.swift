import AppKit
import RevallDocuments
import SwiftUI
import UniformTypeIdentifiers

/// 1 つのフォルダを開くウィンドウ。検索も、並べたレポートも、指摘も、ウィンドウごとに分ける
struct ReportWindow: View {
    static let id = "reports"

    /// 新しいウィンドウで開くフォルダ
    struct Request: Codable, Hashable {
        /// SwiftUI は、同じ値のウィンドウを使い回す。どのウィンドウで開くかは `Desk` が決めるので、毎回変える
        var id = UUID()
        let folder: URL
    }

    let desk: Desk
    let request: Request?
    @Environment(\.openWindow) private var openWindow
    @State private var state = WindowState(
        Workspace(readStudent: StudentReader.isAvailable ? StudentReader.student(firstPage:fileName:) : nil))

    var body: some View {
        MainView(
            workspace: state.workspace, isChoosing: $state.isChoosing, isExporting: $state.isExporting,
            sorting: $state.sorting, isChoosingPrevious: $state.isChoosingPrevious,
            title: desk.title(of: state.workspace)
        )
        .frame(minWidth: 900, minHeight: 500)
        .fileImporter(
            isPresented: $state.isChoosing, allowedContentTypes: [.folder], allowsMultipleSelection: true
        ) { choice in
            switch choice {
            case .success(let urls): urls.forEach(open)
            case .failure(let error):
                state.workspace.problem = "フォルダを選択できませんでした。\(error.localizedDescription)"
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter(\.hasDirectoryPath)
            folders.forEach(open)
            return !folders.isEmpty
        }
        .background(WindowReader { desk.place(state, in: $0) })
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) {
            if let window = $0.object as? NSWindow { desk.focus(window) }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
            if let window = $0.object as? NSWindow { desk.close(window) }
        }
        .onAppear {
            guard state.workspace.folder == nil else { return }
            if let request {
                desk.open(request.folder, in: state)
            } else {
                desk.foldersToReopen().forEach(open)
            }
        }
    }

    /// 空のウィンドウならここで、フォルダを開いていれば新しいウィンドウで開く
    private func open(_ url: URL) {
        if desk.show(url) { return }
        if state.workspace.folder == nil {
            desk.open(url, in: state)
        } else {
            openWindow(id: Self.id, value: Request(folder: url))
        }
    }
}

/// 画面が載っているウィンドウを知らせる
private struct WindowReader: NSViewRepresentable {
    let found: (NSWindow) -> Void

    final class Probe: NSView {
        var found: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let window { found?(window) }
        }
    }

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.found = found
        return probe
    }

    func updateNSView(_ probe: Probe, context: Context) {}
}
