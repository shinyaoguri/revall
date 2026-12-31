import Foundation
import RevallCore
import RevallDocuments
import Testing

@testable import Revall

@MainActor @Suite final class WorkspaceTests {
    private let folder = temporaryFolder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func open(readStudent: Workspace.ReadStudent? = nil) async -> Workspace {
        let cache = StudentCache(file: folder.appending(path: "cache/students.json"))
        let workspace = Workspace(readStudent: readStudent, cache: cache)
        workspace.open(folder)
        await workspace.settle()
        return workspace
    }

    private func writeReports() throws {
        try writePDF(
            [["K26001 青木 さくら", "距離を測るセンサーを使う。"], ["センサーの値を示す。"]],
            to: folder.appending(path: "課題1/a.pdf"))
        try writePDF(
            [["K26002 石田 蓮", "資料では「光センサー」と書く。"]], to: folder.appending(path: "課題2/b.pdf"))
    }

    @Test func 全員分を探して一度に指摘を付け開き直しても残る() async throws {
        try writeReports()
        let workspace = await open()
        workspace.query = "センサー"
        await workspace.settle()
        #expect(workspace.result.matches.count == 3)
        // かぎかっこの中は、最初から外れている
        #expect(workspace.selection.title == "1人・2か所")

        workspace.apply(" センサと書く ")
        #expect(workspace.problem == nil)
        #expect(workspace.checked.isEmpty)

        let reopened = await open()
        #expect(reopened.notebook.findings.map(\.text) == ["センサと書く"])
        let report = try #require(reopened.reports.first)
        #expect(reopened.marks(on: report).map(\.number) == [1, 1])
        reopened.query = "センサー"
        await reopened.settle()
        #expect(reopened.selection.isEmpty)
    }

    @Test func フォルダの山から始まり動かした先は開き直しても残る() async throws {
        try writeReports()
        try writePDF([["K26003 上田 美月"]], to: folder.appending(path: "c.pdf"))
        let workspace = await open()
        #expect(workspace.piles.map(\.name) == ["課題1", "課題2", "未分類"])

        #expect(workspace.move(["c.pdf"], to: "課題2") == "課題2")
        let added = try #require(workspace.move(["課題1/a.pdf"], to: nil))
        workspace.rename(added, to: "課題2")
        #expect(workspace.problem != nil)
        workspace.rename(added, to: " 光 ")

        let reopened = await open()
        // 空になったフォルダの山は、俯瞰に出さず、戻す先としてだけ残す
        #expect(reopened.piles.map(\.id) == ["課題2", "光"])
        #expect(reopened.piles.map { $0.reports.count } == [2, 1])
        let moved = try #require(reopened.report("課題1/a.pdf"))
        #expect(reopened.hiddenHome(of: moved) == "課題1")
        #expect(reopened.hiddenHome(of: try #require(reopened.report("課題2/b.pdf"))) == nil)
        reopened.removePile("光")
        #expect(reopened.piles.map { $0.reports.count } == [1, 2])
    }

    @Test func 学生ごとのフォルダは山にせず名前と番号を読む() async throws {
        let first = "k26001 青木　さくら_1000001_assignsubmission_file"
        let second = "k26002 石田　蓮_1000002_assignsubmission_file"
        for path in ["\(first)/report.pdf", "\(first)/図.pdf", "\(second)/report.pdf"] {
            try writePDF([["センサーを使う。"]], to: folder.appending(path: path))
        }
        // 名前はフォルダから分かるので、言語モデルには読ませない
        let workspace = await open { _, _ in
            Issue.record("読み取りは要らない")
            return nil
        }
        #expect(workspace.isUnsorted)
        #expect(workspace.piles.map(\.people) == [2])
        #expect(workspace.reports.map(\.title) == ["青木 さくら", "青木 さくら", "石田 蓮"])
        #expect(workspace.reports.last?.student?.number == "k26002")
        #expect(workspace.ownersOfMany.count == 1)
        workspace.query = "センサー"
        await workspace.settle()
        #expect(workspace.selection.title == "2人・3か所")

        workspace.move(["\(second)/report.pdf"], to: nil, naming: "光")
        #expect(workspace.piles.map(\.name) == ["光", "未分類"])
        #expect(!workspace.isUnsorted)
    }

