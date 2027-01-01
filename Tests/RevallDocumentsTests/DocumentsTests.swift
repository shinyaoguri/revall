import AppKit
import Foundation
import PDFKit
import RevallCore
import Testing

@testable import RevallDocuments

@Suite final class DocumentsTests {
    private let folder = temporaryFolder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    private func firstPlace(of query: String, in text: ReportText) throws -> Place {
        let target = SearchTarget(report: "a.pdf", pages: text.pages)
        return try #require(try ReportSearch.search(query, in: [target]).matches.first).place
    }

    @Test func 文字から見つけた位置が紙面の文字に戻る() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([["1ページ目"], ["距離を測るセンサーを", "取り付けた。"]], to: url)
        let text = try ReportReader.read(url)
        let place = try firstPlace(of: "センサー", in: text)
        let document = try #require(PDFDocument(url: url))
        #expect(place.page == 1)
        let range = NSRange(location: place.location, length: place.length)
        #expect(document.page(at: 1)?.selection(for: range)?.string == "センサー")
    }

    @Test func 赤ペンは下線と番号を足し元のファイルを変えない() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([["距離を測るセンサーを取り付けた。"]], to: url)
        let before = try Data(contentsOf: url)
        let text = try ReportReader.read(url)
        let place = try firstPlace(of: "センサー", in: text)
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

    /// 赤ペンの色に近い点の数
    private func redPixels(in page: PDFPage) throws -> Int {
        let image = page.thumbnail(of: CGSize(width: 595, height: 842), for: .mediaBox)
        let tiff = try #require(image.tiffRepresentation)
        let bitmap = try #require(NSBitmapImageRep(data: tiff))
        var count = 0
        for x in 0..<bitmap.pixelsWide {
            for y in 0..<bitmap.pixelsHigh {
                guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                if color.redComponent > 0.7, color.greenComponent < 0.35, color.blueComponent < 0.45 {
                    count += 1
                }
            }
        }
        return count
    }

    @Test func 返却するPDFに赤ペンと指摘の一覧が入る() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([["距離を測るセンサーを取り付けた。"], ["2ページ目"]], to: url)
        let original = try Data(contentsOf: url)
        let text = try ReportReader.read(url)
        let target = FindingTarget(
            place: try firstPlace(of: "センサー", in: text), digest: text.digest, hit: "センサー")
        // 一覧が 1 ページに収まらない数にする
        let items = (1...60).map { ReturnItem(number: $0, text: "指摘その\($0)", targets: [target]) }
        let destination = folder.appending(path: "返却/課題1/a.pdf")
        try ReturnWriter.write(
            ReturnJob(
                report: "課題1/a.pdf", source: url, digest: text.digest, destination: destination,
                heading: "K26001　青木 さくら", items: items))

        #expect(try Data(contentsOf: url) == original)
        let document = try #require(PDFDocument(url: destination))
        #expect(document.pageCount > 3)
        let first = try #require(document.page(at: 0))
        #expect(first.annotations.isEmpty)
        #expect(SearchableText(first.string ?? "").ranges(of: SearchableText("センサー")).count == 1)
        #expect(try redPixels(in: first) > 100)
        #expect(try redPixels(in: try #require(document.page(at: 1))) == 0)
        #expect(try redPixels(in: try #require(document.page(at: 2))) > 0)
        let list = (2..<document.pageCount).compactMap { document.page(at: $0)?.string }.joined()
        let words = SearchableText(list)
        #expect(!words.ranges(of: SearchableText("青木 さくら")).isEmpty, "\(list.prefix(40).debugDescription)")
        #expect(!words.ranges(of: SearchableText("指摘その60")).isEmpty)
    }

    @Test func 読み込んだ後に変わったPDFには書き込まない() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([["本文"]], to: url)
        let destination = folder.appending(path: "out/a.pdf")
        let job = ReturnJob(
            report: "a.pdf", source: url, digest: "違う", destination: destination, heading: "", items: [])
        #expect(throws: ReportReadError.changed) { try ReturnWriter.write(job) }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func 同じ所の番号は重ならず紙面からはみ出さない() {
        let page = CGRect(x: 0, y: 0, width: 200, height: 200)
        let text = CGRect(x: 150, y: 100, width: 45, height: 12)
        var boxes: [CGRect] = []
        for number in 1...8 {
            let box = RedPen.box(for: number, after: text, in: page, avoiding: boxes)
            #expect(!boxes.contains { $0.intersects(box) })
            #expect(page.contains(box))
            boxes.append(box)
        }
    }

    @Test func 返却用のフォルダは提出物の外に新しく作る() throws {
        let reports = folder.appending(path: "実験")
        try writePDF([["a"]], to: reports.appending(path: "課題1/a.pdf"))
        let source = ReportFolder(reports)
        #expect(throws: ReturnFolderError.insideReports) { try source.makeReturnFolder(in: reports) }
        #expect(throws: ReturnFolderError.insideReports) {
            try source.makeReturnFolder(in: reports.appending(path: "課題1"))
        }
        let first = try source.makeReturnFolder(in: self.folder)
        let second = try source.makeReturnFolder(in: self.folder)
        #expect(first.lastPathComponent.hasPrefix("実験_返却_"))
        #expect(second.lastPathComponent == first.lastPathComponent + "_2")
    }

    @Test func 中のフォルダをまとまりとして読む() throws {
        try writePDF([["a"]], to: folder.appending(path: "a.pdf"))
        try writePDF([["b"]], to: folder.appending(path: "課題2/b.PDF"))
        try Data().write(to: folder.appending(path: "メモ.txt"))
        let files = try ReportFolder(folder).files()
        #expect(Set(files.map(\.path)) == ["a.pdf", "課題2/b.PDF"])
        #expect(files.first { $0.path == "課題2/b.PDF" }?.group == "課題2")
    }

    @Test func 壊れたファイルと無いフォルダは失敗にする() throws {
        try writePDF([["a"]], to: folder.appending(path: "a.pdf"))
        let broken = folder.appending(path: "broken.pdf")
        try Data("PDFではない".utf8).write(to: broken)
        #expect(throws: ReportReadError.unreadable) { try ReportReader.read(broken) }
        #expect(throws: (any Error).self) {
            try ReportFolder(self.folder.appending(path: "無い")).files()
        }
    }

    @Test func 文字を取り出せないページを白紙と分ける() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([.text(["1"]), .scan(["手書き"]), .text([]), .scan([]), .scan(["図"])], to: url)
        #expect(try ReportReader.read(url).unreadablePages == [1, 4])
        // どのページにも文字が無ければ、全体を読めないものとして知らせる
        try writePDF([.scan(["手書き"]), .scan([])], to: url)
        let text = try ReportReader.read(url)
        #expect(text.hasNoText)
        #expect(text.unreadablePages.isEmpty)
    }

    @Test func 白紙に書き込んだ注釈と向きを変えたページを見落とさない() throws {
        let url = folder.appending(path: "a.pdf")
        try writePDF([.text(["1"]), .text([]), .scan(["手書き"])], to: url)
        let document = try #require(PDFDocument(url: url))
        let note = PDFAnnotation(
            bounds: CGRect(x: 60, y: 600, width: 200, height: 40), forType: .freeText, withProperties: nil)
        note.contents = "書き込み"
        try #require(document.page(at: 1)).addAnnotation(note)
        try #require(document.page(at: 2)).rotation = 90
        let changed = folder.appending(path: "b.pdf")
        #expect(document.write(to: changed))
        #expect(try ReportReader.read(changed).unreadablePages == [1, 2])
    }

    @Test func 読めない指摘のファイルを空とみなさない() throws {
        try writePDF([["a"]], to: folder.appending(path: "a.pdf"))
        let reports = ReportFolder(folder)
        #expect(try reports.notebook() == Notebook())
        try Data(#"{"version": 99, "findings": []}"#.utf8)
            .write(to: folder.appending(path: ReportFolder.notebookName))
        #expect(throws: NotebookError.unreadable) { try reports.notebook() }
    }

    @Test func 学生ごとのフォルダとテーマのフォルダを見分ける() throws {
        let url = URL(filePath: "/")
        let name = "k26001 青木　さくら_1000001_assignsubmission_file"
        let alone = ReportFile(path: "\(name)/a.pdf", url: url)
        #expect(alone.group == nil)
        #expect(alone.student?.name == "青木 さくら")
        #expect(ReportFile(path: "\(name)/b.pdf", url: url).owner == alone.owner)
        // フォルダに分けずにダウンロードすると、ファイルの名前に付く
        let flat = ReportFile(path: "\(name)_a.pdf", url: url)
        #expect(flat.owner == alone.owner)
        #expect(flat.group == nil)
        // テーマのフォルダの中に、学生ごとのフォルダがある
        let nested = ReportFile(path: "第1回/\(name)/a.pdf", url: url)
        #expect(nested.group == "第1回")
        #expect(nested.student?.number == "k26001")

        let singles = (1...6).map { ReportFile(path: "学生\($0)/a.pdf", url: url) }
        #expect(ReportFile.ungroupingSingles(singles).allSatisfy { $0.group == nil })
        #expect(ReportFile.ungroupingSingles(singles).map(\.owner).first == "学生1")
        // 少なければ、テーマごとに 1 つずつかもしれない
        #expect(ReportFile.ungroupingSingles(Array(singles.prefix(3))).allSatisfy { $0.group != nil })
        let themes = (1...6).flatMap { theme in
            (1...3).map { ReportFile(path: "第\(theme)回/\($0).pdf", url: url) }
        }
        #expect(ReportFile.ungroupingSingles(themes) == themes)
    }

    @Test func 前回のフォルダを相対パスで覚える() {
        let round = ReportFolder(folder.appending(path: "情報/第2回", directoryHint: .isDirectory))
        let previous = folder.appending(path: "情報/第1回", directoryHint: .isDirectory)
        #expect(round.relativePath(to: previous) == "../第1回")
        #expect(round.folder(at: "../第1回").path == ReportFolder(previous).url.path)
        let far = folder.appending(path: "提出/第1回", directoryHint: .isDirectory)
        #expect(round.folder(at: round.relativePath(to: far)).path == ReportFolder(far).url.path)
    }
}
