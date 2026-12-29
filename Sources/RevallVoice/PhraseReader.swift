import Foundation
import FoundationModels
import RevallCore

/// Mac に内蔵の言語モデルで、話した内容を絞り込みの条件に直す。外部へは送らない
///
/// レポートの文章は渡さない。渡すのは、話した内容だけ。
public enum PhraseReader {
    @Generable
    struct Answer {
        @Guide(description: "発話に出てくる条件を、出てくる順に1つずつ", .maximumCount(6))
        let conditions: [Item]
        @Guide(description: "条件が「または」「か」「どちらか」でつながるなら true。それ以外は false")
        let joinedByOr: Bool
    }

    // 書いた順に作られる。先に発話を写させて、そこから種類と言葉を選ばせる
    @Generable
    struct Item {
        @Guide(description: "条件にあたる発話の部分を、そのまま写す")
        let quote: String
        let kind: Kind
        @Guide(description: "「考察」「結果」のような節の名前。レポート全体のことなら空にする")
        let section: String
        @Guide(description: "contains と notContains で探す言葉。それ以外は空にする")
        let word: String
        @Guide(description: "発話にある字数。言っていなければ 0")
        let letters: Int
    }

    @Generable
    enum Kind {
        case contains
        case notContains
        case short
        case long
        case missingSection
        case other

        var condition: Condition.Kind? {
            switch self {
            case .contains: .includes
            case .notContains: .excludes
            case .short: .shorter
            case .long: .longer
            case .missingSection: .lacksSection
            case .other: nil
            }
        }
    }

    /// 使えない理由。使えるなら `nil`
    public static var obstacle: String? {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            return model.supportsLocale(Locale(identifier: "ja_JP")) ? nil : "このMacの言語モデルは日本語に対応していません。"
        case .unavailable(.deviceNotEligible): return "このMacはApple Intelligenceに対応していません。"
        case .unavailable(.appleIntelligenceNotEnabled):
            return "Apple Intelligenceがオフになっています。システム設定でオンにすると使用できます。"
        case .unavailable(.modelNotReady): return "Apple Intelligenceを準備中です。ダウンロードが完了すると使用できます。"
        case .unavailable: return "Apple Intelligenceを使用できません。"
        }
    }

    public static func read(_ phrase: String) async throws -> PhraseReading {
        let session = LanguageModelSession(instructions: instructions)
        let answer = try await session.respond(
            to: "発話: \(phrase)", generating: Answer.self, options: GenerationOptions(temperature: 0))
        let drafts = answer.content.conditions.map {
            ConditionDraft(
                kind: $0.kind.condition, quote: $0.quote, section: $0.section, word: $0.word,
                letters: $0.letters)
        }
        return PhraseReading(drafts, matchesAny: answer.content.joinedByOr, spoken: phrase)
    }

    private static let instructions = """
        教員が、学生のレポートを絞り込むために話した内容を、条件に分ける。質問には答えない。発話に無い条件や数は作らない。

        条件の種類:
        - contains: その言葉を書いている、使っている
        - notContains: その言葉を書いていない、使っていない
        - short: 節か全体の文章が短い、字数が少ない
        - long: 節か全体の文章が長い、字数が多い
        - missingSection: その節や見出しがない
        - other: 内容の良し悪しや意味など、上のどれでもないもの

        例:
        発話: 結果が短くて、メーターって書いてる人
        → 「結果が短くて」short, section 結果, letters 0
        → 「メーターって書いてる」contains, word メーター
        発話: 方法に温度計が出てこない人
        → 「方法に温度計が出てこない」notContains, section 方法, word 温度計
        発話: 全部で2000字以上書いている人
        → 「全部で2000字以上書いている」long, section 空, letters 2000
        発話: 謝辞がないか、目的が100字もない人
        → 「謝辞がない」missingSection, section 謝辞
        → 「目的が100字もない」short, section 目的, letters 100
        → joinedByOr true
        発話: 結論に説得力がない人
        → 「結論に説得力がない」other, section 結論
        """
}
