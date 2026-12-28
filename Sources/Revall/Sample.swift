import RevallDesign

/// 見本のデータ。名前も文章も、すべて架空
struct SampleMatch: Identifiable, Hashable {
    let id: Int
    let before: String
    let hit = "センサー"
    let after: String
    let page: Int
}

struct SampleStudent: Identifiable {
    /// 学籍番号
    let id: String
    let name: String
    let matches: [SampleMatch]
}

enum Sample {
    static let students = [
        SampleStudent(
            id: "K26001", name: "青木 さくら",
            matches: [
                SampleMatch(id: 1, before: "距離を測る", after: "を台車の前面に取り付けた。", page: 2),
                SampleMatch(id: 2, before: "", after: "の値は10回の平均を用いた。", page: 4),
            ]),
        SampleStudent(
            id: "K26002", name: "石田 蓮",
            matches: [SampleMatch(id: 3, before: "本実験では温度", after: "を3種類比較する。", page: 1)]),
        SampleStudent(
            id: "K26003", name: "上田 美月",
            matches: [SampleMatch(id: 4, before: "", after: "から得た値をグラフに示す。", page: 3)]),
        SampleStudent(
            id: "K26004", name: "大野 陽太",
            matches: [
                SampleMatch(id: 5, before: "光", after: "の応答は想定より遅かった。", page: 2),
                SampleMatch(id: 6, before: "メーカーの資料では「光", after: "」と表記されている。", page: 6),
            ]),
    ]

    /// 引用の中の 1 件は、最初から対象に入れない
    static let checked: Set<Int> = [1, 2, 3, 4, 5]

    static func count(of checked: Set<Int>) -> SelectionCount {
        let people = students.filter { $0.matches.contains { checked.contains($0.id) } }
        return SelectionCount(people: people.count, places: checked.count)
    }
}