    /// 距離と植物の 2 つのテーマが、1 つのフォルダに混ざっている
    private func writeMixedReports() throws {
        for index in 0..<10 {
            let lines =
                index.isMultiple(of: 2)
                ? ["超音波センサーで距離を測り、モーターを回す。", "超音波の反射が弱いと、距離の値が乱れた。"]
                : ["鉢の土の水分を調べ、ポンプで水やりをする。", "土の水分が減ると、植物の葉がしおれた。"]
            try writePDF([["K2600\(index)"] + lines], to: folder.appending(path: "課題/\(index).pdf"))
        }
        try writePDF([["祭りの歴史を図書館で調べた。"]], to: folder.appending(path: "課題/x.pdf"))
    }

    @Test func 内容で分けた案を山にして取り消せる() async throws {
        try writeMixedReports()
        let workspace = await open()
        let undo = UndoManager()
        workspace.undoManager = undo
        let grouping = try #require(await workspace.grouping())
        let option = grouping.options[grouping.recommended]
        #expect(option.piles.map(\.reports.count) == [5, 5])
        #expect(option.rest == ["課題/x.pdf"])

        workspace.adopt(option)
        let names = workspace.piles.map(\.name)
        #expect(names == option.piles.map(\.name) + ["未分類"])
        #expect(await open().piles.map(\.name) == names)

        undo.undo()
        #expect(workspace.piles.map(\.name) == ["課題"])
        undo.redo()
        #expect(workspace.piles.map(\.name) == names)

        // 分け直しても、前の案の山は残らない
        workspace.adopt(option)
        #expect(workspace.piles.map(\.name) == names)
    }

    @Test func 選んだ山だけを内容で分ける() async throws {
        try writeMixedReports()
        try writeReports()
        let workspace = await open()
        #expect(await workspace.grouping(in: "課題1") == nil)
        let grouping = try #require(await workspace.grouping(in: "課題"))
        let option = grouping.options[grouping.recommended]
        workspace.adopt(option, in: "課題")
        // どの山とも似ていない人は、元の山に残る
        #expect(workspace.piles.map(\.id) == ["課題", "課題1", "課題2"] + option.piles.map(\.name))
        #expect(workspace.piles.first?.reports.map(\.id) == ["課題/x.pdf"])
    }

    @Test func 対象の人を探した言葉の山にまとめる() async throws {
        try writeReports()
        let workspace = await open()
        workspace.query = "センサー"
        await workspace.settle()
        // 引用だけの人は、対象に入っていない
        #expect(workspace.gather() == "センサー")
        #expect(workspace.piles.last?.reports.map(\.id) == ["課題1/a.pdf"])

        workspace.setChecked(true, for: "課題2/b.pdf")
        #expect(workspace.exportTargets(in: "センサー", includingUnmarked: true).count == 1)
        #expect(workspace.selection.title == "2人・3か所")
    }

    @Test func 開くと入れ替わり加えると横に並ぶ() async throws {
        for index in 1...6 {
            try writePDF([["K2600\(index)", "2. 方法"]], to: folder.appending(path: "\(index).pdf"))
        }
        let workspace = await open()
        func shown() -> [String] { workspace.opened.map(\.place.report) }

        workspace.openReport("1.pdf")
        workspace.openReport("2.pdf")
        #expect(shown() == ["2.pdf"])
        workspace.openReport("3.pdf", adding: true)
        workspace.isAdding = true
        workspace.openReport("4.pdf")
        #expect(!workspace.isAdding)
        #expect(shown() == ["2.pdf", "3.pdf", "4.pdf"])

        // 並べているものを加えて選ぶと閉じる
        workspace.openReport("3.pdf", adding: true)
        #expect(shown() == ["2.pdf", "4.pdf"])
        // 並べているほかの人は飛ばす
        workspace.step(workspace.opened[0].id, by: 1)
        #expect(shown() == ["3.pdf", "4.pdf"])
        workspace.step(workspace.opened[0].id, by: 1)
        #expect(shown() == ["5.pdf", "4.pdf"])

        for name in ["1.pdf", "2.pdf", "6.pdf"] { workspace.openReport(name, adding: true) }
        #expect(shown() == ["5.pdf", "4.pdf", "1.pdf", "6.pdf"])
        workspace.closeAll()
        #expect(shown().isEmpty)
    }

