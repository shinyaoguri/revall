import Foundation
import RevallCore

/// 読み取った学生名の控え。開くたびに何百人分も読み直さないためのもので、消えても困らない
public struct StudentCache: Sendable {
    /// 読み取り方を変えたら、ファイルの名前の数字を上げる
    public static let standard = StudentCache(
        file: URL.cachesDirectory.appending(path: "com.shinyaoguri.Revall/students-1.json"))

    private let file: URL

    public init(file: URL) { self.file = file }

    /// PDF の指紋ごとの学生。読み取れなかったものは `nil` を持つ
    public func load() -> [String: Student?] {
        guard let data = try? Data(contentsOf: file) else { return [:] }
        return (try? JSONDecoder().decode([String: Student?].self, from: data)) ?? [:]
    }

    /// 控えに加える。ほかのウィンドウが先に書いた分は残す
    public func add(_ students: [String: Student?]) throws {
        try FileManager.default.createDirectory(
            at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let all = load().merging(students) { _, new in new }
        try JSONEncoder().encode(all).write(to: file, options: .atomic)
    }
}
