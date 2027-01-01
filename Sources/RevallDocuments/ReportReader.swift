import CryptoKit
import Foundation
import PDFKit
import RevallCore

/// 1 つの PDF から取り出したもの
public struct ReportText: Sendable {
    /// 中身の指紋 (SHA-256)
    public let digest: String
    public let pages: [SearchableText]
    /// 何か書かれているのに、文字を取り出せないページ。0 から数える。白紙は入れない。
    /// どのページにも文字が無ければ調べず、空にする (`hasNoText`)
    public let unreadablePages: [Int]

    /// 文字が無く、画像だけ (スキャンや手書き)
    public var hasNoText: Bool { pages.allSatisfy(\.isEmpty) }
}

public enum ReportReadError: Error, Equatable {
    /// 壊れているか、PDF ではない
    case unreadable
    case locked
    /// 読み込んだ後に、中身が変わった
    case changed
}

/// PDF の文字を取り出す。位置を正確に戻せるように、PDF に入っている文字をそのまま使う
public enum ReportReader {
    public static func read(_ url: URL) throws -> ReportText {
        let data = try Data(contentsOf: url)
        guard let document = PDFDocument(data: data) else { throw ReportReadError.unreadable }
        guard !document.isLocked else { throw ReportReadError.locked }
        let pages = (0..<document.pageCount).map { SearchableText(document.page(at: $0)?.string ?? "") }
        // すべてのページがスキャンのレポートまで描くと、読み込みが遅くなる
        let hasText = pages.contains { !$0.isEmpty }
        let unreadable = pages.indices.filter { index in
            hasText && pages[index].isEmpty && document.page(at: index).map(PageInk.isWritten) ?? true
        }
        return ReportText(digest: digest(of: data), pages: pages, unreadablePages: unreadable)
    }

    static func digest(of data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