    @Test func 並べたレポートを同じ見出しでそろえる() async throws {
        try writePDF([["1. 目的", "測る。"], ["2. 方法", "センサーを使う。"]], to: folder.appending(path: "a.pdf"))
        try writePDF([["1. 目的", "2. 方法", "見る。"]], to: folder.appending(path: "b.pdf"))
        try writePDF([["1. 目的", "感想"]], to: folder.appending(path: "c.pdf"))
        let workspace = await open()
        workspace.openReport("a.pdf")
        for name in ["b.pdf", "c.pdf"] { workspace.openReport(name, adding: true) }
        #expect(workspace.alignable == ["目的", "方法"])

        workspace.align(to: "方法")
        #expect(workspace.opened.map(\.place.page) == [1, 0, 0])
        #expect(workspace.lacksAligned("c.pdf"))
        #expect(!workspace.lacksAligned("b.pdf"))

        workspace.align(to: nil)
        workspace.query = "センサー"
        await workspace.settle()
        #expect(workspace.opened[0].place == workspace.result.matches.first?.place)
    }

    @Test func 検索していれば一致した人だけをたどる() async throws {
        for (name, text) in [("1", "センサー"), ("2", "なし"), ("3", "センサー")] {
            try writePDF([[text]], to: folder.appending(path: "\(name).pdf"))
        }
        let workspace = await open()
        workspace.query = "センサー"
        await workspace.settle()
        workspace.openReport("1.pdf")
        workspace.step(workspace.opened[0].id, by: 1)
        #expect(workspace.opened.map(\.place.report) == ["3.pdf"])
        let statuses = workspace.thumbStatuses
        #expect(statuses["2.pdf"]?.isDimmed == true)
        #expect(statuses["3.pdf"]?.order == 1)
    }

    @Test func 前回のフォルダと比べ未修正のコメントを引き継ぐ() async throws {
        let first = folder.appending(path: "第1回", directoryHint: .isDirectory)
        let second = folder.appending(path: "第1回 修正版", directoryHint: .isDirectory)
        func write(_ number: Int, _ text: String, to round: URL, id: Int) throws {
            let name = "k2600\(number) 学生\(number)_\(id + number)_assignsubmission_file"
            try writePDF([["1. 方法", text]], to: round.appending(path: "\(name)/report.pdf"))
        }
        for number in 1...4 { try write(number, "距離を測るセンサーを台車に付けた。", to: first, id: 1000) }
        try write(1, "距離を測るセンサを台車に付けた。", to: second, id: 2000)
        try write(2, "距離を測るセンサーを台車に付けた。", to: second, id: 2000)
        try write(3, "台車の前にセンサーがある。", to: second, id: 2000)

        let cache = StudentCache(file: folder.appending(path: "cache/students.json"))
        let old = Workspace(readStudent: nil, cache: cache)
        old.open(first)
        await old.settle()
        old.query = "センサー"
        await old.settle()
        old.apply("「センサー」は「センサ」と書く")

        let workspace = Workspace(readStudent: nil, cache: cache)
        workspace.open(second)
        await workspace.settle()
        workspace.compare(with: second)
        #expect(workspace.problem != nil)
        workspace.problem = nil
        workspace.compare(with: first)
        await workspace.settle()
        let comparison = try #require(workspace.comparison)
        #expect(comparison.items.map(workspace.state(of:)) == [.fixed, .remaining, .needsCheck])
        #expect(comparison.missing.count == 1)
        #expect(Set(workspace.reviewStates.values) == [.fixed, .remaining, .needsCheck])

        workspace.decide(.remaining, for: [comparison.items[2]])
        #expect(workspace.carriable.count == 2)
        workspace.carryRemaining()
        #expect(workspace.carriable.isEmpty)
        #expect(workspace.exportTargets(includingUnmarked: false).count == 2)

        // 結びつきと決めた結果は、開き直しても残る
        let reopened = Workspace(readStudent: nil, cache: cache)
        reopened.open(second)
        await reopened.settle()
        let items = try #require(reopened.comparison?.items)
        #expect(items.map(reopened.state(of:)) == [.fixed, .remaining, .remaining])
        reopened.decide(.fixed, for: [items[1]])
        #expect(reopened.exportTargets(includingUnmarked: false).map(\.id) == [items[2].report])
        reopened.stopComparing()
        #expect(reopened.previous == nil)
        #expect(reopened.comparison == nil)
        // 選び直せば、決めた結果も戻る
        reopened.compare(with: first)
        await reopened.settle()
        #expect(reopened.comparison?.items.map(reopened.state(of:)) == [.fixed, .fixed, .remaining])
        // 前回のフォルダは変えない
        #expect(try ReportFolder(first).notebook() == old.notebook)
    }

