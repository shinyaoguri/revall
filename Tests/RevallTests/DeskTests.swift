import AppKit
import RevallCore
import RevallDocuments
import SwiftUI
import Testing

@testable import Revall

@MainActor @Suite final class DeskTests {
    private let folder = temporaryFolder()
    private let suite = "Revall-\(UUID().uuidString)"
    private let defaults: UserDefaults

    init() throws { defaults = try #require(UserDefaults(suiteName: suite)) }

    deinit {
        try? FileManager.default.removeItem(at: folder)
        UserDefaults.standard.removePersistentDomain(forName: suite)
    }

    /// ウィンドウを 1 つ増やして、課題のフォルダを開く
    private func open(
        _ path: String, on desk: Desk, readStudent: Workspace.ReadStudent? = nil
    ) async throws -> (workspace: Workspace, window: NSWindow) {
        let url = folder.appending(path: path, directoryHint: .isDirectory)
        try writePDF([["\(path) センサーを使う。"]], to: url.appending(path: "a.pdf"))
        let cache = StudentCache(file: folder.appending(path: "cache/students.json"))
        let workspace = Workspace(readStudent: readStudent, cache: cache)
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let state = WindowState(workspace)
        desk.open(url, in: state)
        desk.place(state, in: window)
        await workspace.settle()
        return (workspace, window)
    }

    @Test func 別の課題を並行して開き検索と指摘が混ざらない() async throws {
        let desk = Desk(defaults: defaults)
        let first = try await open("情報/第1回", on: desk).workspace
        let second = try await open("情報/第2回", on: desk).workspace
        first.query = "センサー"
        await first.settle()
        first.apply("センサと書く")

        #expect(second.query.isEmpty)
        #expect(second.notebook.findings.isEmpty)
        #expect(try ReportFolder(folder.appending(path: "情報/第1回")).notebook().findings.count == 1)
        #expect(try ReportFolder(folder.appending(path: "情報/第2回")).notebook().findings.isEmpty)
    }

    @Test func 山の変更の取り消しは別のウィンドウに効かない() async throws {
        let desk = Desk(defaults: defaults)
        let first = try await open("第1回", on: desk)
        let second = try await open("第2回", on: desk)
        for (workspace, window) in [first, second] {
            window.contentView = NSHostingView(
                rootView: MainView(
                    workspace: workspace, isChoosing: .constant(false), isExporting: .constant(false),
                    sorting: .constant(nil), isChoosingPrevious: .constant(false)))
            window.contentView?.layoutSubtreeIfNeeded()
        }
        try await Task.sleep(for: .milliseconds(200))
        // 画面から受け取った取り消しは、それぞれのウィンドウのもの
        let undo = try #require(first.workspace.undoManager)
        #expect(undo === first.window.undoManager)
        #expect(second.workspace.undoManager === second.window.undoManager)
        #expect(undo !== second.workspace.undoManager)

        first.workspace.move(["a.pdf"], to: nil, naming: "光")
        second.workspace.move(["a.pdf"], to: nil, naming: "音")
        undo.undo()
        #expect(first.workspace.piles.map(\.name) == ["未分類"])
        #expect(second.workspace.piles.map(\.name) == ["音"])
        // 片方で戻しきっても、もう片方の変更には及ばない
        #expect(!undo.canUndo)
        for window in [first.window, second.window] { window.contentView = nil }
    }

    @Test func 開いているフォルダはもう一度開かない() async throws {
        let desk = Desk(defaults: defaults)
        let window = try await open("第1回", on: desk).window
        #expect(desk.show(folder.appending(path: "第1回")))
        #expect(desk.show(folder.appending(path: "第1回/../第1回/", directoryHint: .isDirectory)))
        #expect(!desk.show(folder.appending(path: "第2回")))

        desk.close(window)
        #expect(!desk.show(folder.appending(path: "第1回")))
    }

    @Test func メニューは前面のウィンドウに効く() async throws {
        let desk = Desk(defaults: defaults)
        let first = try await open("第1回", on: desk)
        let second = try await open("第2回", on: desk)
        desk.focus(first.window)
        #expect(desk.front?.workspace === first.workspace)
        desk.focus(second.window)
        #expect(desk.front?.workspace === second.workspace)
        // 部品の見本のような、課題ではないウィンドウ
        desk.focus(NSWindow())
        #expect(desk.front == nil)

        desk.focus(first.window)
        desk.close(first.window)
        #expect(desk.front == nil)
    }

    @Test func 終了したときに開いていたフォルダを次に開く() async throws {
        func names() -> [String] { Desk(defaults: defaults).foldersToReopen().map(\.lastPathComponent) }
        let desk = Desk(defaults: defaults)
        #expect(desk.foldersToReopen().isEmpty)
        let first = try await open("第1回", on: desk)
        let second = try await open("第2回", on: desk)
        let third = try await open("第3回", on: desk)
        #expect(names() == ["第1回", "第2回", "第3回"])

        desk.close(first.window)
        #expect(first.workspace.reports.isEmpty)
        #expect(names() == ["第2回", "第3回"])
        try FileManager.default.removeItem(at: folder.appending(path: "第2回"))
        #expect(names() == ["第3回"])

        // 終了するときに閉じるウィンドウは、開いていたものとして残す
        let quitting = Desk(defaults: defaults)
        let fourth = try await open("第4回", on: quitting)
        quitting.quit()
        quitting.close(fourth.window)
        #expect(names() == ["第3回", "第4回"])

        // 最後に閉じたフォルダから続ける
        desk.close(second.window)
        desk.close(third.window)
        #expect(names() == ["第3回"])
    }

    @Test func ウィンドウの位置と大きさをフォルダごとに戻す() async throws {
        let desk = Desk(defaults: defaults)
        let first = try await open("第1回", on: desk).window
        let second = try await open("第2回", on: desk).window
        // Dockに重なる位置だと、開くときにずらされる
        first.setFrame(CGRect(x: 40, y: 200, width: 320, height: 240), display: false)
        second.setFrame(CGRect(x: 80, y: 240, width: 360, height: 280), display: false)
        desk.close(first)
        desk.quit()

        let next = Desk(defaults: defaults)
        #expect(try await open("第1回", on: next).window.frame == first.frame)
        #expect(try await open("第2回", on: next).window.frame == second.frame)
    }

    @Test func 開けないフォルダは次の起動で繰り返さない() async throws {
        let bad = folder.appending(path: "第1回")
        try writePDF([["本文"]], to: bad.appending(path: "a.pdf"))
        try Data("壊れている".utf8).write(to: bad.appending(path: ReportFolder.notebookName))
        defaults.set([bad.path], forKey: "openFolders")
        let desk = Desk(defaults: defaults)
        #expect(desk.foldersToReopen().count == 1)
        #expect(desk.foldersToReopen().isEmpty)

        let workspace = try await open("第1回", on: desk).workspace
        #expect(workspace.problem != nil)
        #expect(Desk(defaults: defaults).foldersToReopen().isEmpty)
    }

    @Test func 同じ名前のフォルダは題で見分ける() async throws {
        let desk = Desk(defaults: defaults)
        let first = try await open("情報/第1回", on: desk)
        #expect(desk.title(of: first.workspace) == "第1回")
        let second = try await open("電子/第1回", on: desk).workspace
        #expect(desk.title(of: first.workspace) == "第1回 — 情報")
        #expect(desk.title(of: second) == "第1回 — 電子")
        // すぐ上のフォルダも同じなら、違うところまでたどる
        let third = try await open("2025/電子/第1回", on: desk).workspace
        #expect(desk.title(of: third) == "第1回 — 2025")

        desk.close(first.window)
        let other = try await open("第2回", on: desk).workspace
        #expect(desk.title(of: other) == "第2回")
    }

    @Test func ほかのウィンドウが読んだ学生名の控えを消さない() async throws {
        let desk = Desk(defaults: defaults)
        let started = AsyncStream<Void>.makeStream()
        let resumed = AsyncStream<Void>.makeStream()
        async let slow = open("第1回", on: desk) { first, _ in
            started.continuation.yield()
            for await _ in resumed.stream { break }
            return Student(name: "第1回", number: "", foundIn: first)
        }
        // 控えを読んだ後に、もう 1 つのウィンドウが先に書く
        for await _ in started.stream { break }
        _ = try await open("第2回", on: desk) { first, _ in Student(name: "第2回", number: "", foundIn: first) }
        resumed.continuation.yield()
        _ = try await slow
        let names = StudentCache(file: folder.appending(path: "cache/students.json")).load().values
        #expect(Set(names.compactMap { $0?.name }) == ["第1回", "第2回"])
    }
}
