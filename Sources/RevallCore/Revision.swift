/// 前回の指摘が、修正版で直ったか
public enum ReviewState: String, Codable, Sendable {
    /// 指摘した言葉が、その場所から無くなった
    case fixed
    case remaining
    /// 前後の文が変わったか、場所が見つからず、決められない
    case needsCheck
}

/// 前回の 1 か所と、修正版でそれにあたる箇所
public struct ReviewSpot: Hashable, Sendable {
    public let before: Match
    /// 見つからなければ `nil`
    public let now: Match?
    public let state: ReviewState
}

/// 前回のレポートと修正版の本文を比べる
///
/// 同じ場所を、前後の文を手がかりに探す。言語モデルは使わない。
struct Revision {
    private let old: [SearchableText]
    private let new: [SearchableText]
    private let report: String
    private let before: JoinedPages
    private let after: JoinedPages

    /// - Parameter report: 修正版のパス
    init(from old: [SearchableText], to new: [SearchableText], report: String) {
        self.old = old
        self.new = new
        self.report = report
        before = JoinedPages(old)
        after = JoinedPages(new)
    }

    /// - Parameter comment: 指摘の文。指摘した言葉が入っていれば、言葉づかいの指摘とみなす
    func check(_ place: Place, comment: String) -> ReviewSpot {
        let was = Match(place: place, in: old[place.page].string)
        guard let range = before.range(of: place) else {
            return ReviewSpot(before: was, now: nil, state: .needsCheck)
        }
        let hit = before.folded[range]
        let isAboutWording = !SearchableText(comment).folded[...].positions(of: hit).isEmpty
        guard let found = locate(range) else {
            let isGone = after.folded[...].positions(of: hit).isEmpty
            return ReviewSpot(before: was, now: nil, state: isGone && isAboutWording ? .fixed : .needsCheck)
        }
        let text = after.folded[found]
        let state: ReviewState
        if text.elementsEqual(hit) {
            state = isAboutWording || isUntouched(around: range, at: found) ? .remaining : .needsCheck
        } else {
            // 「センサ」が「センサー」になったときのように、前の言葉を含むだけのものは決めつけない
            state = isAboutWording && text.positions(of: hit).isEmpty ? .fixed : .needsCheck
        }
        // 言葉ごと消えたときは、その前の文を見せる
        let shown = found.isEmpty ? max(0, found.lowerBound - 6)..<found.lowerBound : found
        let now = after.place(of: shown, in: report).map { Match(place: $0, in: new[$0.page].string) }
        return ReviewSpot(before: was, now: now, state: state)
    }

    /// 前後の文に挟まれた範囲。文が変わっていることもあるので、長い手がかりから順に試す
    private func locate(_ range: Range<Int>) -> Range<Int>? {
        let lengths = [16, 8, 4]
        let pairs = lengths.flatMap { left in lengths.map { (left, $0) } }
            .sorted { $0.0 + $0.1 > $1.0 + $1.1 }
        for (left, right) in pairs {
            let head = before.folded[max(0, range.lowerBound - left)..<range.lowerBound]
            let tail = before.folded[range.upperBound..<min(before.folded.count, range.upperBound + right)]
            let starts = head.isEmpty ? [0] : after.folded[...].positions(of: head).map { $0 + head.count }
            let ends = tail.isEmpty ? [after.folded.count] : after.folded[...].positions(of: tail)
            // 短い手がかりは、離れた別の文にも当たりやすい
            let widest = min(left, right) > 4 ? range.count * 2 + 20 : range.count + 8
            let found = starts.compactMap { start in
                ends.first { $0 >= start }.flatMap { $0 - start <= widest ? start..<$0 : nil }
            }
            // 同じ文が何度も出るときは、元の位置に近いものを選ぶ
            let closest = found.min {
                abs($0.lowerBound - range.lowerBound) < abs($1.lowerBound - range.lowerBound)
            }
            if let closest { return closest }
        }
        return nil
    }

    /// 前後の文も、前回のまま変わっていない
    private func isUntouched(around range: Range<Int>, at found: Range<Int>) -> Bool {
        let width = 60
        func surroundings(_ text: [UInt32], _ range: Range<Int>) -> ArraySlice<UInt32> {
            text[max(0, range.lowerBound - width)..<min(text.count, range.upperBound + width)]
        }
        return surroundings(before.folded, range).elementsEqual(surroundings(after.folded, found))
    }
}

/// ページの切れ目をなくして、つなげた文字。直すと行やページがずれるため
private struct JoinedPages {
    private(set) var folded: [UInt32] = []
    private var origins: [(page: Int, start: Int, end: Int)] = []

    init(_ pages: [SearchableText]) {
        for (number, page) in pages.enumerated() {
            folded += page.folded
            origins += zip(page.starts, page.ends).map { (number, $0, $1) }
        }
    }

    func range(of place: Place) -> Range<Int>? {
        let end = place.location + place.length
        let inside = origins.indices.filter {
            origins[$0].page == place.page && origins[$0].start >= place.location && origins[$0].end <= end
        }
        guard let first = inside.first, let last = inside.last else { return nil }
        return first..<(last + 1)
    }

    /// 2 ページにまたがるときは、始めのページの分だけを指す
    func place(of range: Range<Int>, in report: String) -> Place? {
        guard let first = origins[range].first,
            let last = origins[range].last(where: { $0.page == first.page })
        else { return nil }
        return Place(
            report: report, page: first.page, location: first.start, length: last.end - first.start)
    }
}

extension ArraySlice<UInt32> {
    /// 同じ並びが始まる、すべての位置。重なりも数える
    fileprivate func positions(of needle: ArraySlice<UInt32>) -> [Int] {
        guard let first = needle.first, needle.count <= count else { return [] }
        return (startIndex...(endIndex - needle.count)).filter {
            self[$0] == first && self[$0..<($0 + needle.count)].elementsEqual(needle)
        }
    }
}
