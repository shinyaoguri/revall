import AppKit
import Observation
import RevallDocuments

/// タブ 1 つの状態。Mac の標準のタブは、1 つずつが `NSWindow` になる。メニューからも動かす
@MainActor @Observable
final class WindowState: Identifiable {
    let id = UUID()
    let workspace: Workspace
    let asking: Asking
    /// フォルダを選んでいる
    var isChoosing = false
    /// 書き出しのシートを出している
    var isExporting = false
    /// 比べる前回のフォルダを選んでいる
    var isChoosingPrevious = false
    /// 内容で分けるシートの範囲。`nil` なら出していない
    var sorting: SortScope?
    @ObservationIgnored fileprivate(set) weak var window: NSWindow?
    /// ウィンドウができたら、右隣のタブに入る相手
    @ObservationIgnored fileprivate var neighbor: WindowState?
    /// ウィンドウができたら戻す、位置と大きさ
    @ObservationIgnored fileprivate var frame: String?

    init(_ workspace: Workspace, asking: Asking = Asking()) {
        self.workspace = workspace
        self.asking = asking
    }
}

/// 開いているタブの一覧。1 つのフォルダは、1 つのタブだけで開く
@MainActor @Observable
final class Desk {
    /// 次に起動したときに開き直すウィンドウ
    struct SavedWindow: Equatable {
        /// 左のタブから順
        var folders: [String]
        /// 前に出ていたタブ
        var front: String?
        var frame: String?
    }

    private static let savedKey = "openWindows"

    private var windows: [WindowState] = []
    /// 前面のタブ。メニューはこれに効かせる
    private(set) var front: WindowState?
    /// ウィンドウを作る。SwiftUI の画面から受け取る
    @ObservationIgnored var openWindow: ((WindowState.ID) -> Void)?
    /// 開き直している途中で、最後に前へ出すタブ
    @ObservationIgnored private var restoring: [WindowState]?
    @ObservationIgnored private var hasRestored = false
    @ObservationIgnored private var isQuitting = false
    @ObservationIgnored private var saving: Task<Void, Never>?
    private let defaults: UserDefaults
    private let makeWorkspace: @MainActor () -> Workspace

    var workspaces: [Workspace] { windows.map(\.workspace) }
    /// どれかのタブで書き出している。更新での再起動は、終わるまで待たせる
    var isExporting: Bool { workspaces.contains { $0.exporting != nil } }

    init(
        defaults: UserDefaults = .standard,
        makeWorkspace: @escaping @MainActor () -> Workspace = {
            Workspace(
                readStudent: StudentReader.isAvailable ? StudentReader.student(firstPage:fileName:) : nil)
        }
    ) {
        self.defaults = defaults
        self.makeWorkspace = makeWorkspace
    }

    // MARK: - 開く

    /// ウィンドウに載せる状態。`Desk` が作ったウィンドウでなければ、新しく作る
    func state(for id: WindowState.ID?) -> WindowState {
        windows.first { $0.id == id } ?? WindowState(makeWorkspace())
    }

    func newWindow() { add(after: nil) }

    /// Finder と同じく、前面のタブの右に加える
    func newTab() { add(after: front) }

    @discardableResult
    private func add(after neighbor: WindowState?) -> WindowState {
        let state = WindowState(makeWorkspace())
        state.neighbor = neighbor
        windows.append(state)
        openWindow?(state.id)
        return state
    }

    /// フォルダを開く。まだ選んでいないタブならそこで、そうでなければ右に新しいタブを加える
    func open(_ urls: [URL], from state: WindowState) {
        var state = state
        for url in urls where !show(url) {
            if state.workspace.folder != nil || state.workspace.problem != nil { state = add(after: state) }
            open(url, in: state)
        }
    }

    func open(_ url: URL, in state: WindowState) {
        if !windows.contains(where: { $0 === state }) { windows.append(state) }
        state.workspace.open(url)
        saveSoon()
    }

    /// すでに開いているフォルダなら、そのタブを前に出す。
    /// 2 つのタブで開くと、片方で付けた指摘が、もう片方の保存で消えるため
    func show(_ url: URL) -> Bool {
        let path = ReportFolder(url).url.path
        guard let state = windows.first(where: { $0.workspace.folder?.url.path == path })
        else { return false }
        state.window?.makeKeyAndOrderFront(nil)
        return true
    }

    // MARK: - ウィンドウの動き

    /// 画面が載ったウィンドウを覚える
    func place(_ state: WindowState, in window: NSWindow) {
        if !windows.contains(where: { $0 === state }) {
            // タブバーの「＋」では、`newTab()` を通らず SwiftUI がウィンドウを作る
            if hasRestored { state.neighbor = front }
            windows.append(state)
        }
        state.window = window
        if window.isMainWindow { front = state }
        restoreFrame(of: state)
        // 相手のウィンドウが、後からできることもある
        for joining in windows { join(joining) }
        saveSoon()
        finishRestoring()
    }

    private func join(_ state: WindowState) {
        guard let window = state.window, let neighbor = state.neighbor?.window else { return }
        state.neighbor = nil
        // Mac の設定によっては、すでに同じウィンドウのタブになっている
        if let tabs = window.tabGroup?.windows, tabs.contains(neighbor) { return }
        neighbor.addTabbedWindow(window, ordered: .above)
    }

