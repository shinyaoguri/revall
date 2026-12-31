// 架空のレポートの PDF を作る。学生の実物を使わずに試すためのもの。
//
//   swift scripts/make-samples.swift <フォルダ> [人数] [--mixed] [--moodle] [--revised] [--scanned]
//
// --mixed を付けると、4 つのテーマの違う文章を、分けずに 1 つのフォルダへ入れる。「内容でグループ分け」を試すためのもの。
// --revised を付けると、修正版にする。直した人、文ごと書き直した人、直していない人、出していない人が混ざる。
// --moodle を付けると、Moodle からまとめてダウンロードしたときのように、学生ごとのフォルダへ入れる。
// --scanned を付けると、5 人に 1 人のレポートに、文字を画像にしたページと、白紙のページを足す。
import AppKit

let isMixed = CommandLine.arguments.contains("--mixed")
let isRevised = CommandLine.arguments.contains("--revised")
let isMoodle = CommandLine.arguments.contains("--moodle")
let isScanned = CommandLine.arguments.contains("--scanned")
let arguments = CommandLine.arguments.dropFirst().filter { !$0.hasPrefix("--") }
let folder = URL(filePath: arguments.first ?? "build/samples")
let count = arguments.dropFirst().first.flatMap(Int.init) ?? 12
let family = ["青木", "石田", "上田", "大野", "川口", "木村"]
let given = ["さくら", "蓮", "美月", "陽太", "葵"]
let themes: [(folder: String, title: String, body: [String])] = [
    (
        "第1回 距離の測定", "台車による距離測定",
        [
            "台車から壁までの距離を測り、測定値のばらつきを調べる。", "距離を測るセンサーを台車の前面に取り付けた。",
            "センサーの値は10回の平均を用いた。測定値と実際の距離の関係を図1に示す。",
        ]
    ),
    (
        "第2回 明るさの測定", "照度と電圧の関係",
        [
            "光の強さと出力電圧の関係を調べる。", "光センサの出力を1秒ごとに記録した。",
            "メーカーの資料では「光センサー」と表記されている。結果は予想どおりだった。",
        ]
    ),
]

/// テーマごとの文。1 人につき 4 つ使う
let mixedThemes: [[String]] = [
    [
        "超音波センサーで人までの距離を測り、近づくとモーターが回るようにした。", "距離が30cmより短くなると、サーボモーターの角度を変えた。",
        "黒い布では超音波の反射が弱く、測定した距離が乱れた。", "測定した距離と実際の距離の誤差は、2cm以内であった。",
        "反射した超音波が壁に当たり、誤って人を検出することがあった。", "モーターの電源を分けると、距離の乱れが減った。",
    ],
    [
        "LEDを円形に並べ、時刻に合わせて点灯させた。", "部屋の照度をセンサーで読み取り、LEDの明るさを調整した。",
        "影の形がきれいに出るように、光源と壁の間隔を変えた。", "白い紙で光を拡散させると、LEDの粒が見えなくなった。",
        "夕方になると照度が下がり、照明が電球色に変わる。", "点灯の間隔を短くすると、照明のちらつきが気にならなくなった。",
    ],
    [
        "鉢の土に水分センサーを差し、乾くとポンプで水をやるようにした。", "植物の葉の色を毎日撮影し、成長の様子を記録した。",
        "土の水分が下がる速さは、気温と湿度によって変わった。", "水やりの回数を減らすと、植物の葉がしおれた。",
        "ポンプの水量が多すぎて、鉢の底から水があふれた。", "日当たりのよい窓辺では、土が一日で乾いた。",
    ],
    [
        "マイクで拾った音の大きさを、振動の強さに変換した。", "スピーカーから出る低音は、床を通して足に伝わった。",
        "音の高さを周波数で指定し、音階を順番に鳴らした。", "振動子を板の裏に貼り、リズムを体で感じられるようにした。",
        "周りの騒音をマイクが拾い、誤って振動することがあった。", "音楽のテンポに合わせて、振動の間隔を変えた。",
    ],
]
/// どのテーマにも出てくる文
let commonLines = [
    "身の回りの問題を見つけ、それを解決する作品を制作した。", "班の中で話し合い、作るものを決めた。",
    "友人に使ってもらい、感想を聞いた。", "予想と異なる点があり、原因を考えた。",
    "時間が足りず、十分に確かめられなかった点が残った。", "今後は、より多くの人に試してもらいたい。",
]

