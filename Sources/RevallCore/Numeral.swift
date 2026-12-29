import Foundation

/// 算用数字と漢数字の読み取り
enum Numeral {
    private static let digits: [Character: Int] = [
        "〇": 0, "零": 0, "一": 1, "二": 2, "三": 3, "四": 4, "五": 5, "六": 6, "七": 7, "八": 8, "九": 9,
    ]
    private static let units: [Character: Int] = ["十": 10, "百": 100, "千": 1_000]

    /// 数だけの文字を読む。例: 「300」「三百」「1万」「千五百」
    static func value(of text: some StringProtocol) -> Int? {
        guard !text.isEmpty else { return nil }
        // 万より上と、万より下
        var upper = 0
        var lower = 0
        var current: Int?
        for character in text {
            if let digit = digits[character] ?? (character.isASCII ? character.wholeNumberValue : nil) {
                guard let next = append(digit, to: current ?? 0) else { return nil }
                current = next
            } else if let unit = units[character] {
                lower += (current ?? 1) * unit
                current = nil
            } else if character == "万" {
                upper = max(lower + (current ?? 0), 1) * 10_000
                lower = 0
                current = nil
            } else {
                return nil
            }
        }
        return upper + lower + (current ?? 0)
    }

    /// 文の中の数をすべて読む。桁区切りの「,」は無いものとする
    static func values(in text: String) -> Set<Int> {
        let text = text.precomposedStringWithCompatibilityMapping
        return Set(
            text.matches(of: /[0-9〇零一二三四五六七八九十百千万]+(?:,[0-9]{3})*/).compactMap {
                value(of: $0.output.filter { $0 != "," })
            })
    }

    /// 字数として意味のない大きな数は読まない
    private static func append(_ digit: Int, to value: Int) -> Int? {
        value < 100_000_000 ? value * 10 + digit : nil
    }
}
