import Foundation
import Testing

@testable import RevallCore

@Suite struct FilterTests {
    /// 名前ごとの、ページの文字
    private func run(
        _ conditions: [Condition], matchesAny: Bool = false, in reports: [String: [String]]
    ) throws -> FilterResult {
        let targets = reports.sorted { $0.key < $1.key }.map {
            SearchTarget(report: $0.key, pages: $0.value.map(SearchableText.init))
        }
        let outlines = Dictionary(uniqueKeysWithValues: targets.map { ($0.report, ReportOutline($0)) })
        return try ReportFilter(conditions, matchesAny: matchesAny).apply(to: targets, outlines: outlines)
    }

    private func outline(_ pages: String...) -> ReportOutline {
        ReportOutline(SearchTarget(report: "a", pages: pages.map(SearchableText.init)))
    }

    @Test func 節の字数をページをまたいで数える() {
        let outline = outline("1. 目的\n測る。\n2. 考察\nあい う\n", "えお\n3. まとめ\nか")
        #expect(outline.titles == ["目的", "考察", "まとめ"])
        #expect(outline.letters(in: "考察") == 5)
        #expect(outline.letters(in: "まとめ") == 1)
        #expect(outline.letters(in: "結果") == nil)
        #expect(outline.letters(in: "") == outline.letters)
    }

    @Test func 節の中の小見出しと箇条書きでは節が終わらない() {
        let sub = outline("3. 考察\nあ\n3.1 誤差の考察\nいう\n4. まとめ\nえ")
        // 小見出しの 8 字も数える
        #expect(sub.letters(in: "考察") == 1 + 8 + 2)
        #expect(outline("3. 考察\nあ\n1. 布の色\nい\n参考文献\nう").letters(in: "考察") == 1 + 5 + 1)
        #expect(outline("はじめに\nあ\n1. 方法\nいう").letters(in: "はじめに") == 1)
    }

    @Test func 見出しに言葉を含めば見つけ同じ名前の節は合わせる() {
        #expect(outline("1. 結果と考察\nあい").letters(in: "考察") == 2)
        #expect(outline("実験1\n考察\nあ\n結果\nい\n考察\nうえ").letters(in: "考察") == 3)
    }

    @Test func すべての条件に合うものだけを残し言葉の箇所を示す() throws {
        let result = try run(
            [
                Condition(kind: .shorter, section: "考察", letters: 10),
                Condition(kind: .includes, word: "センサー"),
            ],
            in: [
                "a": ["1. 方法\nセンサーを使う。\n2. 考察\n短い。"],
                "b": ["1. 方法\nセンサーを使う。\n2. 考察\nこの考察は長く書いてある。"],
                "c": ["1. 方法\n目で見る。\n2. 考察\n短い。"],
                "d": ["センサーを使う。"],
                "e": [""],
                "f": ["目で見る。"],
            ])
        #expect(result.passing == ["a"])
        // 考察の見出しが無い d は決められない。f は、もう 1 つの条件に合わないと分かる
        #expect(result.undecided == ["d", "e"])
        #expect(result.found.matches.map(\.hit) == ["センサー"])
    }

    @Test func どれか1つに合えば残す() throws {
        let result = try run(
            [Condition(kind: .includes, word: "光"), Condition(kind: .lacksSection, section: "考察")],
            matchesAny: true, in: ["a": ["光"], "b": ["考察\n光"], "c": ["考察\n音"], "d": ["音"]])
        #expect(result.passing == ["a", "b", "d"])
        #expect(result.undecided.isEmpty)
    }

    @Test func 言葉を節の中だけで探す() throws {
        let reports = ["a": ["1. 方法\n光\n2. 考察\n音"], "b": ["1. 方法\n音\n2. 考察\n光と光"], "c": ["光"]]
        let includes = try run([Condition(kind: .includes, section: "考察", word: "光")], in: reports)
        #expect(includes.passing == ["b"])
        #expect(includes.found.matches.count == 2)
        #expect(includes.undecided == ["c"])
        let excludes = try run([Condition(kind: .excludes, section: "考察", word: "光")], in: reports)
        #expect(excludes.passing == ["a"])
        #expect(excludes.undecided == ["c"])
    }

