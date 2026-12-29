import AppKit
import RevallCore
import RevallDocuments
import RevallVoice
import SwiftUI
import Testing

@testable import Revall

@MainActor @Suite final class AskingTests {
    private let folder = temporaryFolder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    /// 考察の長さと、書いている言葉が違う 4 人
    private func open() async throws -> Workspace {
        let reports = [
            ("a", ["1. 方法", "センサーを使う。", "2. 考察", "短い。"]),
            ("b", ["1. 方法", "センサーを使う。", "2. 考察", "この考察は、ほかの人よりも長く書いてある。"]),
            ("c", ["1. 方法", "目で見る。", "2. 考察", "これも、ほかの人よりも長く書いてある。"]),
            ("d", ["センサーを使う。"]),
        ]
        for (name, lines) in reports { try writePDF([lines], to: folder.appending(path: "\(name).pdf")) }
        let workspace = Workspace(
            readStudent: nil, cache: StudentCache(file: folder.appending(path: "cache/students.json")))
        workspace.open(folder)
        await workspace.settle()
        return workspace
    }

    private func reading(_ spoken: String) -> PhraseReading {
        PhraseReading(
            [
                ConditionDraft(kind: .shorter, quote: "考察が短くて", section: "考察"),
                ConditionDraft(kind: .includes, quote: "センサーって書いてる", word: "センサー"),
                ConditionDraft(kind: nil, quote: "字がきれいな"),
            ],
            matchesAny: false, spoken: spoken)
    }

    @Test func 話した内容を条件に直して絞り込む() async throws {
        let workspace = try await open()
        let (events, continuation) = AsyncThrowingStream<Dictation.Event, any Error>.makeStream()
        var hints: [String] = []
        let answer = reading("考察が短くてセンサーって書いてる字がきれいな人")
        let asking = Asking(
            listen: {
                hints = $0
                return Asking.Hearing(events: events, stop: { continuation.finish() })
            }, read: { _ in answer }, obstacle: { nil }, turn: ListeningTurn())
        asking.start(for: workspace)
        continuation.yield(.listening)
        continuation.yield(.heard("考察が短くて"))
        continuation.yield(.heard("考察が短くてセンサーって書いてる字がきれいな人"))
        asking.finish()
        await asking.settle()
        await workspace.settle()

        #expect(hints.contains("考察"))
        #expect(asking.phrase == "考察が短くてセンサーって書いてる字がきれいな人")
        #expect(asking.stage == .idle)
        #expect(asking.note?.contains("字がきれいな") == true)
        // 字数は言われていないので、目安が入る
        #expect(workspace.filter.conditions.map(\.isGuess) == [true, false])
        #expect(workspace.filter.conditions[0].letters == 10)
        #expect(workspace.filtered?.passing == ["a.pdf"])
        #expect(workspace.filtered?.undecided == ["d.pdf"])
        #expect(workspace.selection.title == "1人・1か所")
        let statuses = workspace.thumbStatuses
        #expect(statuses["a.pdf"]?.isDimmed == false)
        #expect(statuses["b.pdf"]?.isDimmed == true)

        workspace.apply("センサと書く")
        #expect(workspace.notebook.findings.first?.query == "考察が10文字未満・「センサー」を含む")
        workspace.filter = ReportFilter()
        await workspace.settle()
        #expect(workspace.filtered == nil)
        #expect(!workspace.isShowingMatches)
    }

    @Test func 箇所の無い条件でも山にまとめて順にたどれる() async throws {
        let workspace = try await open()
        workspace.filter = ReportFilter([Condition(kind: .longer, section: "考察", letters: 10)])
        await workspace.settle()
        #expect(workspace.matches.map(\.id) == ["b.pdf", "c.pdf"])
        workspace.openReport("b.pdf")
        workspace.step(workspace.opened[0].id, by: 1)
        #expect(workspace.opened.map(\.place.report) == ["c.pdf"])
        #expect(workspace.gather() == "考察が10文字以上")
        #expect(workspace.piles.first { $0.id == "考察が10文字以上" }?.reports.count == 2)

        // 検索すると、条件に合う人の中から探す
        workspace.query = "センサー"
        await workspace.settle()
        #expect(workspace.result.matches.map(\.place.report) == ["b.pdf"])
    }

