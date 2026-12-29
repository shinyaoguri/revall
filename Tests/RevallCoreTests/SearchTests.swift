import Foundation
import Testing

@testable import RevallCore

@Suite struct SearchTests {
    private func hits(_ query: String, in text: String) -> [String] {
        SearchableText(text).ranges(of: SearchableText(query)).map {
            (text as NSString).substring(with: NSRange($0))
        }
    }

    @Test func 行の終わりで切れた言葉を見つける() {
        #expect(hits("センサー", in: "距離セン\nサーを使う。") == ["セン\nサー"])
    }

    @Test func 全角と半角と大文字を区別しない() {
        #expect(hits("センサー", in: "ｾﾝｻｰとセンサー") == ["ｾﾝｻｰ", "センサー"])
        #expect(hits("led", in: "ＬＥＤとLED") == ["ＬＥＤ", "LED"])
        #expect(hits("ガ", in: "ｶﾞ") == ["ｶﾞ"])
    }

    @Test func 離れた濁点もつなげて見つける() {
        #expect(hits("グラフ", in: "図のク\u{3099}ラフ") == ["ク\u{3099}ラフ"])
    }

    @Test func 互換用の漢字も見つける() {
        #expect(hits("方法", in: "2. \u{2F45}法") == ["\u{2F45}法"])
        #expect(hits("青木", in: "氏名 \u{2ED8}\u{2F4A}") == ["\u{2ED8}\u{2F4A}"])
    }

    @Test func 英単語のつながりは区別する() {
        #expect(hits("isa", in: "This is a sensor") == [])
        #expect(hits("is a", in: "This is\na sensor") == ["is\na"])
    }

    @Test func 絵文字の後ろでも位置がずれない() {
        #expect(hits("図1", in: "😀😀図1") == ["図1"])
    }

    @Test func 空の言葉では何も見つけない() throws {
        let target = SearchTarget(report: "a.pdf", pages: [SearchableText("本文")])
        #expect(try ReportSearch.search(" \n", in: [target]).matches.isEmpty)
    }

    @Test func 同じ文の中だけを前後に出す() throws {
        let page = SearchableText("前の文。距離を測るセンサーを取り付けた。次の文。")
        let target = SearchTarget(report: "a.pdf", pages: [SearchableText(""), page])
        let match = try #require(try ReportSearch.search("センサー", in: [target]).matches.first)
        #expect(match.before == "距離を測る")
        #expect(match.after == "を取り付けた。")
        #expect(match.place.page == 1)
        #expect(!match.isQuoted)
    }

    @Test func かぎかっこの中を引用とみなす() throws {
        let page = SearchableText("資料では「光センサー」と書く。「前」のセンサー「後」")
        let found = try ReportSearch.search("センサー", in: [SearchTarget(report: "a.pdf", pages: [page])])
        #expect(found.matches.map(\.isQuoted) == [true, false])
    }

    @Test func 多すぎるときは打ち切ったと分かる() throws {
        let target = SearchTarget(report: "a.pdf", pages: [SearchableText("ののののの")])
        let found = try ReportSearch.search("の", in: [target], limit: 3)
        #expect(found.matches.count == 3)
        #expect(found.isTruncated)
    }

    @Test func 番号はレポートごとに指摘の順で振る() {
        func target(_ report: String, _ location: Int) -> FindingTarget {
            FindingTarget(
                place: Place(report: report, page: 0, location: location, length: 1), digest: "", hit: "")
        }
        var notebook = Notebook()
        notebook.findings = [
            Finding(text: "1", query: "", targets: [target("a.pdf", 0)]),
            Finding(
                text: "2", query: "",
                targets: [target("a.pdf", 5), target("b.pdf", 0), target("b.pdf", 9)]),
        ]
        #expect(notebook.numbered(for: "a.pdf").map(\.number) == [1, 2])
        #expect(notebook.numbered(for: "b.pdf").map(\.number) == [1, 1])
    }

    @Test func 返した番号は指摘を取り消しても変わらない() throws {
        func finding(_ text: String) -> Finding {
            let place = Place(report: "a.pdf", page: 0, location: 0, length: 1)
            return Finding(
                text: text, query: "", targets: [FindingTarget(place: place, digest: "", hit: "")])
        }
        var notebook = Notebook()
        notebook.findings = [finding("一"), finding("二"), finding("三")]
        notebook.findings.remove(at: 0)
        // 返す前なら、詰めてよい
        #expect(notebook.items(for: "a.pdf").map(\.number) == [1, 2])

        notebook.issue(["a.pdf"])
        notebook.findings.remove(at: 1)
        notebook.findings.append(finding("四"))
        var reopened = try JSONDecoder().decode(Notebook.self, from: JSONEncoder().encode(notebook))
        #expect(reopened.items(for: "a.pdf").map(\.text) == ["二", "四"])
        #expect(reopened.items(for: "a.pdf").map(\.number) == [1, 3])
        reopened.issue(["a.pdf"])
        #expect(reopened.items(for: "a.pdf").map(\.number) == [1, 3])
    }

    @Test func 番号を持たない前のファイルも読める() throws {
        let data = Data(#"{"version": 1, "findings": []}"#.utf8)
        #expect(try JSONDecoder().decode(Notebook.self, from: data) == Notebook())
    }

    @Test func 同じページの箇所はまとめて書く() {
        func target(_ page: Int, _ location: Int) -> FindingTarget {
            FindingTarget(
                place: Place(report: "a.pdf", page: page, location: location, length: 1), digest: "", hit: "")
        }
        let item = ReturnItem(number: 1, text: "", targets: [target(3, 0), target(1, 0), target(1, 9)])
        #expect(item.pages == "2ページ（2か所）、4ページ")
    }

    @Test func 元の文字に無い学生名は採らない() {
        let source = "学籍番号 K26001　青木 さくら"
        #expect(Student(name: "青木さくら", number: "K26001", foundIn: source)?.name == "青木さくら")
        #expect(Student(name: "山田 太郎", number: "K26001", foundIn: source)?.name == "")
        #expect(Student(name: "山田 太郎", number: "", foundIn: source) == nil)
    }

    @Test(arguments: [
        ("k26001 青木　さくら_1000001_assignsubmission_file", "k26001", "青木 さくら"),
        ("青木 さくら k26001_1000001_assignsubmission_file_report.pdf", "k26001", "青木 さくら"),
        ("青木 さくら_1000001_assignsubmission_onlinetext", "", "青木 さくら"),
        ("k26004 か\u{3099}くと_1000004_assignsubmission_file", "k26004", "がくと"),
    ])
    func 提出物のフォルダの名前から学生を読む(folder: String, number: String, name: String) {
        let student = Submission(folder)?.student
        #expect(student?.number == number)
        #expect(student?.name == name)
    }

    @Test(arguments: ["第1回 距離の測定", "k26001 青木　さくら", "課題_2026"])
    func ほかの名前は提出物とみなさない(folder: String) {
        #expect(Submission(folder) == nil)
    }
}
