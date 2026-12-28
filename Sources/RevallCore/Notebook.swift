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
}

/// 1 つのフォルダに付けた、すべての指摘
public struct Notebook: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public private(set) var version = currentVersion
    public var findings: [Finding] = []

    public init() {}

    /// 番号はレポートごとに 1 から振る。同じ指摘は、何か所にあっても同じ番号にする
    public func numbered(for report: String) -> [NumberedTarget] {
        let here = findings.map { $0.targets.filter { $0.place.report == report } }.filter { !$0.isEmpty }
        return here.enumerated().flatMap { index, targets in
            targets.map { NumberedTarget(number: index + 1, target: $0) }
        }
    }
}
