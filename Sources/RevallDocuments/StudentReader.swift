import Foundation
import FoundationModels
import RevallCore

/// Mac に内蔵の言語モデルで、レポートの 1 ページ目から学生名と学籍番号を読み取る。外部へは送らない
public enum StudentReader {
    @Generable
    struct Author {
        @Guide(description: "レポートを書いた学生の氏名。書かれていなければ空にする")
        let name: String
        @Guide(description: "その学生の学籍番号。書かれていなければ空にする")
        let number: String
    }

    /// 名前は始めの方にある。内蔵モデルが一度に読める量にも収める
    private static let maxLetters = 1_000

    public static var isAvailable: Bool { SystemLanguageModel.default.isAvailable }

    /// - Returns: 書かれていないか、読み取った値を元の文字に確かめられなければ `nil`
    public static func student(firstPage: String, fileName: String) async throws -> Student? {
        let source = "ファイル名: \(fileName)\n" + firstPage.prefix(maxLetters)
        let session = LanguageModelSession(
            instructions: """
                学生が提出したレポートの始めの部分を読み、書いた学生の氏名と学籍番号を抜き出す。
                文字は、書かれているとおりに写す。教員や共同実験者の名前は選ばない。
                """)
        let answer = try await session.respond(
            to: source, generating: Author.self, options: GenerationOptions(temperature: 0))
        return Student(name: answer.content.name, number: answer.content.number, foundIn: source)
    }
}
