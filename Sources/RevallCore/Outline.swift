import Foundation

/// 1 つのレポートの節と、その字数。見出しは行の形からの推測なので、見つからないことがある
public struct ReportOutline: Sendable {
    /// 見出しの次から、次の節の見出しの前まで
    struct Section: Sendable {
        let title: String
        let start: Position
        /// 含まない
        let end: Position
        /// 空白を除いた字数
        let letters: Int

        func contains(_ place: Place) -> Bool {
            let position = Position(page: place.page, location: place.location)
            return start <= position && position < end
        }
    }

    struct Position: Comparable, Sendable {
        let page: Int
        let location: Int

        static func < (left: Position, right: Position) -> Bool {
            (left.page, left.location) < (right.page, right.location)
        }
    }

    /// 空白を除いた、全体の字数
    public let letters: Int
    let sections: [Section]

    /// 見出し。同じものは 1 つにする
    public var titles: [String] {
        var seen: Set<String> = []
        return sections.map(\.title).filter { seen.insert($0).inserted }
    }

    public init(_ target: SearchTarget) {
        let pages = target.pages.map(\.string)
        /// 範囲の字数
        func count(from start: Position, to end: Position) -> Int {
            guard start < end else { return 0 }
            return (start.page...min(end.page, pages.count - 1)).reduce(0) { sum, page in
                let text = pages[page]
                let from = String.Index(utf16Offset: page == start.page ? start.location : 0, in: text)
                let to = page == end.page ? String.Index(utf16Offset: end.location, in: text) : text.endIndex
                return sum + text[from..<to].unicodeScalars.count { !$0.properties.isWhitespace }
            }
        }
        let last = Position(page: pages.count, location: 0)
        self.letters = pages.isEmpty ? 0 : count(from: Position(page: 0, location: 0), to: last)
        let headings = Heading.all(in: target)
        sections = headings.indices.map { index in
            let heading = headings[index]
            let start = Position(
                page: heading.place.page, location: heading.place.location + heading.place.length)
            let end =
                headings[(index + 1)...].first { Self.closes($0, heading) }
                .map { Position(page: $0.place.page, location: $0.place.location) } ?? last
            return Section(
                title: heading.title, start: start, end: end, letters: count(from: start, to: end))
        }
    }

    /// 次の見出しで、節が終わるか。節の中の小見出しや、番号を付けた箇条書きでは終わらない
    private static func closes(_ next: Heading, _ heading: Heading) -> Bool {
        if next.number.isEmpty { return true }
        if heading.number.isEmpty { return next.isCommon }
        return heading.number.lexicographicallyPrecedes(next.number.prefix(heading.number.count))
    }

    /// 見出しにこの言葉を含む節。「考察」で「結果と考察」も見つける
    func sections(named name: String) -> [Section] {
        let name = SearchableText(name)
        var found: [Section] = []
        for section in sections where !SearchableText(section.title).ranges(of: name).isEmpty {
            // 節の中の小見出しは、外側の節に含まれている
            if let outer = found.last, section.start < outer.end { continue }
            found.append(section)
        }
        return found
    }

    /// 節の字数。同じ名前の節がいくつもあれば、合わせて数える
    /// - Parameter section: 空なら全体
    /// - Returns: 見出しが見つからなければ `nil`
    public func letters(in section: String) -> Int? {
        guard !section.isEmpty else { return letters }
        let found = sections(named: section)
        return found.isEmpty ? nil : found.reduce(0) { $0 + $1.letters }
    }
}
