import Foundation
import Testing

@testable import RevallCore

@Suite struct ArrangementTests {
    @Test func 元の山へ戻すと動かさなかったことになる() {
        var piles = Arrangement()
        piles.move("a.pdf", folder: "課題1", to: "課題2")
        #expect(piles.pile(of: "a.pdf", folder: "課題1") == "課題2")
        piles.move("a.pdf", folder: "課題1", to: "課題1")
        #expect(piles == Arrangement())
        #expect(piles.pile(of: "b.pdf", folder: nil) == Arrangement.unsorted)
    }

    @Test func 新しい山の名前は重ならない() {
        var piles = Arrangement()
        #expect(piles.add("", avoiding: []) == "新規グループ")
        #expect(piles.add("光", avoiding: ["光"]) == "光 2")
        #expect(piles.add("光", avoiding: ["光"]) == "光 3")
    }

    @Test func 山を持たない前の指摘のファイルも読める() throws {
        let old = Data(#"{"version": 1, "findings": []}"#.utf8)
        #expect(try JSONDecoder().decode(Notebook.self, from: old).piles == Arrangement())
        var notebook = Notebook()
        notebook.piles.move("a.pdf", folder: nil, to: notebook.piles.add("光", avoiding: []))
        let saved = try JSONEncoder().encode(notebook)
        #expect(try JSONDecoder().decode(Notebook.self, from: saved) == notebook)
    }

    @Test(arguments: [
        ("1. 目的", "目的"), ("２．方法", "方法"), ("第3章 結果", "結果"), ("四、考察", "考察"), ("2.1 装置の構成", "装置の構成"),
        ("参考文献", "参考文献"), ("2. \u{2F45}法", "方法"),
    ])
    func 見出しを番号の書き方によらず見つける(line: String, title: String) {
        #expect(Heading.title(of: line) == title)
    }

    @Test(arguments: [
        "センサーを使う。", "1 秒ごとに記録した値の平均", "2. 方法 .......... 3", "1. 装置を組み、値を読む", "2026年度 前期",
    ])
    func 文や目次の行は見出しとみなさない(line: String) {
        #expect(Heading.title(of: line) == nil)
    }

    @Test func 見出しの位置は元の文字を指す() throws {
        let page = SearchableText("😀題\n1. 目的\n測る。\n1. 目的\n")
        let found = Heading.find(in: SearchTarget(report: "a.pdf", pages: [page]))
        #expect(found.map(\.title) == ["目的"])
        let place = try #require(found.first?.place)
        let range = NSRange(location: place.location, length: place.length)
        #expect((page.string as NSString).substring(with: range) == "1. 目的")
    }
}
