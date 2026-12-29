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

    /// 例: 2ページ（2か所）、4ページ
    public var pages: String {
        Dictionary(grouping: targets, by: \.place.page).sorted { $0.key < $1.key }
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

    public init() {}

    private enum CodingKeys: CodingKey { case version, findings, piles, issued }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        version = try values.decode(Int.self, forKey: .version)
        findings = try values.decode([Finding].self, forKey: .findings)
        piles = try values.decodeIfPresent(Arrangement.self, forKey: .piles) ?? Arrangement()
        issued = try values.decodeIfPresent([String: [String: Int]].self, forKey: .issued) ?? [:]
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

    public func numbered(for report: String) -> [NumberedTarget] {
        items(for: report).flatMap { item in
            item.targets.map { NumberedTarget(number: item.number, target: $0) }
        }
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
