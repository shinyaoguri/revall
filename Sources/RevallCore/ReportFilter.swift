import Foundation

/// レポートを選び出す条件 1 つ
public struct Condition: Identifiable, Hashable, Sendable {
    public enum Kind: CaseIterable, Sendable {
        /// 言葉を含む
        case includes
        /// 言葉を含まない
        case excludes
        /// 字数が `letters` より少ない
        case shorter
        /// 字数が `letters` 以上
        case longer
        /// 節の見出しがない
        case lacksSection

        public var usesWord: Bool { self == .includes || self == .excludes }
        public var usesLetters: Bool { self == .shorter || self == .longer }
    }

    public let id: UUID
    public var kind: Kind
    /// 調べる節の見出し。空なら全体
    public var section: String
    public var word: String
    public var letters: Int
    /// 字数を言われなかったので、アプリが目安を入れた
    public var isGuess: Bool

    public init(
        id: UUID = UUID(), kind: Kind, section: String = "", word: String = "", letters: Int = 0,
        isGuess: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.section = section
        self.word = word
        self.letters = letters
        self.isGuess = isGuess
    }

    /// 書きかけではなく、調べられる
    public var isComplete: Bool {
        switch kind {
        case .includes, .excludes: !SearchableText(word).isEmpty
        case .shorter, .longer: letters > 0
        case .lacksSection: !SearchableText(section).isEmpty
        }
    }

    /// 例: 考察が300文字未満
    public var title: String {
        let place = section.isEmpty ? "全体" : section
        return switch kind {
        case .includes: section.isEmpty ? "「\(word)」を含む" : "\(place)に「\(word)」を含む"
        case .excludes: section.isEmpty ? "「\(word)」を含まない" : "\(place)に「\(word)」を含まない"
        case .shorter: "\(place)が\(letters)文字未満"
        case .longer: "\(place)が\(letters)文字以上"
        case .lacksSection: "\(section)の見出しがない"
        }
    }
}

/// 絞り込みの結果
public struct FilterResult: Sendable, Equatable {
    /// 条件に合うレポート
    public var passing: Set<String> = []
    /// 見出しか文字が見つからず、合うかどうかを決められないレポート
    public var undecided: Set<String> = []
    /// 条件に合うレポートの、含むと言った言葉の箇所
    public var found = SearchResult()

    public init() {}
}

/// 条件の組み合わせ。何度行っても、同じ条件からは同じ結果になる
public struct ReportFilter: Hashable, Sendable {
    public var conditions: [Condition]
    /// どれか 1 つに合えばよい。そうでなければ、すべてに合うもの
    public var matchesAny: Bool

    public init(_ conditions: [Condition] = [], matchesAny: Bool = false) {
        self.conditions = conditions
        self.matchesAny = matchesAny
    }

    /// 書きかけの条件しかない
    public var isEmpty: Bool { !conditions.contains(where: \.isComplete) }

    /// 例: 考察が300文字未満・「センサー」を含む
    public var title: String {
        conditions.filter(\.isComplete).map(\.title).joined(separator: matchesAny ? "または" : "・")
    }

    /// - Parameter outlines: レポートごとの節
    /// - Throws: 途中でやめたときの `CancellationError`
    public func apply(
        to targets: [SearchTarget], outlines: [String: ReportOutline], limit: Int = ReportSearch.limit
    ) throws -> FilterResult {
        let conditions = conditions.filter(\.isComplete)
        var result = FilterResult()
        guard !conditions.isEmpty else { return result }
        for target in targets {
            try Task.checkCancellation()
            guard let outline = outlines[target.report] else { continue }
            let checks = conditions.map { Self.check($0, target: target, outline: outline) }
            // 決められない条件があっても、ほかの条件だけで決まることがある
            let decisive = matchesAny
            if checks.contains(where: { $0.verdict == decisive }) {
                if decisive { result.passing.insert(target.report) }
            } else if checks.contains(where: { $0.verdict == nil }) {
                result.undecided.insert(target.report)
            } else if !decisive {
                result.passing.insert(target.report)
            }
            guard result.passing.contains(target.report) else { continue }
            var seen: Set<Place> = []
            let places = checks.flatMap(\.places).filter { seen.insert($0).inserted }
                .sorted { ($0.page, $0.location) < ($1.page, $1.location) }
            for place in places {
                guard result.found.matches.count < limit else {
                    result.found.isTruncated = true
                    break
                }
                result.found.matches.append(Match(place: place, in: target.pages[place.page].string))
            }
        }
        return result
    }

    /// - Returns: `verdict` は、合うか。決められなければ `nil`
    private static func check(
        _ condition: Condition, target: SearchTarget, outline: ReportOutline
    ) -> (verdict: Bool?, places: [Place]) {
        // 画像だけのレポートを「短い」「書いていない」とみなさない
        guard outline.letters > 0 else { return (nil, []) }
        switch condition.kind {
        case .lacksSection:
            return (outline.sections(named: condition.section).isEmpty, [])
        case .shorter, .longer:
            guard let letters = outline.letters(in: condition.section) else { return (nil, []) }
            let isShort = letters < condition.letters
            return (condition.kind == .shorter ? isShort : !isShort, [])
        case .includes, .excludes:
            let sections = condition.section.isEmpty ? nil : outline.sections(named: condition.section)
            if let sections, sections.isEmpty { return (nil, []) }
            let word = SearchableText(condition.word)
            let places = target.pages.enumerated().flatMap { number, page in
                page.ranges(of: word).map {
                    Place(report: target.report, page: number, location: $0.lowerBound, length: $0.count)
                }
            }
            .filter { place in sections?.contains { $0.contains(place) } ?? true }
            return condition.kind == .includes ? (!places.isEmpty, places) : (places.isEmpty, [])
        }
    }

    /// 「短い」「長い」とだけ言われたときの、字数の目安。全員のうち、短いほうか長いほうの 4 分の 1 が入る数にする
    /// - Returns: 比べられるレポートが無ければ `nil`
    public static func suggestedLetters(
        for kind: Condition.Kind, section: String, in outlines: some Collection<ReportOutline>
    ) -> Int? {
        let letters = outlines.filter { $0.letters > 0 }.compactMap { $0.letters(in: section) }.sorted()
        guard !letters.isEmpty, kind.usesLetters else { return nil }
        let quarter = letters.count / 4
        // 直しやすいように 10 字ごとにする。端の 1 人は、必ず入る
        return kind == .shorter
            ? (letters[quarter] / 10 + 1) * 10 : max(letters[letters.count - 1 - quarter] / 10 * 10, 10)
    }
}
