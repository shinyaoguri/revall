import Foundation

/// 言語モデルが、話した内容から取り出した条件の候補。まだ確かめていない
public struct ConditionDraft: Hashable, Sendable {
    /// `nil` なら、条件にできない内容
    public let kind: Condition.Kind?
    /// もとにした言葉
    public let quote: String
    public let section: String
    public let word: String
    public let letters: Int

    public init(
        kind: Condition.Kind?, quote: String, section: String = "", word: String = "", letters: Int = 0
    ) {
        self.kind = kind
        self.quote = quote
        self.section = section
        self.word = word
        self.letters = letters
    }
}

/// 話した内容を読み取った結果
public struct PhraseReading: Hashable, Sendable {
    public let filter: ReportFilter
    /// 条件にできなかった部分
    public let leftover: [String]

    /// 候補のうち、話した内容に実際にあるものだけを採る
    ///
    /// モデルは出力の形は守るが、言われていない言葉や数を作ることがある。
    public init(_ drafts: [ConditionDraft], matchesAny: Bool, spoken: String) {
        let text = SearchableText(spoken)
        let numbers = Numeral.values(in: spoken)
        func isSpoken(_ value: String) -> Bool {
            !text.ranges(of: SearchableText(value)).isEmpty
        }
        var conditions: [Condition] = []
        var leftover: [String] = []
        for draft in drafts {
            let word = Self.unquoted(draft.word)
            let section = Self.unquoted(draft.section)
            // 数が言われていなければ、後から目安を入れる
            let letters = numbers.contains(draft.letters) ? draft.letters : 0
            let condition = draft.kind.map {
                Condition(
                    // 言われていない見出しは、全体のこととみなす
                    kind: $0, section: !Self.whole.contains(section) && isSpoken(section) ? section : "",
                    word: $0.usesWord && isSpoken(word) ? word : "", letters: $0.usesLetters ? letters : 0,
                    isGuess: $0.usesLetters && letters == 0)
            }
            guard let condition, condition.isComplete || condition.isGuess else {
                let quote = Self.unquoted(draft.quote)
                if isSpoken(quote), !leftover.contains(quote) { leftover.append(quote) }
                continue
            }
            let isRepeated = conditions.contains {
                $0.kind == condition.kind && $0.section == condition.section && $0.word == condition.word
                    && $0.letters == condition.letters
            }
            if !isRepeated { conditions.append(condition) }
        }
        filter = ReportFilter(conditions, matchesAny: matchesAny && conditions.count > 1)
        self.leftover = leftover
    }

    private static let whole: Set<String> = ["", "全体", "レポート", "レポート全体", "本文", "文章"]

    private static func unquoted(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "「」『』\"")))
    }
}