    @Test func 差し替わったレポートの指摘は位置を示さず数で知らせる() async throws {
        try writeReports()
        let workspace = await open()
        workspace.query = "センサー"
        await workspace.settle()
        workspace.apply("直す")
        try writePDF([["書き直した本文"]], to: folder.appending(path: "課題1/a.pdf"))

        let reopened = await open()
        #expect(reopened.lostTargets == 2)
        #expect(reopened.marks(on: try #require(reopened.reports.first)).isEmpty)
    }

    @Test func 読めないPDFを知らせてほかは続ける() async throws {
        try writeReports()
        try Data("壊れている".utf8).write(to: folder.appending(path: "課題1/c.pdf"))
        try writePDF([[]], to: folder.appending(path: "課題1/d.pdf"))
        let workspace = await open()
        #expect(workspace.unread.map(\.path) == ["課題1/c.pdf", "課題1/d.pdf"])
        #expect(workspace.reports.count == 3)
    }

    @Test func 一部のページだけ読めないレポートを知らせる() async throws {
        try writePDF(
            [.text(["センサーを使う。"]), .scan(["手書きの考察"]), .scan([])], to: folder.appending(path: "a.pdf"))
        try writePDF([.text(["センサーの値。"]), .text([]), .scan([])], to: folder.appending(path: "b.pdf"))
        try writePDF([.scan(["すべて手書き"])], to: folder.appending(path: "c.pdf"))
        let workspace = await open()
        // 白紙しか無い b と、全体を読めない c は、ここに入れない
        #expect(workspace.partlyUnread.map(\.id) == ["a.pdf"])
        #expect(workspace.partlyUnread.map(\.text.unreadablePages) == [[1]])
        #expect(workspace.unread.map(\.path) == ["c.pdf"])
    }

    @Test func 学生名を読み取り1人分の失敗では止まらない() async throws {
        try writeReports()
        let workspace = await open { first, file in
            if file == "a.pdf" { throw CancellationError() }
            return Student(name: "石田 蓮", number: "K26002", foundIn: first)
        }
        #expect(workspace.namesLeft == 0)
        #expect(workspace.reports.map(\.title) == ["a.pdf", "石田 蓮"])
    }

    @Test func 指摘のあるレポートを書き出し番号を固定する() async throws {
        try writeReports()
        let workspace = await open()
        workspace.query = "センサー"
        await workspace.settle()
        workspace.apply("直す")
        #expect(workspace.exportTargets(includingUnmarked: false).map(\.id) == ["課題1/a.pdf"])
        #expect(workspace.exportTargets(includingUnmarked: true).count == 2)

        let output = temporaryFolder()
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: output) }
        workspace.export(workspace.exportTargets(includingUnmarked: true), to: output)
        await workspace.settle()
        let outcome = try #require(workspace.exported)
        #expect(outcome.written == 2)
        #expect(outcome.failures.isEmpty)
        let paths = try ReportFolder(outcome.folder).files().map(\.path)
        #expect(paths == ["課題1/a.pdf", "課題2/b.pdf"])
        // 指摘が無いレポートは、提出されたものと同じ
        #expect(
            try Data(contentsOf: outcome.folder.appending(path: "課題2/b.pdf"))
                == Data(contentsOf: folder.appending(path: "課題2/b.pdf")))

        var notebook = try ReportFolder(folder).notebook()
        notebook.findings.append(
            Finding(text: "次", query: "", targets: notebook.findings[0].targets))
        notebook.findings.remove(at: 0)
        #expect(notebook.items(for: "課題1/a.pdf").map(\.number) == [2])
    }

    @Test func レポートのフォルダの中へは書き出さない() async throws {
        try writeReports()
        let workspace = await open()
        workspace.export(workspace.reports, to: folder)
        #expect(workspace.problem != nil)
        #expect(workspace.exporting == nil)
    }

    @Test func 指摘を取り消す() async throws {
        try writeReports()
        let workspace = await open()
        workspace.query = "センサー"
        await workspace.settle()
        workspace.apply("直す")
        let finding = try #require(workspace.notebook.findings.first)
        workspace.shownFindingID = finding.id
        #expect(workspace.result.matches.count == 2)
        workspace.remove(finding.id)
        #expect(workspace.shownFinding == nil)
        #expect(try ReportFolder(folder).notebook().findings.isEmpty)
    }
}
