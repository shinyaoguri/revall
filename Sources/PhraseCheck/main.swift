// 話した内容を、正しい条件に直せるかを確かめる。学生のレポートは使わない。
//
//   swift run PhraseCheck                 決まった文を条件に直し、正しい答えと比べる
//   swift run PhraseCheck --voice         同じ文を Mac の合成音声で読み上げ、音声認識からすべて確かめる
//   swift run PhraseCheck "考察が短い人"   1 つの文の結果を見る
import Foundation
import RevallCore
import RevallVoice

struct Phrase {
    let text: String
    let expected: ReportFilter

    init(_ text: String, _ conditions: [Condition], any: Bool = false) {
        self.text = text
        expected = ReportFilter(conditions, matchesAny: any)
    }
}

/// 条件にできない文は、条件が空になるのが正しい
let phrases = [
    Phrase(
        "考察が短くて、センサーって書いてる人",
        [Condition(kind: .shorter, section: "考察"), Condition(kind: .includes, word: "センサー")]),
    Phrase("考察が300字より少ない人", [Condition(kind: .shorter, section: "考察", letters: 300)]),
    Phrase("センサーじゃなくてセンサって書いてる人だけ見せて", [Condition(kind: .includes, word: "センサ")]),
    Phrase("参考文献がない人", [Condition(kind: .lacksSection, section: "参考文献")]),
    Phrase("方法にアルドゥイーノって書いてる人", [Condition(kind: .includes, section: "方法", word: "アルドゥイーノ")]),
    Phrase("誤差について触れていない人", [Condition(kind: .excludes, word: "誤差")]),
    Phrase("結果が長い人", [Condition(kind: .longer, section: "結果")]),
    Phrase("全体で1000字に届いていない人", [Condition(kind: .shorter, letters: 1000)]),
    Phrase("考察に誤差が出てこない人", [Condition(kind: .excludes, section: "考察", word: "誤差")]),
    Phrase("まとめが500字以上ある人を出して", [Condition(kind: .longer, section: "まとめ", letters: 500)]),
    Phrase(
        "考察がないか、参考文献がない人",
        [Condition(kind: .lacksSection, section: "考察"), Condition(kind: .lacksSection, section: "参考文献")],
        any: true),
    Phrase(
        "モーターかサーボを使っている人",
        [Condition(kind: .includes, word: "モーター"), Condition(kind: .includes, word: "サーボ")], any: true),
    Phrase(
        "結果に平均って書いてあって、考察が200字未満の人",
        [
            Condition(kind: .includes, section: "結果", word: "平均"),
            Condition(kind: .shorter, section: "考察", letters: 200),
        ]),
    Phrase("レポートが短い人", [Condition(kind: .shorter)]),
    Phrase("えーと、超音波を使ってる人いるかな", [Condition(kind: .includes, word: "超音波")]),
    Phrase("考察が感想だけの人", []),
    Phrase("一番よく書けている人", []),
]

/// 比べるときは、条件の順と、目安かどうかを問わない
func key(_ filter: ReportFilter) -> Set<String> {
    Set(
        filter.conditions.map { "\($0.kind) 節=\($0.section) 言葉=\($0.word) 字数=\($0.letters)" }
            + (filter.matchesAny ? ["どれか"] : []))
}

func describe(_ filter: ReportFilter) -> String {
    filter.conditions.isEmpty ? "（条件なし）" : key(filter).sorted().joined(separator: " / ")
}

/// Mac の合成音声で読み上げたファイル。人の声ではないので、認識の目安にしかならない
func speak(_ text: String, to file: URL) throws {
    let say = Process()
    say.executableURL = URL(filePath: "/usr/bin/say")
    say.arguments = ["-v", "Kyoko", "-o", file.path, text]
    try say.run()
    say.waitUntilExit()
    guard say.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
}

let arguments = Array(CommandLine.arguments.dropFirst())
let usesVoice = arguments.contains("--voice")
let single = arguments.first { $0 != "--voice" }
let targets = single.map { [Phrase($0, [])] } ?? phrases
let obstacle = PhraseReader.obstacle
if let obstacle { print("条件への変換は確かめられません。\(obstacle)") }

let folder = FileManager.default.temporaryDirectory.appending(path: "PhraseCheck-\(UUID().uuidString)")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: folder) }

// アプリは先のものを使う。ほかのものは、比べるためだけに聞き取る
let engines = usesVoice ? await Dictation.Engine.available : []
let hints = ["考察", "結果", "方法", "まとめ", "参考文献", "センサー", "センサ"]
var correct = 0
for (index, phrase) in targets.enumerated() {
    var heard = phrase.text
    do {
        if usesVoice {
            let file = folder.appending(path: "\(index).aiff")
            try speak(phrase.text, to: file)
            heard = ""
            print("\n話した文　 \(phrase.text)")
            for engine in engines {
                let text = try await Dictation.transcribe(file, hints: hints, engine: engine)
                if engine == engines.first { heard = text }
                print("聞き取り　 \(text)（\(engine)）")
            }
        } else {
            print("\n話した文　 \(phrase.text)")
        }
        guard obstacle == nil else { continue }
        let start = ContinuousClock.now
        let reading = try await PhraseReader.read(heard)
        let seconds = (ContinuousClock.now - start).formatted(
            .units(allowed: [.seconds], fractionalPart: .show(length: 1)))
        let isCorrect = key(reading.filter) == key(phrase.expected)
        if isCorrect { correct += 1 }
        print("条件　　　 \(describe(reading.filter))（\(seconds)）")
        if !reading.leftover.isEmpty { print("条件にできない部分 \(reading.leftover.joined(separator: "、"))") }
        if single == nil { print(isCorrect ? "○" : "× 正しくは \(describe(phrase.expected))") }
    } catch {
        print("失敗 \(phrase.text)：\(error)")
    }
}
if single == nil, obstacle == nil { print("\n\(targets.count)文のうち\(correct)文が正しい条件になりました。") }
