import Foundation
import RevallCore
import RevallDocuments

/// 読み込んだレポート
struct Report: Identifiable, Sendable {
    let file: ReportFile
    let text: ReportText
    let outline: ReportOutline
    let thumbnail: ReportThumbnail?
    var student: Student?

    init(file: ReportFile, text: ReportText, thumbnail: ReportThumbnail?) {
        self.file = file
        self.text = text
        self.thumbnail = thumbnail
        outline = ReportOutline(SearchTarget(report: file.path, pages: text.pages))
    }

    var id: String { file.path }
    var fileName: String { file.url.lastPathComponent }
    /// 学生名。分からなければ学籍番号かファイル名
    var title: String {
        guard let student else { return fileName }
        return student.name.isEmpty ? student.number : student.name
    }
    /// 文字を読み取れないページ。例: 2・5〜7ページ
    var unreadablePagesTitle: String {
        var runs: [ClosedRange<Int>] = []
        for page in text.unreadablePages.map({ $0 + 1 }) {
            if let last = runs.last, last.upperBound + 1 == page {
                runs[runs.count - 1] = last.lowerBound...page
            } else {
                runs.append(page...page)
            }
        }
        let parts = runs.map { $0.count == 1 ? "\($0.lowerBound)" : "\($0.lowerBound)〜\($0.upperBound)" }
        return parts.joined(separator: "・") + "ページ"
    }
    var subtitle: String {
        guard let student else { return "" }
        return student.name.isEmpty || student.number.isEmpty ? fileName : "\(student.number) ・ \(fileName)"
    }
}

/// 俯瞰に並べる、レポートの山
struct Pile: Identifiable {
    /// 山の名前。どこにも入っていない山は空
    let id: String
    let reports: [Report]
    /// 手で作った山。名前を変えたり、なくしたりできる
    let isAdded: Bool

    /// 人数。1 人が複数の PDF を出していても、1 人と数える
    var people: Int { Set(reports.map(\.file.owner)).count }
    var name: String { Self.name(of: id) }

    static func name(of id: ID) -> String { id == Arrangement.unsorted ? "未分類" : id }
}

/// 1 つのレポートの中の一致
struct ReportMatches: Identifiable {
    let report: Report
    let matches: [Match]
    var id: Report.ID { report.id }
}

/// 書き出しの結果
struct ExportOutcome {
    let folder: URL
    let written: Int
    let failures: [UnreadFile]
    /// 途中でやめて、残りを書き出していない
    let isCancelled: Bool
}

/// 読めなかったか、書き出せなかった PDF
struct UnreadFile: Identifiable, Hashable, Sendable {
    let path: String
    let reason: String
    var id: String { path }
}
