import Foundation
import RevallCore

/// フォルダの中の PDF 1 つ
public struct ReportFile: Hashable, Sendable {
    /// 選んだフォルダからの相対パス
    public let path: String
    public let url: URL
    /// すぐ下のフォルダの名前。直下の PDF と、学生ごとのフォルダに入った PDF は `nil`
    public private(set) var group: String?
    /// フォルダの名前から分かった学生
    public let student: Student?
    /// 誰の提出物か。1 人が複数の PDF を出したときに、同じになる
    public private(set) var owner: String

    init(path: String, url: URL) {
        self.path = path
        self.url = url
        let parts = path.split(separator: "/").map(String.init)
        let submissions = parts.lazy.enumerated().compactMap { index, part in
            Submission(part).map { (index, $0) }
        }
        if let (index, submission) = submissions.first {
            student = submission.student
            owner = (parts[..<index] + [submission.owner]).joined(separator: "/")
            group = parts[..<index].first
        } else {
            student = nil
            owner = path
            group = parts.dropLast().first
        }
    }

    /// PDF が 1 つずつ入ったフォルダが並ぶときは、テーマではなく学生ごとのフォルダとみなす
    static func ungroupingSingles(_ files: [ReportFile]) -> [ReportFile] {
        let sizes = files.compactMap(\.group).reduce(into: [String: Int]()) { $0[$1, default: 0] += 1 }
        let singles = sizes.values.count { $0 == 1 }
        guard sizes.count >= 6, singles * 10 >= sizes.count * 9 else { return files }
        return files.map { file in
            var file = file
            if let folder = file.group {
                file.owner = folder
                file.group = nil
            }
            return file
        }
    }
}

public enum NotebookError: Error, Equatable {
    /// 新しい版の revall が書いたか、中身が壊れている
    case unreadable
}

public enum ReturnFolderError: Error, Equatable {
    /// 提出物と混ざるので、レポートのフォルダの中には書き出さない
    case insideReports
}

/// レポートを入れたフォルダ。PDF は読むだけで、変更しない
public struct ReportFolder: Sendable {
    /// 指摘を書くファイル。フォルダごと移しても、指摘が付いてくる
    public static let notebookName = "revall.json"

    public let url: URL

    public init(_ url: URL) { self.url = url.standardizedFileURL.resolvingSymlinksInPath() }

    /// 中のフォルダも含めた PDF。名前の順
    public func files() throws -> [ReportFile] {
        // 開けないフォルダを、空のフォルダと取り違えない
        _ = try FileManager.default.contentsOfDirectory(atPath: url.path)
        let found = FileManager.default.enumerator(
            at: url, includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants])
        let base = url.pathComponents.count
        var files: [ReportFile] = []
        while let item = found?.nextObject() as? URL {
            guard item.pathExtension.lowercased() == "pdf",
                try item.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true
            else { continue }
            let path = item.standardizedFileURL.resolvingSymlinksInPath().pathComponents.dropFirst(base)
            files.append(ReportFile(path: path.joined(separator: "/"), url: item))
        }
        return ReportFile.ungroupingSingles(files).sorted {
            $0.path.localizedStandardCompare($1.path) == .orderedAscending
        }
    }

    /// 別のフォルダの、このフォルダからの相対パス。まとめて移しても、結びつきが切れないようにする
    public func relativePath(to other: URL) -> String {
        let here = url.pathComponents
        let there = ReportFolder(other).url.pathComponents
        let shared = zip(here, there).prefix { $0 == $1 }.count
        let up = Array(repeating: "..", count: here.count - shared)
        return (up + there[shared...]).joined(separator: "/")
    }

    /// `relativePath(to:)` の逆
    public func folder(at relativePath: String) -> URL {
        ReportFolder(url.appending(path: relativePath, directoryHint: .isDirectory)).url
    }

    public func notebook() throws -> Notebook {
        let file = url.appending(path: Self.notebookName)
        guard FileManager.default.fileExists(atPath: file.path) else { return Notebook() }
        let data = try Data(contentsOf: file)
        guard let notebook = try? JSONDecoder().decode(Notebook.self, from: data),
            notebook.version == Notebook.currentVersion
        else { throw NotebookError.unreadable }
        return notebook
    }

    /// 返却用の新しいフォルダを作る。すでにあるフォルダには書かない
    public func makeReturnFolder(in parent: URL, on date: Date = .now) throws -> URL {
        let parent = parent.standardizedFileURL.resolvingSymlinksInPath()
        guard !parent.pathComponents.starts(with: url.pathComponents) else {
            throw ReturnFolderError.insideReports
        }
        let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        let name = "\(url.lastPathComponent)_返却_\(day)"
        var folder = parent.appending(path: name, directoryHint: .isDirectory)
        var number = 2
        while FileManager.default.fileExists(atPath: folder.path) {
            folder = parent.appending(path: "\(name)_\(number)", directoryHint: .isDirectory)
            number += 1
        }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
        return folder
    }

    public func save(_ notebook: Notebook) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(notebook).write(to: url.appending(path: Self.notebookName), options: .atomic)
    }
}
