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

    @Test func フォルダで絞り込む() async throws {
        try writeReports()
        let workspace = await open()
        #expect(workspace.groups == ["課題1", "課題2"])
        workspace.query = "センサー"
        workspace.scope = .group("課題2")
        await workspace.settle()
        #expect(workspace.result.matches.map(\.place.report) == ["課題2/b.pdf"])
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
        workspace.scope = .finding(finding.id)
        #expect(workspace.result.matches.count == 2)
        workspace.remove(finding.id)
        #expect(workspace.scope == .all)
        #expect(try ReportFolder(folder).notebook().findings.isEmpty)
    }
}
