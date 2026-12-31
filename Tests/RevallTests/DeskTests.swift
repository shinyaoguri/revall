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
        let window = makeWindow()
        let state = WindowState(workspace)
        desk.open(url, in: state)
        desk.place(state, in: window)
        await workspace.settle()
        await desk.settle()
        return (workspace, window)
    }

    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled, .resizable],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingIdentifier = "test"
        return window
    }

    /// SwiftUI の代わりに、求められたウィンドウを作って載せる
    private func connect(_ desk: Desk) -> Opener {
        let opener = Opener()
        desk.openWindow = { [unowned self] id in
            let window = makeWindow()
            opener.windows.append(window)
            // SwiftUI と同じく、少し後にできる
            Task { desk.place(desk.state(for: id), in: window) }
        }
        return opener
    }

    @MainActor private final class Opener {
        var windows: [NSWindow] = []
    }

    private func makeDesk() -> Desk {
        let cache = StudentCache(file: folder.appending(path: "cache/students.json"))
        return Desk(defaults: defaults) { Workspace(readStudent: nil, cache: cache) }
    }

    private func names(_ saved: [Desk.SavedWindow]) -> [[String]] {
        saved.map { $0.folders.map { URL(filePath: $0).lastPathComponent } }
    }

    private func wait() async throws { try await Task.sleep(for: .milliseconds(100)) }

    @Test func 前面でないウィンドウの書き出しも終わるまで更新を待たせる() async throws {
        let desk = Desk(defaults: defaults)
        let first = try await open("情報/第1回", on: desk).workspace
        let second = try await open("情報/第2回", on: desk)
        desk.focus(second.window)
        #expect(!desk.isExporting)

        first.export(first.exportTargets(in: nil, includingUnmarked: true), to: folder)
        #expect(desk.isExporting)
        await first.settle()
        #expect(!desk.isExporting)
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
                    workspace: workspace, asking: Asking(), isChoosing: .constant(false),
                    isExporting: .constant(false), sorting: .constant(nil),
                    isChoosingPrevious: .constant(false)))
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

    @Test func フォルダは新しいタブに開き空のタブがあれば使う() async throws {
        let urls = try ["第1回", "第2回", "第3回"].map { name in
            let url = folder.appending(path: name, directoryHint: .isDirectory)
            try writePDF([["本文"]], to: url.appending(path: "a.pdf"))
            return url
        }
        let desk = makeDesk()
        let opener = connect(desk)
        let first = desk.state(for: nil)
        let window = makeWindow()
        desk.place(first, in: window)
        desk.open(urls, from: first)
        try await wait()
        #expect(first.workspace.folder?.url.lastPathComponent == "第1回")
        #expect(opener.windows.count == 2)
        #expect(window.tabGroup?.windows == [window] + opener.windows)
        await desk.settle()
        #expect(names(desk.savedWindows()) == [["第1回", "第2回", "第3回"]])

        // 開いているフォルダでは増やさない
        desk.open([urls[1]], from: first)
        #expect(opener.windows.count == 2)

        // 新規タブは前面のタブの右、新規ウインドウは別のウインドウ
        desk.focus(window)
        desk.newTab()
        try await wait()
        #expect(window.tabGroup?.windows.map { $0 === opener.windows[2] } == [false, true, false, false])
        desk.newWindow()
        try await wait()
        #expect(window.tabGroup?.windows.contains(opener.windows[3]) == false)
        for window in [window] + opener.windows { window.close() }
    }

    @Test func タブのまとまりを次の起動で開き直す() async throws {
        let desk = Desk(defaults: defaults)
        #expect(desk.savedWindows().isEmpty)
        let first = try await open("第1回", on: desk).window
        let second = try await open("第2回", on: desk).window
        let third = try await open("第3回", on: desk).window
        // Dockに重なる位置だと、開くときにずらされる
        third.setFrame(CGRect(x: 80, y: 240, width: 360, height: 280), display: false)
        first.addTabbedWindow(second, ordered: .above)
        first.tabGroup?.selectedWindow = first
        desk.focus(third)
        desk.quit()
        for window in [first, second, third] { desk.close(window) }
        #expect(names(desk.savedWindows()) == [["第1回", "第2回"], ["第3回"]])
        #expect(desk.savedWindows().map { $0.front == $0.folders.first } == [true, true])

        let next = makeDesk()
        let opener = connect(next)
        let start = next.state(for: nil)
        let window = makeWindow()
        next.place(start, in: window)
        next.restore(in: start)
        next.restore(in: start)
        try await wait()
        #expect(opener.windows.count == 2)
        #expect(window.tabGroup?.windows == [window, opener.windows[0]])
        #expect(window.tabGroup?.selectedWindow === window)
        #expect(opener.windows[1].frame == third.frame)
        for window in [first, second, third, window] + opener.windows { window.close() }
    }

    @Test func 最後のウィンドウを閉じて終了したらその形から続ける() async throws {
        let desk = Desk(defaults: defaults)
        let windows = try await [open("第1回", on: desk).window, open("第2回", on: desk).window]
        windows[0].addTabbedWindow(windows[1], ordered: .above)
        let third = try await open("第3回", on: desk)
        desk.close(third.window)
        #expect(third.workspace.reports.isEmpty)
        await desk.settle()
        #expect(names(desk.savedWindows()) == [["第1回", "第2回"]])
        // まとめて閉じるときは、タブがまとまりから外れてから知らせが来る
        windows[0].tabGroup?.removeWindow(windows[1])
        for window in windows.reversed() { desk.close(window) }
        await desk.settle()
        #expect(names(desk.savedWindows()) == [["第1回", "第2回"]])

        try FileManager.default.removeItem(at: folder.appending(path: "第1回"))
        #expect(names(desk.savedWindows()) == [["第2回"]])
    }

    @Test func 開けないフォルダは次の起動で繰り返さない() async throws {
        let desk = Desk(defaults: defaults)
        _ = try await open("第1回", on: desk)
        let bad = folder.appending(path: "第2回")
        try writePDF([["本文"]], to: bad.appending(path: "a.pdf"))
        try Data("壊れている".utf8).write(to: bad.appending(path: ReportFolder.notebookName))
        let workspace = try await open("第2回", on: desk).workspace
        #expect(workspace.problem != nil)
        #expect(names(desk.savedWindows()) == [["第1回"]])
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
