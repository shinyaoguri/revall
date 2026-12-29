import Foundation

/// レポートを、使っている言葉の近さで山に分けた案
///
/// 言語モデルを使わず、言葉の数だけで比べる。同じレポートからは、いつも同じ案になる。
public struct Grouping: Sendable {
    /// 案の中の、1 つの山
    public struct Pile: Equatable, Sendable {
        public let reports: [String]
        /// ほかの山より多くのレポートに出てくる言葉。違いの大きい順
        public let words: [String]

        /// 言葉から付けた名前。言葉が無ければ空
        public var name: String { words.prefix(2).joined(separator: "・") }
    }

    /// 山の数を決めたときの分け方
    public struct Option: Sendable {
        /// レポートの多い順
        public let piles: [Pile]
        /// どの山とも似ていないか、文字が無いレポート
        public let rest: [String]
        /// 山の中の近さが、ほかの山との近さをどれだけ上回るか。0 から 1
        let clearness: Double

        /// 山どうしの違いが小さく、分け方があてにならない
        public var isVague: Bool { clearness < 0.35 }
    }

    /// これより少ないと、分けても見やすくならない
    public static let minimumReports = 6
    private static let mostPiles = 12
    /// 山との近さがこれより低いレポートは、無理に入れない
    private static let leastFit = 0.15

    /// 山の少ない順。空にはならない
    public let options: [Option]
    /// 初めに見せる案の番号
    public let recommended: Int

    /// - Returns: 分けられなければ `nil`
    /// - Throws: 途中でやめたときの `CancellationError`
    public static func make(_ targets: [SearchTarget]) throws -> Grouping? {
        let vocabularies = try targets.map { target in
            try Task.checkCancellation()
            return Vocabulary(target.pages)
        }
        let readable = targets.indices.filter { !vocabularies[$0].features.isEmpty }
        guard readable.count >= minimumReports else { return nil }
        let likeness = try Likeness(readable.map { vocabularies[$0].features })
        // 大人数では、数人だけの集まりを山にしない
        let smallest = max(2, min(5, readable.count / 20))

        var best: [Int: (groups: [[Int]], clearness: Double)] = [:]
        for cut in try likeness.cuts(atMost: 40) {
            try Task.checkCancellation()
            let groups = cut.filter { $0.count >= smallest }
            guard (2...mostPiles).contains(groups.count) else { continue }
            let (kept, clearness) = likeness.trim(groups, leastFit: leastFit, smallest: smallest)
            guard kept.count >= 2, clearness > best[kept.count]?.clearness ?? 0 else { continue }
            best[kept.count] = (kept, clearness)
        }
        guard let clearest = best.values.map(\.clearness).max() else { return nil }

        let order = best.keys.sorted()
        let words = readable.map { vocabularies[$0].words }
        let options = order.compactMap { best[$0] }.map { groups, clearness in
            let sorted = groups.map { $0.sorted() }.sorted { ($1.count, $0[0]) < ($0.count, $1[0]) }
            let names = distinctiveWords(of: sorted, in: words)
            let piles = zip(sorted, names).map { group, words in
                Pile(reports: group.map { targets[readable[$0]].report }, words: words)
            }
            let placed = Set(piles.flatMap(\.reports))
            let rest = targets.map(\.report).filter { !placed.contains($0) }
            return Option(piles: piles, rest: rest, clearness: clearness)
        }
        // 違うテーマが混ざった山より、分かれすぎた山のほうが直しやすいので、差が小さければ多いほうにする
        let recommended = options.lastIndex { $0.clearness >= clearest * 0.9 } ?? 0
        return Grouping(options: options, recommended: recommended)
    }

    /// 山ごとに、中の多くが使い、外ではあまり使わない言葉
    private static func distinctiveWords(of groups: [[Int]], in words: [[String: String]]) -> [[String]] {
        func count(_ reports: some Sequence<Int>) -> [String: Int] {
            reports.reduce(into: [:]) { counts, report in
                for word in words[report].keys { counts[word, default: 0] += 1 }
            }
        }
        let everywhere = count(words.indices)
        return groups.map { group in
            let inside = count(group)
            let ranked = inside.compactMap { word, reports -> (word: String, score: Double)? in
                let share = Double(reports) / Double(group.count)
                let others = Double(everywhere[word, default: 0] - reports)
                let outside = others / Double(max(words.count - group.count, 1))
                guard reports >= 2, share >= 0.3, share > outside else { return nil }
                return (word, share * log((share + 0.05) / (outside + 0.05)))
            }
            .sorted { ($1.score, $0.word) < ($0.score, $1.word) }
            var chosen: [String] = []
            for (word, _) in ranked where chosen.count < 4 {
                // 「超音波」と「超音波式」のように、片方がもう片方を含む言葉は並べない
                if !chosen.contains(where: { $0.contains(word) || word.contains($0) }) { chosen.append(word) }
            }
            return chosen.map { word in group.lazy.compactMap { words[$0][word] }.first ?? word }
        }
    }
}
