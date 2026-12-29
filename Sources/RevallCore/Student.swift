import Foundation

/// レポートを書いた学生
public struct Student: Codable, Hashable, Sendable {
    public let name: String
    /// 学籍番号
    public let number: String

    /// 言語モデルの答えから、元の文字に実際にあるものだけを採る
    ///
    /// モデルは、書かれていない名前や番号を作ることがある。
    /// - Returns: どちらも確かめられなければ `nil`
    public init?(name: String, number: String, foundIn source: String) {
        let text = SearchableText(source)
        func verified(_ value: String) -> String {
            let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.ranges(of: SearchableText(value)).isEmpty ? "" : value
        }
        self.name = verified(name)
        self.number = verified(number)
        if self.name.isEmpty, self.number.isEmpty { return nil }
    }

    /// 名簿の名前から、学籍番号と氏名を分ける。例: 「k26001 青木　さくら」
    /// - Returns: 空なら `nil`
    public init?(fullName: String) {
        var words = fullName.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return nil }
        let number = words.firstIndex { word in
            // 全角で書かれていることもある
            let word = word.precomposedStringWithCompatibilityMapping
            return word.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
                && word.count(where: \.isNumber) >= 3
        }
        self.number = number.map { words.remove(at: $0) } ?? ""
        name = words.joined(separator: " ")
    }
}