    private func restoreFrame(of state: WindowState) {
        guard let window = state.window, let frame = state.frame else { return }
        state.frame = nil
        window.setFrame(from: frame)
    }

    /// 前面のウィンドウかタブが替わった
    func focus(_ window: NSWindow) {
        front = windows.first { $0.window === window }
        // 隠れたタブで、気付かないまま聞き取りを続けない
        let tabs = window.tabGroup?.windows ?? []
        for state in windows where state !== front && tabs.contains(where: { $0 === state.window }) {
            state.asking.interrupt("別のタブに切り替えたため、音声入力を停止しました。")
        }
    }

    /// 閉じたタブの分を片付ける
    func close(_ window: NSWindow) {
        // 終了するときも 1 つずつ閉じる。人が閉じたものと取り違えない
        guard !isQuitting, let index = windows.firstIndex(where: { $0.window === window }) else { return }
        let state = windows.remove(at: index)
        if front === state { front = nil }
        state.asking.cancel()
        state.workspace.close()
        saveSoon()
    }

    // MARK: - 次の起動で開き直す

    /// 前に終了したときのウィンドウとタブを開き直す。起動して最初に呼んだときだけ動く
    /// - Parameter first: 起動したときにできる、空のウィンドウ
    func restore(in first: WindowState) {
        guard !hasRestored else { return }
        hasRestored = true
        var isFirst = true
        restoring = []
        for saved in savedWindows() {
            var tabs: [WindowState] = []
            for path in saved.folders {
                let state = isFirst ? first : add(after: tabs.last)
                isFirst = false
                if tabs.isEmpty { state.frame = saved.frame }
                open(URL(filePath: path, directoryHint: .isDirectory), in: state)
                restoreFrame(of: state)
                tabs.append(state)
                if path == saved.front { restoring?.append(state) }
            }
        }
        finishRestoring()
    }

    /// 新しいウィンドウはできるたびに前へ出るので、そろってから、前に出ていたタブへ戻す
    private func finishRestoring() {
        guard restoring != nil, windows.allSatisfy({ $0.window != nil }) else { return }
        Task {
            for state in restoring ?? [] { state.window?.makeKeyAndOrderFront(nil) }
            restoring = nil
            saveSoon()
        }
    }

    /// 終了する前に覚える
    func quit() {
        isQuitting = true
        save()
    }

    /// 開いたタブがウィンドウに入り、まとめて閉じるタブがすべて閉じてから覚える。
    /// ウィンドウを動かす間など、続けて呼ばれても 1 回で済ませる
    func saveSoon() {
        guard saving == nil else { return }
        saving = Task {
            try? await Task.sleep(for: .milliseconds(300))
            if !isQuitting { save() }
            saving = nil
        }
    }

    /// 覚え終わるまで待つ (テスト用)
    func settle() async { await saving?.value }

    private func save() {
        // 開き直している途中の、そろっていない形を覚えない
        guard restoring == nil else { return }
        let saved = openWindows()
        // 最後のウィンドウを閉じると終了する。次に起動したときは、閉じる前の形から続ける。
        // 閉じ始めたタブはもうまとまりから外れているので、閉じるときに調べても遅い
        guard !saved.isEmpty else { return }
        defaults.set(
            saved.map { window in
                var values: [String: Any] = ["folders": window.folders]
                values["front"] = window.front
                values["frame"] = window.frame
                return values
            }, forKey: Self.savedKey)
    }

    func savedWindows() -> [SavedWindow] {
        let saved = defaults.array(forKey: Self.savedKey) as? [[String: Any]] ?? []
        return saved.compactMap { values in
            // 消したり、外付けのディスクごと外したりしたフォルダは開かない
            let folders = (values["folders"] as? [String] ?? [])
                .filter { FileManager.default.fileExists(atPath: $0) }
            guard !folders.isEmpty else { return nil }
            return SavedWindow(
                folders: folders, front: values["front"] as? String, frame: values["frame"] as? String)
        }
    }

    /// いま開いているウィンドウ。前面のものを最後に置く
    private func openWindows() -> [SavedWindow] {
        var groups: [[WindowState]] = []
        for state in windows where !groups.joined().contains(where: { $0 === state }) {
            let tabs = state.window?.tabGroup?.windows ?? []
            let members = tabs.compactMap { tab in windows.first { $0.window === tab } }
            groups.append(members.isEmpty ? [state] : members)
        }
        if let index = groups.firstIndex(where: { $0.contains { $0 === front } }) {
            groups.append(groups.remove(at: index))
        }
        return groups.compactMap { tabs in
            let folders = tabs.compactMap(\.workspace.folder?.url.path)
            guard !folders.isEmpty else { return nil }
            let selected = tabs.first { state in
                state.window.map { $0 === $0.tabGroup?.selectedWindow } ?? false
            }
            return SavedWindow(
                folders: folders, front: (selected ?? tabs.first)?.workspace.folder?.url.path,
                // 隠れているタブは、前の大きさのままのことがある
                frame: (selected ?? tabs.first)?.window?.frameDescriptor)
        }
    }

    // MARK: - 題

    /// タブの題。科目が違っても「第1回」のような同じ名前は多いので、重なるときは上のフォルダも書く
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
}
