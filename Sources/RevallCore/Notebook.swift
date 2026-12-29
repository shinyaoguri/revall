import Foundation

/// 指摘を付けた 1 か所
public struct FindingTarget: Codable, Hashable, Sendable {
    public let place: Place
    /// 付けたときの PDF の指紋。違う PDF に差し替わると、位置が合わなくなる
    public let digest: String
    /// 付けたときの文字
    public let hit: String

    public init(place: Place, digest: String, hit: String) {
        self.place = place
        self.digest = digest
        self.hit = hit
    }
}

/// 1 つの指摘と、付けたすべての箇所
public struct Finding: Codable, Identifiable, Hashable, Sendable {
    public let id: UUID
    public let text: String
    /// 箇所を探した言葉
    public let query: String
    public let targets: [FindingTarget]

    public init(id: UUID = UUID(), text: String, query: String, targets: [FindingTarget]) {
        self.id = id
        self.text = text
        self.query = query
        self.targets = targets
    }
}

/// 紙面に書く番号と、その箇所
public struct NumberedTarget: Hashable, Sendable {
    public let number: Int
    public let target: FindingTarget

    public init(number: Int, target: FindingTarget) {
        self.number = number
        self.target = target
    }
}

/// 1 つのレポートに付けた 1 つの指摘
public struct ReturnItem: Hashable, Sendable {
    public let number: Int
    public let text: String
    public let targets: [FindingTarget]

    public init(number: Int, text: String, targets: [FindingTarget]) {
        self.number = number
        self.text = text
        self.targets = targets
    }

    /// 例: 2ページ（2か所）、4ページ。場所の分からないものだけなら「レポート全体」
    public var pages: String {
        let targets = targets.filter { $0.place.length > 0 }
        guard !targets.isEmpty else { return "レポート全体" }
        return Dictionary(grouping: targets, by: \.place.page).sorted { $0.key < $1.key }
            .map { "\($0.key + 1)ページ" + ($0.value.count > 1 ? "（\($0.value.count)か所）" : "") }
            .joined(separator: "、")
    }
}

