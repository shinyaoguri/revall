import Testing

@testable import RevallCore

@Suite struct GroupingTests {
    /// 架空のレポートに使う、テーマごとの文と、どのテーマにも出てくる文
    private static let themes: [(name: String, lines: [String])] = [
        (
            "距離",
            [
                "超音波センサーで人までの距離を測り、近づくとモーターが回る。", "距離が短くなると、サーボモーターの角度を変えた。",
                "黒い布では反射が弱く、超音波の値が乱れた。", "測った距離と実際の距離の誤差を調べた。",
                "反射した超音波が壁に当たり、誤って検出した。", "モーターの電源を分けると、距離の乱れが減った。",
            ]
        ),
        (
            "光",
            [
                "LEDを円形に並べ、時刻に合わせて点灯させた。", "部屋の照度を読み取り、LEDの明るさを調整した。",
                "影の形が出るように、光源と壁の間隔を変えた。", "白い紙で光を拡散させると、LEDの粒が見えなくなった。",
                "夕方に照度が下がり、照明が電球色に変わる。", "点灯の間隔を短くすると、照明のちらつきが消えた。",
            ]
        ),
        (
            "植物",
            [
                "鉢の土に水分センサを差し、ポンプで水をやる。", "植物の葉の色を撮影し、成長を記録した。",
                "土の水分が下がる速さは、気温と湿度で変わった。", "水やりを減らすと、植物の葉がしおれた。",
                "ポンプの水量が多く、鉢の底から水があふれた。", "日当たりのよい窓辺では、土が一日で乾いた。",
            ]
        ),
    ]
    private static let common = [
        "班の中で話し合って内容を決めた。", "友人に使ってもらい、感想を聞いた。", "結果を表1と図2にまとめた。",
        "時間が足りず、確かめられなかった点が残った。", "今後は改善を続けたい。", "部品の値段は二千円ほどであった。",
    ]

    private func report(_ name: String, _ lines: [String]) -> SearchTarget {
        SearchTarget(report: name, pages: [SearchableText(lines.joined(separator: "\n"))])
    }

    /// テーマの文を 4 つと、共通の文を 3 つ。どの文を選ぶかは番号で決まる
    private func reports(_ count: Int, themes: Int) -> [SearchTarget] {
        (0..<count).map { index in
            let theme = Self.themes[index % themes]
            let turn = index / themes
            let own = (0..<4).map { theme.lines[(turn + $0 * (turn % 2 == 0 ? 1 : 5)) % theme.lines.count] }
            let shared = (0..<3).map { Self.common[(turn * 2 + $0) % Self.common.count] }
            return report("\(theme.name)/\(index)", ["学籍番号 K26\(100 + index)"] + shared + own)
        }
    }

    @Test func テーマごとに分けて言葉から名前を付ける() throws {
        let other = report("ほか", ["英語の発音を録音し、母音の長さを比べた。単語帳を毎日使った。"])
        let scan = report("スキャン", [])
        let targets = reports(45, themes: 3) + [other, scan]
        let grouping = try #require(try Grouping.make(targets))
        let option = grouping.options[grouping.recommended]
        #expect(option.piles.count == 3)
        #expect(!option.isVague)
        for pile in option.piles {
            #expect(Set(pile.reports.map { $0.prefix { $0 != "/" } }).count == 1)
            #expect(!pile.name.isEmpty)
        }
        #expect(option.rest.contains("ほか"))
        #expect(option.rest.contains("スキャン"))
        // 使う言葉の順番によって変わらない
        let again = try #require(try Grouping.make(targets))
        #expect(again.options.map(\.piles) == grouping.options.map(\.piles))
        #expect(grouping.options.map(\.piles.count) == Set(grouping.options.map(\.piles.count)).sorted())
    }

    @Test func 少なすぎるか文字が無ければ分けない() throws {
        #expect(try Grouping.make(reports(5, themes: 2)) == nil)
        #expect(try Grouping.make((0..<10).map { report("\($0)", []) }) == nil)
        // 全員が同じ文章なら、違いが無い
        #expect(try Grouping.make((0..<10).map { report("\($0)", Self.common) }) == nil)
    }

    @Test func 数百人分でも待たせない() throws {
        let clock = ContinuousClock()
        let targets = reports(400, themes: 3)
        let time = try clock.measure { _ = try Grouping.make(targets) }
        #expect(time < .seconds(30))
        print("400人分の分類: \(time)")
    }

    @Test func 長音の有無と行の切れ目によらず同じ言葉とみなす() {
        let one = Vocabulary([SearchableText("温度を測るセンサーと超音波の実験をした。モー\nターも使う。")])
        let two = Vocabulary([SearchableText("ｾﾝｻでＡｒｄｕｉｎｏを動かし、10cm離した。")])
        #expect(one.features["センサ"] == 1)
        #expect(one.words["センサ"] == "センサー")
        #expect(one.words["モータ"] == "モーター")
        #expect(one.features["超音"] == 1)
        #expect(one.features["音波"] == 1)
        #expect(two.features["センサ"] == 1)
        #expect(two.words["arduino"] == "Arduino")
        #expect(two.features["cm"] == nil)
    }

    @Test func 見出しを次の行の言葉とつなげない() {
        let page = "1. 目的\n距離を測る装置を作り、値のばらつきを調べる。測定\n値は平均した。"
        #expect(
            Vocabulary.paragraphs(of: page)
                == ["1. 目的", "距離を測る装置を作り、値のばらつきを調べる。測定\n値は平均した。"])
        #expect(Vocabulary([SearchableText(page)]).words["目的距離"] == nil)
        #expect(Vocabulary([SearchableText(page)]).words["測定値"] == "測定値")
    }
}
