// 架空のレポートの PDF を作る。学生の実物を使わずに試すためのもの。
//
//   swift scripts/make-samples.swift <フォルダ> [人数]
import AppKit

let folder = URL(filePath: CommandLine.arguments.dropFirst().first ?? "build/samples")
let count = CommandLine.arguments.dropFirst(2).first.flatMap(Int.init) ?? 12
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

for index in 0..<count {
    let theme = themes[index % themes.count]
    let number = String(format: "K26%03d", index + 1)
    let name = "\(family[index % family.count]) \(given[index % given.count])"
    let text = NSMutableAttributedString(
        string: "\(theme.title)\n\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 18)])
    let sections =
        zip(["1. 目的", "2. 方法", "3. 結果"], theme.body).map { "\($0)\n\($1)\n\n" }.joined()
        + discussion(index)
    text.append(
        NSAttributedString(
            string: "学籍番号 \(number)　氏名 \(name)\n\n\(sections)",
            attributes: [.font: NSFont.systemFont(ofSize: 12)]))

    let url = folder.appending(path: "\(theme.folder)/\(number).pdf")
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
    context.closePDF()
}
print("\(count)人分を作った: \(folder.path)")

/// 長さの違う考察。5 人に 1 人は、考察の節が無い
func discussion(_ index: Int) -> String {
    let lines = [
        "予想どおりの結果になった。", "測定値がばらついたのは、手で動かしたためだと考えられる。", "回数を増やせば、誤差は小さくなるはずである。",
        "ほかの班の結果と比べると、傾きは同じで、切片だけが違った。", "次は、温度も一緒に記録して、影響を確かめたい。",
    ]
    return index % 5 == 4 ? "" : "4. 考察\n\(lines.prefix(index % 6 + 1).joined())\n"
}
