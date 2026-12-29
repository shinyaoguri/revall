/// レポートを山に分けた様子。はじめはフォルダごとに分かれ、手で変えた分だけを持つ
public struct Arrangement: Codable, Equatable, Sendable {
    /// どのフォルダにも入っていないレポートの山
    public static let unsorted = ""

    /// 手で作った山。作った順
    public private(set) var added: [String] = []
    /// 動かしたレポートと、動かした先
    private var moved: [String: String] = [:]

    public init() {}

    public func pile(of report: String, folder: String?) -> String {
        moved[report] ?? folder ?? Self.unsorted
    }

    /// 元のフォルダの山へ戻したときは、動かさなかったことにする
    public mutating func move(_ report: String, folder: String?, to pile: String) {
        moved[report] = pile == (folder ?? Self.unsorted) ? nil : pile
    }

    /// 空の山を作る。名前が空なら「新規グループ」とし、同じ名前があれば後ろに番号を付ける
    /// - Returns: 付けた名前
    public mutating func add(_ name: String, avoiding taken: [String]) -> String {
        let base = name.isEmpty ? "新規グループ" : name
        var candidate = base
        var number = 2
        while taken.contains(candidate) || added.contains(candidate) {
            candidate = "\(base) \(number)"
            number += 1
        }
        added.append(candidate)
        return candidate
    }

    /// 手で作った山の名前を変える。空の名前と、すでにある名前にはしない
    /// - Returns: 変えられたか
    public mutating func rename(_ pile: String, to name: String, avoiding taken: [String]) -> Bool {
        guard let index = added.firstIndex(of: pile), name != Self.unsorted, !taken.contains(name),
            !added.contains(name)
        else { return false }
        added[index] = name
        for (report, place) in moved where place == pile { moved[report] = name }
        return true
    }

    /// 手で作った山をなくす。中のレポートは、元のフォルダの山へ戻る
    public mutating func remove(_ pile: String) {
        added.removeAll { $0 == pile }
        moved = moved.filter { $0.value != pile }
    }
}
