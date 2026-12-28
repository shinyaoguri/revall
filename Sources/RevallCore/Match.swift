import Foundation

/// レポートの中の位置
public struct Place: Hashable, Codable, Sendable {
    /// 選んだフォルダからの相対パス
    public let report: String
    /// 0 から数える
    public let page: Int
    /// ページの文字の何番目 (UTF-16) か
    public let location: Int
    public let length: Int

    public init(report: String, page: Int, location: Int, length: Int) {
        self.report = report
        self.page = page
        self.location = location
        self.length = length
    }

    /// レポートの先頭。どの文字も指さない
    public static func top(of report: String) -> Place {
        Place(report: report, page: 0, location: 0, length: 0)
    }
}

/// 見つかった箇所と、前後の文
public struct Match: Identifiable, Hashable, Sendable {
    public let place: Place
    public let before: String
    public let hit: String
    public let after: String

    public var id: Place { place }

    /// かぎかっこの中にある。引用や書名かもしれない
    public var isQuoted: Bool {
        guard let open = before.lastIndex(of: "「"), let close = after.firstIndex(of: "」") else {
            return false
        }
        return !before[open...].contains("」") && !after[..<close].contains("「")
    }

    /// 前後に見せる文字の数
    private static let context = 28

    public init(place: Place, in page: String) {
        self.place = place
        let start = String.Index(utf16Offset: place.location, in: page)
        let end = String.Index(utf16Offset: place.location + place.length, in: page)
        let left = page.index(start, offsetBy: -Self.context, limitedBy: page.startIndex) ?? page.startIndex
        let right = page.index(end, offsetBy: Self.context, limitedBy: page.endIndex) ?? page.endIndex
        var before = page[left..<start]
        // 同じ文の中だけを見せる
        if let stop = before.lastIndex(of: "。") { before = before[before.index(after: stop)...] }
        var after = page[end..<right]
        if let stop = after.firstIndex(of: "。") { after = after[...stop] }
        self.before = Self.oneLine(before)
        hit = Self.oneLine(page[start..<end])
        self.after = Self.oneLine(after)
    }

    private static func oneLine(_ text: Substring) -> String {
        String(text.filter { !$0.isNewline })
    }
}

/// 検索にかける 1 つのレポート
public struct SearchTarget: Sendable {
    public let report: String
    public let pages: [SearchableText]

    public init(report: String, pages: [SearchableText]) {
        self.report = report
        self.pages = pages
    }
}

public struct SearchResult: Sendable, Equatable {
    public var matches: [Match] = []
    /// 多すぎて途中で打ち切った
    public var isTruncated = false

    public init() {}
}

public enum ReportSearch {
    /// これより多いと、確かめてから付けることができない
    public static let limit = 2_000

    /// - Throws: 途中でやめたときの `CancellationError`
    public static func search(
        _ query: String, in targets: [SearchTarget], limit: Int = limit
    ) throws -> SearchResult {
        let needle = SearchableText(query)
        var result = SearchResult()
        guard !needle.isEmpty else { return result }
        for target in targets {
            try Task.checkCancellation()
            for (number, page) in target.pages.enumerated() {
                for range in page.ranges(of: needle) {
                    guard result.matches.count < limit else {
                        result.isTruncated = true
                        return result
                    }
                    let place = Place(
                        report: target.report, page: number, location: range.lowerBound, length: range.count)
                    result.matches.append(Match(place: place, in: page.string))
                }
            }
        }
        return result
    }
}
