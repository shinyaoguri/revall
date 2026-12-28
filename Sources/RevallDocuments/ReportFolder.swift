import Foundation
import RevallCore

/// フォルダの中の PDF 1 つ
public struct ReportFile: Hashable, Sendable {
    /// 選んだフォルダからの相対パス
    public let path: String
    public let url: URL

    /// すぐ下のフォルダの名前。直下の PDF なら `nil`
    public var group: String? {
        let parts = path.split(separator: "/")
        return parts.count > 1 ? String(parts[0]) : nil
    }
}

public enum NotebookError: Error, Equatable {
    /// 新しい版の revall が書いたか、中身が壊れている
    case unreadable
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
        return files.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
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

    public func save(_ notebook: Notebook) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(notebook).write(to: url.appending(path: Self.notebookName), options: .atomic)
    }
}
