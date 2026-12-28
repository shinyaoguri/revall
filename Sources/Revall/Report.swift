import Foundation
import RevallCore
import RevallDocuments

/// 読み込んだレポート
struct Report: Identifiable, Sendable {
    let file: ReportFile
    let text: ReportText
    var student: Student?

    var id: String { file.path }
    var fileName: String { file.url.lastPathComponent }
    /// 学生名。分からなければ学籍番号かファイル名
    var title: String {
        guard let student else { return fileName }
        return student.name.isEmpty ? student.number : student.name
    }
    var subtitle: String {
        guard let student else { return "" }
        return student.name.isEmpty || student.number.isEmpty ? fileName : "\(student.number) ・ \(fileName)"
    }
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
