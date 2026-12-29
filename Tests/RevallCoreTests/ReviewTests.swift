import Foundation
import Testing

@testable import RevallCore

@Suite struct ReviewTests {
    private static let old = "1. 方法\n距離を測るセンサーを台車の前面に取り付けた。値は10回の平均とした。"

    private func check(_ new: String, comment: String = "センサーはセンサと書く") throws -> ReviewSpot {
        let old = SearchableText(Self.old)
        let range = try #require(old.ranges(of: SearchableText("センサー")).first)
        let place = Place(report: "old.pdf", page: 0, location: range.lowerBound, length: range.count)
        return Revision(from: [old], to: [SearchableText(new)], report: "new.pdf")
            .check(place, comment: comment)
    }

    @Test func 指摘した言葉が無くなれば修正済み() throws {
        // 前に文が増え、行の切れ目も変わっている
        let spot = try check("1. 背景\n台車を使う。\n2. 方法\n距離を測るセン\nサを台車の前面に取り付けた。値は平均した。")
        #expect(spot.state == .fixed)
        #expect(spot.now?.hit == "センサ")
        #expect(spot.now?.place.report == "new.pdf")
        // 文ごと無くなっても、言葉がどこにも無い
        #expect(try check("1. 方法\n別の部品に替えた。").state == .fixed)
    }

    @Test func 言葉が残っていれば未修正() throws {
        #expect(try check(Self.old).state == .remaining)
        #expect(try check("1. 方法\n距離を測るセンサーを台車の前面に取り付けた。10回測った。").state == .remaining)
    }

    @Test func 言葉づかいでないコメントは文が変われば要確認() throws {
        let comment = "取り付けた理由を書く"
        #expect(try check(Self.old, comment: comment).state == .remaining)
        let added = Self.old.replacing("取り付けた。", with: "取り付けた。正面の壁を測るためである。")
        #expect(try check(added, comment: comment).state == .needsCheck)
        #expect(try check(Self.old.replacing("センサー", with: "装置"), comment: comment).state == .needsCheck)
    }

    @Test func 場所を決められなければ要確認() throws {
        let spot = try check("まったく違う文章の中に、センサーという言葉がある。")
        #expect(spot.state == .needsCheck)
        #expect(spot.now == nil)
    }

    private func source(
        _ id: String, _ text: String, number: String = "", name: String = ""
    ) -> ReviewSource {
        let student = Student(fullName: "\(number) \(name)")
        return ReviewSource(
            id: id, fileName: id, student: student, digest: id + text, pages: [SearchableText(text)])
    }

    private func commented(_ sources: [ReviewSource]) -> Notebook {
        var notebook = Notebook()
        notebook.findings = [
            Finding(
                text: "センサと書く", query: "センサー",
                targets: sources.flatMap { source in
                    source.pages[0].ranges(of: SearchableText("センサー")).map {
                        let place = Place(
                            report: source.id, page: 0, location: $0.lowerBound, length: $0.count)
                        return FindingTarget(place: place, digest: source.digest, hit: "センサー")
                    }
                })
        ]
        return notebook
    }

    @Test func 学籍番号か氏名で同じ人の修正版を探す() throws {
        let text = "距離を測るセンサーを使う。"
        let old = [
            source("a.pdf", text, number: "K26001", name: "青木 さくら"),
            source("b.pdf", text, name: "石田 蓮"),
            source("c.pdf", text, number: "k26003", name: "上田 美月"),
        ]
        let new = [
            source("2.pdf", text, number: "k26002", name: "石田　蓮"),
            source("1.pdf", text, number: "ｋ26001", name: "青木桜"),
            source("other.pdf", text, number: "k26009", name: "上田 美月"),
        ]
        let comparison = try Comparison(previous: old, notebook: commented(old), current: new)
        #expect(comparison.items.map(\.report) == ["1.pdf", "2.pdf"])
        // 同姓同名でも、学籍番号が違えば別の人
        #expect(comparison.missing == ["c.pdf"])
    }

    @Test func 引き継いだ番号は変わらない() throws {
        let old = [source("a.pdf", "センサーを使う。センサーの値。", number: "k26001")]
        var before = commented(old)
        let first = Finding(
            text: "先のコメント", query: "使う",
            targets: [
                FindingTarget(
                    place: Place(report: "a.pdf", page: 0, location: 5, length: 2), digest: old[0].digest,
                    hit: "使う")
            ])
        before.findings.insert(first, at: 0)
        let new = [source("b.pdf", "センサを使う。センサーの値。", number: "k26001")]
        let item = try #require(try Comparison(previous: old, notebook: before, current: new).items.last)
        #expect(item.number == 2)
        #expect(item.state == .needsCheck || item.state == .remaining)

        var notebook = Notebook()
        notebook.decide(.remaining, for: [item])
        notebook.carry([item])
        notebook.carry([item])
        #expect(notebook.items(for: "b.pdf").map(\.number) == [2])
        #expect(try JSONDecoder().decode(Notebook.self, from: JSONEncoder().encode(notebook)) == notebook)
        notebook.decide(.fixed, for: [item])
        #expect(notebook.findings.isEmpty)
    }
}
