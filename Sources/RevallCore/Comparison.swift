import Foundation

/// 比べるレポート 1 つ
public struct ReviewSource: Sendable {
    public let id: String
    public let fileName: String
    public let student: Student?
    public let digest: String
    public let pages: [SearchableText]

    public init(id: String, fileName: String, student: Student?, digest: String, pages: [SearchableText]) {
        self.id = id
        self.fileName = fileName
        self.student = student
        self.digest = digest
        self.pages = pages
    }
}

/// 1 人に付けた前回の 1 つの指摘と、修正版での様子
public struct ReviewItem: Identifiable, Hashable, Sendable {
    public let finding: Finding
    /// 前回の番号
    public let number: Int
    /// 前回のレポート
    public let previous: String
    /// 修正版のレポートと、その中身の指紋
    public let report: String
    public let digest: String
    public let spots: [ReviewSpot]

    public var id: String { "\(finding.id.uuidString)/\(previous)" }

    /// 1 か所でも残っていれば未修正、決められない箇所があれば要確認
    public var state: ReviewState {
        if spots.contains(where: { $0.state == .remaining }) { return .remaining }
        return !spots.isEmpty && spots.allSatisfy { $0.state == .fixed } ? .fixed : .needsCheck
    }
}

/// 前回のフォルダと、修正版のフォルダを比べた結果
public struct Comparison: Sendable {
    /// 前回のレポートの順。同じレポートの中では番号の順
    public private(set) var items: [ReviewItem] = []
    /// 前回は指摘があり、今回は見つからないレポート
    public private(set) var missing: [String] = []

    /// - Throws: 途中でやめたときの `CancellationError`
    public init(previous: [ReviewSource], notebook: Notebook, current: [ReviewSource]) throws {
        let revisions = Revisions(current)
        for old in previous {
            try Task.checkCancellation()
            let findings = notebook.numberedFindings(for: old.id)
            guard !findings.isEmpty else { continue }
            // 1 人が複数の PDF を出していれば、それぞれと比べて、一番よく見つかるものを選ぶ
            let results = revisions.candidates(for: old).map { new in
                Self.review(old, findings: findings, in: new)
            }
            let best = results.enumerated().max { one, other in
                (Self.found(one.element), other.offset) < (Self.found(other.element), one.offset)
            }
            if let best { items += best.element } else { missing.append(old.id) }
        }
    }

    private static func found(_ items: [ReviewItem]) -> Int { items.flatMap(\.spots).count { $0.now != nil } }

    private static func review(
        _ old: ReviewSource, findings: [(finding: Finding, number: Int)], in new: ReviewSource
    ) -> [ReviewItem] {
        let revision = Revision(from: old.pages, to: new.pages, report: new.id)
        return findings.map { finding, number in
            // 前回の PDF が差し替わっていると、位置が合わない
            let targets = finding.targets.filter {
                $0.place.report == old.id && $0.digest == old.digest && $0.place.length > 0
                    && old.pages.indices.contains($0.place.page)
            }
            return ReviewItem(
                finding: finding, number: number, previous: old.id, report: new.id, digest: new.digest,
                spots: targets.map { revision.check($0.place, comment: finding.text) })
        }
    }
}

/// 学籍番号、氏名、ファイルの順に手がかりを使って、同じ人の修正版を探す
private struct Revisions {
    private var byNumber: [String: [ReviewSource]] = [:]
    private var byName: [String: [ReviewSource]] = [:]
    private var byPath: [String: ReviewSource] = [:]

    init(_ reports: [ReviewSource]) {
        for report in reports {
            byPath[report.id] = report
            guard let student = report.student else { continue }
            if let key = Self.key(student.number) { byNumber[key, default: []].append(report) }
            if let key = Self.key(student.name) { byName[key, default: []].append(report) }
        }
    }

    /// 同じファイル名のものを先にする
    func candidates(for old: ReviewSource) -> [ReviewSource] {
        let found = matches(for: old)
        return found.filter { $0.fileName == old.fileName } + found.filter { $0.fileName != old.fileName }
    }

    private func matches(for old: ReviewSource) -> [ReviewSource] {
        let number = old.student.flatMap { Self.key($0.number) }
        if let number, let found = byNumber[number] { return found }
        // 同姓同名の別の人を、番号が違うのに結びつけない
        func mayBeSame(_ new: ReviewSource) -> Bool {
            guard let number, let other = new.student.flatMap({ Self.key($0.number) }) else { return true }
            return number == other
        }
        if let name = old.student.flatMap({ Self.key($0.name) }), let found = byName[name] {
            let same = found.filter(mayBeSame)
            if !same.isEmpty { return same }
        }
        guard let same = byPath[old.id], old.student == nil || same.student == nil else { return [] }
        return [same]
    }

    /// 全角と半角、空白の違いを無くす
    private static func key(_ text: String) -> String? {
        let key = text.precomposedStringWithCompatibilityMapping.lowercased().filter { !$0.isWhitespace }
        return key.isEmpty ? nil : key
    }
}