    @Test func 書きかけの条件は無いものとする() throws {
        let filter = ReportFilter([
            Condition(kind: .includes), Condition(kind: .shorter), Condition(kind: .lacksSection),
        ])
        #expect(filter.isEmpty)
        #expect(try filter.apply(to: [], outlines: [:]) == FilterResult())
        #expect(
            ReportFilter([
                Condition(kind: .shorter, section: "考察", letters: 300), Condition(kind: .includes, word: "光"),
            ]).title == "考察が300文字未満・「光」を含む")
    }

    @Test func 字数の目安は短いほうと長いほうの4分の1にする() {
        let outlines =
            (1...8).map { outline("考察\n" + String(repeating: "あ", count: $0 * 25)) } + [outline("あ")]
        #expect(
            ReportFilter.suggestedLetters(for: .shorter, section: "考察", in: outlines) == 80)
        #expect(ReportFilter.suggestedLetters(for: .longer, section: "考察", in: outlines) == 150)
        #expect(ReportFilter.suggestedLetters(for: .shorter, section: "結果", in: outlines) == nil)
    }
}

@Suite struct PhraseReadingTests {
    @Test func 話した言葉だけを条件にし数が無ければ目安を待つ() {
        let reading = PhraseReading(
            [
                ConditionDraft(kind: .shorter, quote: "考察が短くて", section: "考察", letters: 300),
                ConditionDraft(kind: .includes, quote: "センサーって書いてる", section: "方法", word: "「センサー」"),
            ],
            matchesAny: false, spoken: "考察が短くて、センサーって書いてる人")
        let conditions = reading.filter.conditions
        #expect(conditions.map(\.kind) == [.shorter, .includes])
        #expect(conditions[0].section == "考察")
        // 300 は言われていない
        #expect(conditions[0].letters == 0)
        #expect(conditions[0].isGuess)
        // 「方法」も言われていない
        #expect(conditions[1].section == "")
        #expect(conditions[1].word == "センサー")
        #expect(reading.leftover.isEmpty)
    }

    @Test(arguments: ["考察が300字より少ない", "考察が三百字より少ない", "考察が３００字より少ない"])
    func 言われた数は書き方によらず採る(spoken: String) {
        let reading = PhraseReading(
            [ConditionDraft(kind: .shorter, quote: spoken, section: "考察", letters: 300)],
            matchesAny: true, spoken: spoken)
        #expect(reading.filter.conditions.first?.letters == 300)
        #expect(reading.filter.conditions.first?.isGuess == false)
        #expect(!reading.filter.matchesAny)
    }

    @Test func 作られた言葉と扱えない内容は条件にしない() {
        let reading = PhraseReading(
            [
                ConditionDraft(kind: .includes, quote: "光", word: "照度"),
                ConditionDraft(kind: nil, quote: "考察が感想だけ"),
                ConditionDraft(kind: nil, quote: "言っていないこと"),
            ],
            matchesAny: false, spoken: "光のことを書いて、考察が感想だけの人")
        #expect(reading.filter.conditions.isEmpty)
        #expect(reading.leftover == ["光", "考察が感想だけ"])
    }

    @Test func 同じ条件は1つにする() {
        let draft = ConditionDraft(kind: .excludes, quote: "", section: "レポート全体", word: "LED")
        let reading = PhraseReading([draft, draft], matchesAny: true, spoken: "レポート全体にledがない人")
        #expect(reading.filter.conditions.count == 1)
        #expect(reading.filter.conditions[0].section == "")
    }

    @Test(arguments: [
        ("三百", 300), ("千五百", 1500), ("1万", 10000), ("二〇〇", 200), ("十", 10), ("二十一", 21), ("1200", 1200),
    ])
    func 漢数字を読む(text: String, value: Int) {
        #expect(Numeral.value(of: text) == value)
    }

    @Test func 文の中の数を読む() {
        #expect(Numeral.values(in: "1,200字以上か、五百字未満") == [1200, 500])
        #expect(Numeral.values(in: "短い人").isEmpty)
    }
}
