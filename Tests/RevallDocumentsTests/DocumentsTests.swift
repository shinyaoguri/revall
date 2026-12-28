import Foundation
import PDFKit
import RevallCore
import Testing

@testable import RevallDocuments

@Suite final class DocumentsTests {
    private let folder = temporaryFolder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func PDFの文字から見つけた位置が紙面の文字に戻る() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([["1ページ目"], ["距離を測るセンサーを", "取り付けた。"]], to: url)
        let text = try ReportReader.read(url)
        let match = try #require(
            try ReportSearch.search("センサー", in: [SearchTarget(report: "a.pdf", pages: text.pages)]).matches.first)
        let document = try #require(PDFDocument(url: url))
        #expect(match.place.page == 1)
        #expect(document.page(at: 1)?.string.map { SearchableText($0).string } == text.pages[1].string)
    }

    @MainActor @Test func 赤ペンは下線と番号を足し元のファイルを変えない() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([["距離を測るセンサーを取り付けた。"]], to: url)
        let before = try Data(contentsOf: url)
        let text = try ReportReader.read(url)
        let place = try #require(
            try ReportSearch.search("センサー", in: [SearchTarget(report: "a.pdf", pages: text.pages)]).matches.first
        ).place
        let document = try #require(PDFDocument(url: url))
        #expect(RedPen.selection(of: place, in: document)?.string == "センサー")

        var notebook = Notebook()
        notebook.findings = [
            Finding(
                text: "表記", query: "センサー",
                targets: [FindingTarget(place: place, digest: text.digest, hit: "センサー")])
        ]
        let added = RedPen.mark(document, with: notebook.numbered(for: "a.pdf"))
        #expect(added.count == 2)
        #expect(added.last?.contents == "1")
        #expect(try Data(contentsOf: url) == before)
    }

    @Test func 中のフォルダをまとまりとして読む() throws {
        try writePDF([["a"]], to: folder.appending(path: "a.pdf"))
        try writePDF([["b"]], to: folder.appending(path: "課題2/b.PDF"))
        try Data().write(to: folder.appending(path: "メモ.txt"))
        let files = try ReportFolder(folder).files()
        #expect(Set(files.map(\.path)) == ["a.pdf", "課題2/b.PDF"])
        #expect(files.first { $0.path == "課題2/b.PDF" }?.group == "課題2")
    }

    @Test func PDFでないものと無いフォルダは失敗にする() throws {
        try writePDF([["a"]], to: folder.appending(path: "a.pdf"))
        let broken = folder.appending(path: "broken.pdf")
        try Data("PDFではない".utf8).write(to: broken)
        #expect(throws: ReportReadError.unreadable) { try ReportReader.read(broken) }
        #expect(throws: (any Error).self) {
            try ReportFolder(self.folder.appending(path: "無い")).files()
        }
    }

    @Test func 読めない指摘のファイルを空とみなさない() throws {
        try writePDF([["a"]], to: folder.appending(path: "a.pdf"))
        let reports = ReportFolder(folder)
        #expect(try reports.notebook() == Notebook())
        try Data(#"{"version": 99, "findings": []}"#.utf8)
            .write(to: folder.appending(path: ReportFolder.notebookName))
        #expect(throws: NotebookError.unreadable) { try reports.notebook() }
    }
}
