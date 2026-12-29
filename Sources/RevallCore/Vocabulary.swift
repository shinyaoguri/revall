/// レポート 1 つに出てくる言葉
///
/// 日本語は語の切れ目が書かれないので、字の種類が変わる所で切る。ひらがなは、助詞や語尾が多いので使わない。
struct Vocabulary {
    /// 似ているかを比べる単位と、出てくる数。漢字の続きは「超音波」と「超音波式」を近づけるため、2 字ずつにする
    private(set) var features: [String: Int] = [:]
    /// 山の名前に使える言葉と、文中での書き方
    private(set) var words: [String: String] = [:]

    init(_ pages: [SearchableText]) {
        for page in pages {
            for paragraph in Self.paragraphs(of: page.string) { read(SearchableText(paragraph)) }
        }
    }

    /// 右端まで届かない行で切る。見出しや題名が、次の行の言葉とつながらないようにする
    static func paragraphs(of page: String) -> [String] {
        let lines = page.split(whereSeparator: \.isNewline)
        let longest = lines.map(\.count).max() ?? 0
        var paragraphs: [String] = []
        var continues = false
        for line in lines {
            if continues {
                paragraphs[paragraphs.count - 1] += "\n" + line
            } else {
                paragraphs.append(String(line))
            }
            continues = line.count * 4 >= longest * 3
        }
        return paragraphs
    }

    private enum Kind {
        case katakana, latin, kanji

        init?(_ value: UInt32) {
            switch value {
            case 0x30A1...0x30FA, 0x30FC: self = .katakana
            case 0x30...0x39, 0x61...0x7A: self = .latin
            case 0x3005, 0x3400...0x4DBF, 0x4E00...0x9FFF: self = .kanji
            default: return nil
            }
        }
    }

    private mutating func read(_ text: SearchableText) {
        let folded = text.folded
        var start = 0
        while start < folded.count {
            guard let kind = Kind(folded[start]) else {
                start += 1
                continue
            }
            var end = start + 1
            while end < folded.count, Kind(folded[end]) == kind { end += 1 }
            add(folded[start..<end], kind, written: text.written(at: start..<end))
            start = end
        }
    }

    private mutating func add(_ run: ArraySlice<UInt32>, _ kind: Kind, written: String) {
        guard run.count >= 2 else { return }
        switch kind {
        case .katakana:
            // 「センサー」と「センサ」を同じ言葉とみなす
            let key = Self.string(run.count > 3 && run.last == 0x30FC ? run.dropLast() : run)
            features[key, default: 0] += 1
            if words[key] == nil { words[key] = written }
        case .latin:
            // 「10cm」のような、測った値を言葉とみなさない
            guard let first = run.first, first >= 0x61 else { return }
            let key = Self.string(run)
            features[key, default: 0] += 1
            if words[key] == nil { words[key] = written }
        case .kanji:
            for index in run.indices.dropLast() {
                features[Self.string(run[index...(index + 1)]), default: 0] += 1
            }
            let key = Self.string(run)
            if run.count <= 6, words[key] == nil { words[key] = key }
        }
    }

    private static func string(_ values: ArraySlice<UInt32>) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.append(contentsOf: values.compactMap(Unicode.Scalar.init))
        return String(scalars)
    }
}