/// 1 つのフォルダに付けた、すべての指摘と山の分け方
public struct Notebook: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public private(set) var version = currentVersion
    public var findings: [Finding] = []
    /// レポートの山の分け方
    public var piles = Arrangement()
    /// 学生に返した番号。レポートごとに、指摘の ID と番号を持つ
    ///
    /// 返した後に指摘を取り消しても残し、同じ番号を別の指摘に使わない。
    private var issued: [String: [String: Int]] = [:]
    /// 前回のレポートのフォルダ。このフォルダからの相対パス
    public private(set) var previous: String?
    /// 前回のフォルダごとに、指摘が直ったかを人が決めた結果。決めていないものは持たない
    private var reviews: [String: [String: ReviewState]] = [:]

    public init() {}

    private enum CodingKeys: CodingKey { case version, findings, piles, issued, previous, reviews }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        findings = try values.decode([Finding].self, forKey: .findings)
        piles = try values.decodeIfPresent(Arrangement.self, forKey: .piles) ?? Arrangement()
        issued = try values.decodeIfPresent([String: [String: Int]].self, forKey: .issued) ?? [:]
        previous = try values.decodeIfPresent(String.self, forKey: .previous)
        reviews = try values.decodeIfPresent([String: [String: ReviewState]].self, forKey: .reviews) ?? [:]
    }

    private func numbering(for report: String) -> [(finding: Finding.ID, item: ReturnItem)] {
        let fixed = issued[report] ?? [:]
        var next = (fixed.values.max() ?? 0) + 1
        var items: [(finding: Finding.ID, item: ReturnItem)] = []
        for finding in findings {
            let targets = finding.targets.filter { $0.place.report == report }
            guard !targets.isEmpty else { continue }
            let number = fixed[finding.id.uuidString] ?? next
            if number == next { next += 1 }
            items.append((finding.id, ReturnItem(number: number, text: finding.text, targets: targets)))
        }
        return items.sorted { $0.item.number < $1.item.number }
    }

    /// 番号はレポートごとに 1 から振る。同じ指摘は、何か所にあっても同じ番号にする
    public func items(for report: String) -> [ReturnItem] { numbering(for: report).map(\.item) }

    /// レポートに付けた指摘と、その番号
    func numberedFindings(for report: String) -> [(finding: Finding, number: Int)] {
        let known = Dictionary(uniqueKeysWithValues: findings.map { ($0.id, $0) })
        return numbering(for: report).compactMap { id, item in known[id].map { ($0, item.number) } }
    }

    public func numbered(for report: String) -> [NumberedTarget] {
        items(for: report).flatMap { item in
            item.targets.map { NumberedTarget(number: item.number, target: $0) }
        }
    }

    /// 比べる相手を決める。やめたり替えたりしても、決めた結果は残り、選び直せば戻る
    public mutating func link(previous path: String?) { previous = path }

    private var decided: [String: ReviewState] { reviews[previous ?? ""] ?? [:] }

    /// 人が決めた結果。決めていなければ、アプリの見分けた結果
    public func state(of item: ReviewItem) -> ReviewState { decided[item.id] ?? item.state }
    public func isDecided(_ item: ReviewItem) -> Bool { decided[item.id] != nil }

    /// - Parameter state: `nil` なら、アプリの見分けた結果に戻す
    public mutating func decide(_ state: ReviewState?, for items: [ReviewItem]) {
        for item in items {
            reviews[previous ?? "", default: [:]][item.id] = state
            // 直ったことにしたものは、引き継いでいれば外す
            if self.state(of: item) != .remaining { drop(item) }
        }
    }

    private mutating func drop(_ item: ReviewItem) {
        findings = findings.compactMap { finding in
            guard finding.id == item.finding.id else { return finding }
            let targets = finding.targets.filter { $0.place.report != item.report }
            guard !targets.isEmpty else { return nil }
            return Finding(id: finding.id, text: finding.text, query: finding.query, targets: targets)
        }
    }

    /// 前回の指摘を、同じ番号のまま今回のレポートにも付ける。すでに引き継いだものは変えない
    public mutating func carry(_ items: [ReviewItem]) {
        for item in items where !hasCarried(item) {
            // 直っていない箇所だけを引き継ぐ。人が「未修正」にしただけなら、分かっている箇所をすべて使う
            let remaining = item.spots.filter { $0.state == .remaining }
            var targets = (remaining.isEmpty ? item.spots : remaining).compactMap(\.now).map {
                FindingTarget(place: $0.place, digest: item.digest, hit: $0.hit)
            }
            // 場所が分からなくても、一覧には載せる
            if targets.isEmpty {
                targets = [FindingTarget(place: .top(of: item.report), digest: item.digest, hit: "")]
            }
            if let index = findings.firstIndex(where: { $0.id == item.finding.id }) {
                let known = findings[index]
                findings[index] = Finding(
                    id: known.id, text: known.text, query: known.query, targets: known.targets + targets)
            } else {
                findings.append(
                    Finding(
                        id: item.finding.id, text: item.finding.text, query: item.finding.query,
                        targets: targets))
            }
            if issued[item.report]?.values.contains(item.number) != true {
                issued[item.report, default: [:]][item.finding.id.uuidString] = item.number
            }
        }
    }

    public func hasCarried(_ item: ReviewItem) -> Bool {
        findings.first { $0.id == item.finding.id }?.targets.contains { $0.place.report == item.report }
            ?? false
    }

    /// 学生に返したレポートの番号を、これから変わらないようにする
    public mutating func issue(_ reports: [String]) {
        for report in reports {
            for (finding, item) in numbering(for: report) {
                issued[report, default: [:]][finding.uuidString] = item.number
            }
        }
    }
}
