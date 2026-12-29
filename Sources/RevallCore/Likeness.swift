import Foundation

/// レポートどうしの、使っている言葉の近さ。0 から 1
struct Likeness {
    let count: Int
    /// `count` × `count`
    private var values: [Double]

    /// 多くのレポートに出てくる言葉ほど軽くみる (TF-IDF のコサイン類似度)
    init(_ reports: [[String: Int]]) throws {
        count = reports.count
        values = Array(repeating: 0, count: count * count)
        let holders = reports.reduce(into: [String: Int]()) { holders, features in
            for word in features.keys { holders[word, default: 0] += 1 }
        }
        // 足す順が変わると端数が変わり、同じレポートから違う案ができる
        let shared = holders.filter { (2..<count).contains($0.value) }.keys.sorted()
        let index = Dictionary(uniqueKeysWithValues: shared.enumerated().map { ($1, $0) })
        var uses: [[(report: Int, weight: Double)]] = Array(repeating: [], count: shared.count)
        for (report, features) in reports.enumerated() {
            for (word, times) in features {
                guard let number = index[word], let spread = holders[word] else { continue }
                let weight = (1 + log(Double(times))) * log(Double(count) / Double(spread))
                uses[number].append((report, weight))
            }
        }
        var lengths = Array(repeating: 0.0, count: count)
        for use in uses.joined() { lengths[use.report] += use.weight * use.weight }
        lengths = lengths.map { $0.squareRoot() }
        for use in uses {
            try Task.checkCancellation()
            for (position, one) in use.enumerated() {
                let weight = one.weight / lengths[one.report]
                for other in use[(position + 1)...] {
                    values[one.report * count + other.report] += weight * other.weight / lengths[other.report]
                }
            }
        }
        for one in 0..<count {
            for other in 0..<one { values[one * count + other] = values[other * count + one] }
        }
    }

    subscript(one: Int, other: Int) -> Double { values[one * count + other] }

    /// 近いものから順にまとめ、集まりが `limit` 個から 2 個になるまでの、それぞれの分け方を返す
    ///
    /// 集まりどうしの近さは、中のレポートどうしの近さの平均とする。
    func cuts(atMost limit: Int) throws -> [[[Int]]] {
        var near = self
        var alive = Array(0..<count)
        var members = alive.map { [$0] }
        func nearest(to one: Int) -> Int {
            var best = -1
            for other in alive where other != one && (best < 0 || near[one, other] > near[one, best]) {
                best = other
            }
            return best
        }
        guard count >= 2 else { return [] }
        var partner = alive.map(nearest)
        var cuts: [[[Int]]] = []
        while true {
            try Task.checkCancellation()
            if alive.count <= limit { cuts.append(alive.map { members[$0] }) }
            guard alive.count > 2 else { return cuts }
            var closest = alive[0]
            for one in alive where near[one, partner[one]] > near[closest, partner[closest]] { closest = one }
            let kept = min(closest, partner[closest])
            let gone = max(closest, partner[closest])
            alive.removeAll { $0 == gone }
            let (keptSize, goneSize) = (Double(members[kept].count), Double(members[gone].count))
            for other in alive where other != kept {
                let mean =
                    (near[kept, other] * keptSize + near[gone, other] * goneSize) / (keptSize + goneSize)
                near.values[kept * count + other] = mean
                near.values[other * count + kept] = mean
            }
            members[kept] += members[gone]
            // 平均した近さは元の近い方を超えないので、相手が消えたものだけ選び直せばよい
            for one in alive where one == kept || partner[one] == kept || partner[one] == gone {
                partner[one] = nearest(to: one)
            }
        }
    }

    /// 山から、ほかの山にも同じくらい近いレポートを外す
    /// - Returns: 残った山と、分け方のはっきりさ (シルエット係数の平均)
    func trim(
        _ groups: [[Int]], leastFit: Double, smallest: Int
    ) -> (kept: [[Int]], clearness: Double) {
        var total = 0.0
        let kept = groups.indices.map { index in
            groups[index].filter { report in
                let own =
                    groups[index].reduce(0) { $0 + (report == $1 ? 0 : self[report, $1]) }
                    / Double(groups[index].count - 1)
                var other = 0.0
                for (number, group) in groups.enumerated() where number != index {
                    other = max(other, group.reduce(0) { $0 + self[report, $1] } / Double(group.count))
                }
                let fit = (own - other) / max(own, other, .leastNormalMagnitude)
                total += fit
                return fit >= leastFit
            }
        }
        return (kept.filter { $0.count >= smallest }, total / Double(count))
    }
}