/// 節ごとの文
func mixedBody(_ index: Int) -> [String] {
    let own = mixedThemes[index % mixedThemes.count]
    let turn = index / mixedThemes.count
    // 5 は文の数 6 と互いに素なので、同じ文は 2 度出ない
    let lines = (0..<4).map { own[(turn + $0 * (turn % 2 == 0 ? 1 : 5)) % own.count] }
    let shared = (0..<3).map { commonLines[(turn * 2 + $0) % commonLines.count] }
    return [shared[0] + lines[0], lines[1] + shared[1], lines[2] + lines[3] + shared[2]]
}

func revised(_ text: String, _ index: Int) -> String {
    switch index / 2 % 3 {
    case 0: text.replacing("センサー", with: "センサ")
    case 1: text.replacing("距離を測るセンサーを台車の前面に取り付けた", with: "台車の前に、距離を測る部品を付けた")
    default: text
    }
}

for index in 0..<count {
    let theme =
        isMixed
        ? (folder: "課題", title: "制作レポート", body: mixedBody(index)) : themes[index % themes.count]
    if isRevised, index % 10 == 9 { continue }
    let body = isRevised ? theme.body.map { revised($0, index) } : theme.body
    let number = String(format: "K26%03d", index + 1)
    let name = "\(family[index % family.count]) \(given[index % given.count])"
    let text = NSMutableAttributedString(
        string: "\(theme.title)\n\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 18)])
    let sections =
        zip(["1. 目的", "2. 方法", "3. 結果"], body).map { "\($0)\n\($1)\n\n" }.joined()
        + (isMixed ? "" : discussion(index))
    text.append(
        NSAttributedString(
            string: "学籍番号 \(number)　氏名 \(name)\n\n\(sections)",
            attributes: [.font: NSFont.systemFont(ofSize: 12)]))

    let submission = "\(number) \(name)_\(1_000_001 + index)_assignsubmission_file/report"
    let url = folder.appending(path: "\(isMoodle ? submission : "\(theme.folder)/\(number)").pdf")
    try FileManager.default.createDirectory(
        at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    var box = CGRect(x: 0, y: 0, width: 595, height: 842)
    guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { fatalError("作れない: \(url.path)") }
    context.beginPDFPage(nil)
    let frame = CTFramesetterCreateFrame(
        CTFramesetterCreateWithAttributedString(text), CFRange(),
        CGPath(rect: box.insetBy(dx: 70, dy: 70), transform: nil), nil)
    CTFrameDraw(frame, context)
    context.endPDFPage()
    if isScanned, index % 5 == 2 {
        context.beginPDFPage(nil)
        context.draw(scannedPage(size: box.size), in: box)
        context.endPDFPage()
        context.beginPDFPage(nil)
        context.endPDFPage()
    }
    context.closePDF()
}
print("\(count)人分を作った: \(folder.path)")

/// 文字を画像にしたページ。スキャンと同じく、文字を取り出せない
func scannedPage(size: CGSize) -> CGImage {
    guard
        let context = CGContext(
            data: nil, width: Int(size.width) * 2, height: Int(size.height) * 2, bitsPerComponent: 8,
            bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
    else { fatalError("画像を作れない") }
    context.scaleBy(x: 2, y: 2)
    context.setFillColor(gray: 0.95, alpha: 1)
    context.fill(CGRect(origin: .zero, size: size))
    let text = NSAttributedString(
        string: "（手書き）センサーの値がばらついた理由を考えた。", attributes: [.font: NSFont.systemFont(ofSize: 16)])
    context.textPosition = CGPoint(x: 70, y: 740)
    CTLineDraw(CTLineCreateWithAttributedString(text), context)
    guard let image = context.makeImage() else { fatalError("画像を作れない") }
    return image
}

/// 長さの違う考察。5 人に 1 人は、考察の節が無い
func discussion(_ index: Int) -> String {
    let lines = [
        "予想どおりの結果になった。", "測定値がばらついたのは、手で動かしたためだと考えられる。", "回数を増やせば、誤差は小さくなるはずである。",
        "ほかの班の結果と比べると、傾きは同じで、切片だけが違った。", "次は、温度も一緒に記録して、影響を確かめたい。",
    ]
    return index % 5 == 4 ? "" : "4. 考察\n\(lines.prefix(index % 6 + 1).joined())\n"
}
