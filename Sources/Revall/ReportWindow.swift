import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

/// 1 つのフォルダを開くタブ。検索も、並べたレポートも、指摘も、タブごとに分ける
struct ReportWindow: View {
    static let id = "reports"

    /// 動かす、大きさを変える、切り離す、まとめる。まとめると、ほかのタブが隠れる
    private static let changes = Publishers.MergeMany(
        [
            NSWindow.didMoveNotification, NSWindow.didResizeNotification,
            NSWindow.didBecomeMainNotification, NSWindow.didChangeOcclusionStateNotification,
        ].map { NotificationCenter.default.publisher(for: $0) })

    private let desk: Desk
    /// 起動したときにできるウィンドウは `nil`
    private let request: WindowState.ID?
    @Environment(\.openWindow) private var openWindow
    @State private var state: WindowState

    init(desk: Desk, request: WindowState.ID?) {
        self.desk = desk
        self.request = request
        _state = State(initialValue: desk.state(for: request))
    }

    var body: some View {
        MainView(
            workspace: state.workspace, asking: state.asking, isChoosing: $state.isChoosing,
            isExporting: $state.isExporting, sorting: $state.sorting,
            isChoosingPrevious: $state.isChoosingPrevious,
            title: desk.title(of: state.workspace)
        )
        .frame(minWidth: 900, minHeight: 500)
        .fileImporter(
            isPresented: $state.isChoosing, allowedContentTypes: [.folder], allowsMultipleSelection: true
        ) { choice in
            switch choice {
            case .success(let urls): desk.open(urls, from: state)
            case .failure(let error):
                state.workspace.problem = "フォルダを選択できませんでした。\(error.localizedDescription)"
            }
        }
        .dropDestination(for: URL.self) { urls, _ in
            let folders = urls.filter(\.hasDirectoryPath)
            desk.open(folders, from: state)
            return !folders.isEmpty
        }
        .background(WindowReader { desk.place(state, in: $0) })
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeMainNotification)) {
            if let window = $0.object as? NSWindow { desk.focus(window) }
        }
        .onReceive(Self.changes) { _ in desk.saveSoon() }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) {
            if let window = $0.object as? NSWindow { desk.close(window) }
        }
        .onAppear {
            desk.openWindow = { openWindow(id: Self.id, value: $0) }
            if request == nil { desk.restore(in: state) }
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
