import AppKit
import CoreText
import Foundation
import PDFKit
import RevallCore

/// 学生に返す PDF 1 つ
public struct ReturnJob: Sendable {
    /// 選んだフォルダからの相対パス
    public let report: String
    public let source: URL
    /// 指摘を付けたときの PDF の指紋
    public let digest: String
    public let destination: URL
    /// 学籍番号と氏名。分からなければ空
    public let heading: String
    public let items: [ReturnItem]

    public init(
        report: String, source: URL, digest: String, destination: URL, heading: String, items: [ReturnItem]
    ) {
        self.report = report
        self.source = source
        self.digest = digest
        self.destination = destination
        self.heading = heading
        self.items = items
    }
}

/// 赤ペンと、末尾の指摘一覧を入れた PDF を書く
public enum ReturnWriter {
    public static func write(_ job: ReturnJob) throws {
        let data = try Data(contentsOf: job.source)
        guard ReportReader.digest(of: data) == job.digest else { throw ReportReadError.changed }
        try FileManager.default.createDirectory(
            at: job.destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        // 指摘が無ければ、提出されたものをそのまま返す
        guard !job.items.isEmpty else {
            return try data.write(to: job.destination, options: .withoutOverwriting)
        }
        guard let document = PDFDocument(data: data) else { throw ReportReadError.unreadable }
        guard !document.isLocked else { throw ReportReadError.locked }
        RedPen.mark(
            document,
            with: job.items.flatMap { item in
                item.targets.map { NumberedTarget(number: item.number, target: $0) }
            })
        guard let list = PDFDocument(data: try listPages(of: job)) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for index in 0..<list.pageCount {
            if let page = list.page(at: index) { document.insert(page, at: document.pageCount) }
        }
        // 注釈のままだと、表示するアプリによって見え方が変わり、出ないこともある
        guard document.write(to: job.destination, withOptions: [.burnInAnnotationsOption: true]) else {
            throw CocoaError(.fileWriteUnknown)
        }
    }

    /// 指摘の一覧。長ければページを足す
    private static func listPages(of job: ReturnJob) throws -> Data {
        let data = NSMutableData()
        var paper = CGRect(x: 0, y: 0, width: 595, height: 842)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let context = CGContext(consumer: consumer, mediaBox: &paper, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        let text = listText(of: job)
        let setter = CTFramesetterCreateWithAttributedString(text)
        let area = CGPath(rect: paper.insetBy(dx: 60, dy: 60), transform: nil)
        var start = 0
        while start < text.length {
            let frame = CTFramesetterCreateFrame(setter, CFRange(location: start, length: 0), area, nil)
            let drawn = CTFrameGetVisibleStringRange(frame).length
            // 1 字も入らないと、いつまでも終わらない
            guard drawn > 0 else { throw CocoaError(.fileWriteUnknown) }
            context.beginPDFPage(nil)
            CTFrameDraw(frame, context)
            context.endPDFPage()
            start += drawn
        }
        context.closePDF()
        return data as Data
    }

    static func listText(of job: ReturnJob) -> NSAttributedString {
        // Core Text で描くので、色も Core Text の書き方で渡す
        let color = NSAttributedString.Key(kCTForegroundColorAttributeName as String)
        let ink = NSColor.black
        let text = NSMutableAttributedString(
            string: "コメント一覧\n", attributes: [.font: NSFont.boldSystemFont(ofSize: 18), color: ink.cgColor])
        let gap = NSMutableParagraphStyle()
        gap.paragraphSpacing = 18
        let heading = job.heading.isEmpty ? job.source.lastPathComponent : job.heading
        text.append(
            NSAttributedString(
                string: "\(heading)\n番号は、本文中の赤い番号に対応しています。\n",
                attributes: [
                    .font: NSFont.systemFont(ofSize: 11), color: ink.cgColor, .paragraphStyle: gap,
                ]))

        let item = NSMutableParagraphStyle()
        item.headIndent = 28
        item.tabStops = [NSTextTab(textAlignment: .left, location: 28)]
        item.lineSpacing = 3
        let place = NSMutableParagraphStyle()
        place.firstLineHeadIndent = 28
        place.headIndent = 28
        place.paragraphSpacing = 12
        for entry in job.items {
            text.append(
                NSAttributedString(
                    string: "\(entry.number)\t",
                    attributes: [
                        .font: NSFont.boldSystemFont(ofSize: 12), color: RedPen.color.cgColor,
                        .paragraphStyle: item,
                    ]))
            text.append(
                NSAttributedString(
                    // 段落を分けると字下げが崩れるので、中の改行は行の区切りにする
                    string: entry.text.replacing("\n", with: "\u{2028}") + "\n",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 12), color: ink.cgColor, .paragraphStyle: item,
                    ]))
            text.append(
                NSAttributedString(
                    string: "\(entry.pages)\n",
                    attributes: [
                        .font: NSFont.systemFont(ofSize: 10), color: NSColor.darkGray.cgColor,
                        .paragraphStyle: place,
                    ]))
        }
        return text
    }
}
