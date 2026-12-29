import Foundation

/// 節の見出しと、その位置。並べたレポートを同じ節でそろえるために使う
public struct Heading: Hashable, Sendable {
    /// 番号を除き、全角と半角をそろえた見出し
    public let title: String
    /// 見出しの番号。例: 「2.1」なら 2 と 1。無ければ空
    public let number: [Int]
    public let place: Place

    /// 番号が無くても、行がこの言葉だけなら見出しとみなす
    private static let common: Set<String> = [
        "はじめに", "概要", "要旨", "背景", "目的", "原理", "方法", "実験方法", "結果", "実験結果", "考察", "課題",
        "結論", "まとめ", "おわりに", "感想", "謝辞", "参考文献",
    ]

    /// 見出しらしい行を探す。同じ見出しは、最初のものだけを返す
    ///
    /// PDF は見出しの印を持たないので、行の形から推測する。
    public static func find(in target: SearchTarget) -> [Heading] {
        var seen: Set<String> = []
        return all(in: target).filter { seen.insert($0.title).inserted }
    }

    /// 見出しらしい行をすべて、出てくる順に返す
    static func all(in target: SearchTarget) -> [Heading] {
        var found: [Heading] = []
        for (number, page) in target.pages.enumerated() {
            let text = page.string as NSString
            text.enumerateSubstrings(
                in: NSRange(location: 0, length: text.length), options: .byLines
            ) { line, range, _, _ in
                guard let line, let parsed = parse(line) else { return }
                let place = Place(
                    report: target.report, page: number, location: range.location, length: range.length)
                found.append(Heading(title: parsed.title, number: parsed.number, place: place))
            }
        }
        return found
    }

    /// 見出しなら、番号を除いた言葉を返す
    static func title(of line: String) -> String? { parse(line)?.title }

    /// どのレポートでも節の名前に使う言葉を含む
    var isCommon: Bool { Self.common.contains { title.contains($0) } }

    private static func parse(_ line: String) -> (number: [Int], title: String)? {
        let line = Radicals.unified(line.precomposedStringWithCompatibilityMapping)
            .trimmingCharacters(in: .whitespaces)
        guard line.count <= 30 else { return nil }
        if common.contains(line) { return ([], line) }
        // 例: 「2. 方法」「第2章 方法」「二、方法」「2.1 装置」
        let numbered = /第?([0-9.]{1,6}|[一二三四五六七八九十]{1,3})(\s*[章節.、:)]\s*|\s+)(\S.*)/
        guard let match = line.wholeMatch(of: numbered) else { return nil }
        let title = match.3.trimmingCharacters(in: .whitespaces)
        // 「1 秒ごとに記録した」のような文や、目次の行を見出しと取り違えない
        let limit = match.2.allSatisfy(\.isWhitespace) ? 10 : 20
        guard title.count <= limit, let first = title.first, let last = title.last, first.isLetter,
            !last.isNumber, !title.contains(where: { "。、".contains($0) }), !title.contains("..")
        else { return nil }
        return (match.1.split(separator: ".").compactMap { Numeral.value(of: $0) }, title)
    }
}