    @Test func 言語モデルを使えなければ理由を示し条件は手で選べる() async throws {
        let workspace = try await open()
        let asking = Asking(
            read: { _ in throw CancellationError() }, obstacle: { "Apple Intelligenceがオフです。" })
        asking.phrase = "考察が短い人"
        asking.submit(for: workspace)
        await asking.settle()
        #expect(asking.note?.hasPrefix("Apple Intelligenceがオフです。") == true)
        #expect(workspace.filter.isEmpty)
        #expect(
            workspace.completed(ReportFilter([Condition(kind: .longer, isGuess: true)])).conditions[0].letters
                > 0)
    }

    @Test func 条件にできなければいまの絞り込みを変えない() async throws {
        let workspace = try await open()
        let filter = ReportFilter([Condition(kind: .includes, word: "目")])
        workspace.filter = filter
        let asking = Asking(
            read: { PhraseReading([ConditionDraft(kind: nil, quote: $0)], matchesAny: false, spoken: $0) },
            obstacle: { nil })
        asking.phrase = "よく書けている人"
        asking.submit(for: workspace)
        await asking.settle()
        #expect(workspace.filter == filter)
        #expect(asking.note?.hasPrefix("「よく書けている人」からは条件を作成できません。") == true)
    }

    @Test func 聞き取れない理由を示す() async throws {
        let workspace = try await open()
        let (events, continuation) = AsyncThrowingStream<Dictation.Event, any Error>.makeStream()
        continuation.finish(throwing: DictationError.denied)
        let asking = Asking(
            listen: { _ in Asking.Hearing(events: events, stop: {}) }, obstacle: { nil },
            turn: ListeningTurn())
        asking.start(for: workspace)
        await asking.settle()
        #expect(asking.stage == .idle)
        #expect(asking.note?.contains("システム設定") == true)
    }

    /// 止められるまで聞き続ける聞き取り
    private func endless(_ stopped: @escaping @Sendable () -> Void) -> Asking.Listen {
        { _ in
            let (events, continuation) = AsyncThrowingStream<Dictation.Event, any Error>.makeStream()
            continuation.yield(.listening)
            continuation.yield(.heard("考察が"))
            return Asking.Hearing(
                events: events,
                stop: {
                    stopped()
                    continuation.finish()
                })
        }
    }

    private func wait(for asking: Asking, toHear phrase: String) async {
        for _ in 0..<200 where asking.phrase != phrase { try? await Task.sleep(for: .milliseconds(10)) }
        #expect(asking.phrase == phrase)
    }

    @Test func 聞き取りは同時に1つのタブだけで行う() async throws {
        let workspace = try await open()
        let turn = ListeningTurn()
        await confirmation { stopped in
            let first = Asking(listen: endless { stopped() }, obstacle: { nil }, turn: turn)
            let second = Asking(listen: endless {}, obstacle: { nil }, turn: turn)
            first.start(for: workspace)
            await wait(for: first, toHear: "考察が")
            second.start(for: workspace)
            // 止められたほうは、ここまでの文字を残し、勝手に条件にしない
            #expect(first.stage == .idle)
            #expect(first.phrase == "考察が")
            #expect(first.note?.contains("別のタブまたはウィンドウ") == true)
            #expect(workspace.filter.isEmpty)
            await wait(for: second, toHear: "考察が")
            #expect(second.stage == .listening)
            second.cancel()

            // 聞き取っていなければ、順番が替わっても何も知らせない
            turn.take(first)
            #expect(second.note == nil)
        }
    }

    private func makeWindow() -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.tabbingIdentifier = "asking"
        return window
    }

    @Test func 別のタブに切り替えると聞き取りを止める() async throws {
        let workspace = try await open()
        let defaults = try #require(UserDefaults(suiteName: "Revall-\(UUID().uuidString)"))
        let desk = Desk(defaults: defaults)
        let (window, tab, apart) = (makeWindow(), makeWindow(), makeWindow())
        window.addTabbedWindow(tab, ordered: .above)
        await confirmation { stopped in
            let asking = Asking(listen: endless { stopped() }, obstacle: { nil }, turn: ListeningTurn())
            desk.place(WindowState(workspace, asking: asking), in: window)
            for other in [tab, apart] { desk.place(desk.state(for: nil), in: other) }
            asking.start(for: workspace)
            await wait(for: asking, toHear: "考察が")
            // 見えているままなら続ける
            desk.focus(window)
            desk.focus(apart)
            #expect(asking.stage == .listening)
            desk.focus(tab)
            #expect(asking.stage == .idle)
            #expect(asking.phrase == "考察が")
            #expect(asking.note?.contains("別のタブに切り替えた") == true)
        }
        for window in [window, tab, apart] { window.close() }
    }

    @Test func ウィンドウを閉じると聞き取りを止める() async throws {
        let workspace = try await open()
        let defaults = try #require(UserDefaults(suiteName: "Revall-\(UUID().uuidString)"))
        let window = makeWindow()
        await confirmation { stopped in
            let asking = Asking(listen: endless { stopped() }, obstacle: { nil }, turn: ListeningTurn())
            let desk = Desk(defaults: defaults)
            desk.place(WindowState(workspace, asking: asking), in: window)
            asking.start(for: workspace)
            await wait(for: asking, toHear: "考察が")
            desk.close(window)
            #expect(asking.stage == .idle)
        }
    }

    /// 画面の写しは人が見るまで分からないので、組み立てて描けることだけを確かめる
    @Test func 条件の帯を描ける() async throws {
        let workspace = try await open()
        workspace.filter = ReportFilter([
            Condition(kind: .shorter, section: "考察", letters: 10, isGuess: true),
            Condition(kind: .includes, word: "センサー"), Condition(kind: .lacksSection),
        ])
        await workspace.settle()
        _ = NSApplication.shared
        let bar = NSHostingView(
            rootView: FilterBar(workspace: workspace, asking: Asking(obstacle: { nil }), close: {}))
        bar.frame = CGRect(x: 0, y: 0, width: 900, height: 300)
        bar.layoutSubtreeIfNeeded()
        // 条件が 3 行と、上下の 2 行
        #expect(bar.fittingSize.height > 100)
        #expect(bar.fittingSize.width <= 900)
    }
}
