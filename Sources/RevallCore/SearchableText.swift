import Foundation

/// 1 ページの文字と、検索のためにそろえた写し
///
/// PDF の文字は行の終わりで切れ、全角と半角も混ざる。写しでは次をそろえ、元の位置へ戻せるようにしておく。
/// - 改行と空白は、英数字どうしの間にあるときだけ 1 つの空白とみなし、ほかは無いものとする
/// - 全角と半角、大文字と小文字を区別しない
public struct SearchableText: Sendable {
    public let string: String
    let folded: [UInt32]
    /// `folded` のそれぞれが、元の文字の何番目 (UTF-16) から何番目までにあたるか
    private let starts: [Int]
    private let ends: [Int]

    public init(_ string: String) {
        self.string = string
        var folded: [UInt32] = []
        var starts: [Int] = []
        var ends: [Int] = []
        var offset = 0
        var gap: Range<Int>?
        for character in string {
            let range = offset..<(offset + character.utf16.count)
            offset = range.upperBound
            if character.isWhitespace {
                gap = (gap?.lowerBound ?? range.lowerBound)..<range.upperBound
                continue
            }
            let scalars = Self.fold(character)
            if let space = gap, let last = folded.last, let next = scalars.first,
                Self.isAlphanumeric(last), Self.isAlphanumeric(next)
            {
                folded.append(0x20)
                starts.append(space.lowerBound)
                ends.append(space.upperBound)
            }
            gap = nil
            for scalar in scalars {
                if let last = folded.last, let composed = Self.voiced(last, mark: scalar) {
                    folded[folded.count - 1] = composed
                    ends[ends.count - 1] = range.upperBound
                    continue
                }
                folded.append(scalar)
                starts.append(range.lowerBound)
                ends.append(range.upperBound)
            }
        }
        self.folded = folded
        self.starts = starts
        self.ends = ends
    }

    /// 文字が 1 つも無い (画像だけのページなど)
    public var isEmpty: Bool { folded.isEmpty }

    /// 一致した範囲 (UTF-16)。重なりは数えない
    public func ranges(of query: SearchableText) -> [Range<Int>] {
        let needle = query.folded
        guard let first = needle.first, needle.count <= folded.count else { return [] }
        var found: [Range<Int>] = []
        var index = 0
        while index <= folded.count - needle.count {
            if folded[index] == first,
                folded[index..<(index + needle.count)].elementsEqual(needle)
            {
                found.append(starts[index]..<ends[index + needle.count - 1])
                index += needle.count
            } else {
                index += 1
            }
        }
        return found
    }

    /// `folded` の範囲にあたる、元の文字。改行を除き、全角と半角をそろえる
    func written(at range: Range<Int>) -> String {
        let start = String.Index(utf16Offset: starts[range.lowerBound], in: string)
        let end = String.Index(utf16Offset: ends[range.upperBound - 1], in: string)
        return string[start..<end].filter { !$0.isWhitespace }.precomposedStringWithCompatibilityMapping
    }

    private static func fold(_ character: Character) -> [UInt32] {
        let scalars = character.unicodeScalars
        if scalars.count == 1, let value = scalars.first?.value,
            (0x3041...0x30FF).contains(value) || (0x4E00...0x9FFF).contains(value)
        {
            return [value]
        }
        // 半角カナや、PDF に多い部首の形の漢字も、普通の文字にそろう
        return String(character).precomposedStringWithCompatibilityMapping.lowercased()
            .unicodeScalars.map { Radicals.unified($0.value) }
    }

    /// 前の仮名と、離れて書かれた濁点・半濁点を 1 字にする。半角カナと、一部の PDF で離れる
    private static func voiced(_ kana: UInt32, mark: UInt32) -> UInt32? {
        guard mark == 0x3099 || mark == 0x309A, let kana = Unicode.Scalar(kana),
            let mark = Unicode.Scalar(mark)
        else { return nil }
        let composed = (String(kana) + String(mark)).precomposedStringWithCanonicalMapping.unicodeScalars
        return composed.count == 1 ? composed.first?.value : nil
    }

    private static func isAlphanumeric(_ value: UInt32) -> Bool {
        guard value < 0x3000, let scalar = Unicode.Scalar(value) else { return false }
        return scalar.properties.isAlphabetic || scalar.properties.numericType != nil
    }
}
