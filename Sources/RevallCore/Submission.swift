import Foundation

/// 授業支援システム (Moodle) からまとめてダウンロードした提出物の、フォルダかファイルの名前
///
/// 「学籍番号 氏名_受付番号_assignsubmission_file」の形で、学生ごとに 1 つある。
public struct Submission: Equatable, Sendable {
    public let student: Student?
    /// 同じ人の提出物に共通する、名前の始めの部分
    public let owner: String

    /// - Returns: この形の名前でなければ `nil`
    public init?(_ name: String) {
        // Mac のファイル名は、濁点が離れていることがある
        let name = name.precomposedStringWithCanonicalMapping
        guard let match = name.wholeMatch(of: /(.+?)_([0-9]+)_assignsubmission_.*/) else { return nil }
        student = Student(fullName: String(match.1))
        owner = "\(match.1)_\(match.2)"
    }
}
