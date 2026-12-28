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
}
