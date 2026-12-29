import AppKit
import Observation
import RevallDocuments

/// ウィンドウ 1 つの状態。メニューからも動かす
@MainActor @Observable
final class WindowState {
    let workspace: Workspace
    let asking: Asking
    /// フォルダを選んでいる
    var isChoosing = false
    /// 書き出しのシートを出している
    var isExporting = false
    /// 内容で分けるシートの範囲。`nil` なら出していない
    var sorting: SortScope?
    @ObservationIgnored fileprivate(set) weak var window: NSWindow?

    init(_ workspace: Workspace, asking: Asking = Asking()) {
        self.workspace = workspace
        self.asking = asking
    }
}

/// 開いているウィンドウの一覧。1 つのフォルダは、1 つのウィンドウだけで開く
@MainActor @Observable
final class Desk {
    private static let foldersKey = "openFolders"
    private static let framesKey = "windowFrames"

    private var windows: [WindowState] = []
    /// 前面のウィンドウ。メニューはこれに効かせる
    private(set) var front: WindowState?
    /// 次に起動したときに開き直すフォルダ
    @ObservationIgnored private var folders: [String]
    @ObservationIgnored private var hasReopened = false
    @ObservationIgnored private var isQuitting = false
    private let defaults: UserDefaults

    var workspaces: [Workspace] { windows.map(\.workspace) }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // 消したり、外付けのディスクごと外したりしたフォルダは開かない
        folders = (defaults.stringArray(forKey: Self.foldersKey) ?? [])
            .map { ReportFolder(URL(filePath: $0, directoryHint: .isDirectory)).url.path }
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    /// 前に終了したときに開いていたフォルダ。起動して最初に呼んだときだけ返す
    func foldersToReopen() -> [URL] {
        guard !hasReopened else { return [] }
        hasReopened = true
        return folders.map { URL(filePath: $0, directoryHint: .isDirectory) }
    }

    /// すでに開いているフォルダなら、そのウィンドウを前に出す。
    /// 2 つのウィンドウで開くと、片方で付けた指摘が、もう片方の保存で消えるため
    func show(_ url: URL) -> Bool {
        let path = ReportFolder(url).url.path
        guard let state = windows.first(where: { $0.workspace.folder?.url.path == path })
        else { return false }
        state.window?.makeKeyAndOrderFront(nil)
        return true
    }

    func open(_ url: URL, in state: WindowState) {
        if !windows.contains(where: { $0 === state }) { windows.append(state) }
        state.workspace.open(url)
        let path = ReportFolder(url).url.path
        if state.workspace.folder?.url.path != path {
            // 開けなかったフォルダは、次の起動で繰り返さない
            folders.removeAll { $0 == path }
        } else if !folders.contains(path) {
            folders.append(path)
        }
        remember()
        restoreFrame(of: state)
    }

    /// 画面が載ったウィンドウを覚える
    func place(_ state: WindowState, in window: NSWindow) {
        if !windows.contains(where: { $0 === state }) { windows.append(state) }
        state.window = window
        if window.isMainWindow { front = state }
        restoreFrame(of: state)
    }

    /// 前面のウィンドウが替わった
    func focus(_ window: NSWindow) { front = windows.first { $0.window === window } }

    /// 並べて使うウィンドウの位置と大きさを、フォルダごとに戻す
    private func restoreFrame(of state: WindowState) {
        guard let path = state.workspace.folder?.url.path, let frame = frames[path] else { return }
        state.window?.setFrame(from: frame)
    }

    private func rememberFrame(of state: WindowState) {
        guard let window = state.window, let path = state.workspace.folder?.url.path else { return }
        frames[path] = window.frameDescriptor
    }

    private var frames: [String: String] {
        get { defaults.dictionary(forKey: Self.framesKey) as? [String: String] ?? [:] }
        set { defaults.set(newValue, forKey: Self.framesKey) }
    }

    /// 終了するときもウィンドウは 1 つずつ閉じる。人が閉じたものと取り違えて、開き直すフォルダから外さない
    func quit() {
        isQuitting = true
        windows.forEach(rememberFrame)
    }

    /// 閉じたウィンドウの分を片付ける
    func close(_ window: NSWindow) {
        guard !isQuitting, let index = windows.firstIndex(where: { $0.window === window }) else { return }
        let state = windows.remove(at: index)
        rememberFrame(of: state)
        if front === state { front = nil }
        state.asking.cancel()
        state.workspace.close()
        folders.removeAll { $0 == state.workspace.folder?.url.path }
        // 最後のウィンドウを閉じると終了する。次に起動したときは、そのフォルダから続ける
        if !folders.isEmpty { remember() }
    }

    /// ウィンドウの題。科目が違っても「第1回」のような同じ名前は多いので、重なるときは上のフォルダも書く
    func title(of workspace: Workspace) -> String {
        guard let folder = workspace.folder?.url.pathComponents, let name = folder.last
        else { return "revall" }
        let others = workspaces.filter { $0 !== workspace }.compactMap(\.folder?.url.pathComponents)
            .filter { $0.last == name }
        guard !others.isEmpty else { return name }
        let parents = folder.dropLast().reversed()
        let telling = parents.enumerated().first { depth, parent in
            others.allSatisfy { $0.dropLast(depth + 1).last != parent }
        }
        return "\(name) — \(telling?.element ?? parents.first ?? "")"
    }

    private func remember() {
        guard folders != defaults.stringArray(forKey: Self.foldersKey) else { return }
        defaults.set(folders, forKey: Self.foldersKey)
    }
}
