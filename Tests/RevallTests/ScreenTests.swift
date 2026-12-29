import AppKit
import RevallDocuments
import SwiftUI
import Testing

@testable import Revall

@MainActor @Suite final class ScreenTests {
    private let folder = temporaryFolder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func 人数が増えると小さくして1画面に収める() {
        let area = CGSize(width: 1280, height: 700)
        let few = MapLayout(area: area, counts: [10, 8, 0])
        let many = MapLayout(area: area, counts: [40, 40, 40, 40, 40, 0])
        #expect(few.columns == 3)
        #expect(few.showsNames)
        #expect(many.thumb < few.thumb)
        #expect(many.thumb > 24)
        // 収まらなくても、選べる大きさより小さくしない
        #expect(MapLayout(area: CGSize(width: 240, height: 300), counts: [500, 0]).thumb == 24)
        #expect(MapLayout(area: .zero, counts: [0]).columns == 1)
    }

    /// 画面の写しは人が見るまで分からないので、組み立てて描けることだけを確かめる
    @Test func 俯瞰と並べた紙面を描ける() async throws {
        for index in 1...8 {
            try writePDF(
                [["1. 目的", "センサーを使う。"], ["2. 方法"]],
                to: folder.appending(path: "課題\(index % 2)/\(index).pdf"))
        }
        let workspace = Workspace(
            readStudent: nil, cache: StudentCache(file: folder.appending(path: "cache/students.json")))
        workspace.open(folder)
        await workspace.settle()
        #expect(workspace.reports.allSatisfy { $0.thumbnail != nil })

        _ = NSApplication.shared
        let screen = NSHostingView(
            rootView: MainView(
                workspace: workspace, isChoosing: .constant(false), isExporting: .constant(false),
                sorting: .constant(nil)))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1200, height: 720), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = screen
        screen.layoutSubtreeIfNeeded()
        #expect(papers(in: screen).isEmpty)

        workspace.query = "センサー"
        await workspace.settle()
        workspace.openReport("課題1/1.pdf")
        for name in ["課題0/2.pdf", "課題1/3.pdf"] { workspace.openReport(name, adding: true) }
        try await Task.sleep(for: .milliseconds(500))
        screen.layoutSubtreeIfNeeded()
        let shown = papers(in: screen)
        #expect(shown.count == 3)
        // 3 つ並べても、読める幅が残る
        #expect(shown.allSatisfy { $0.bounds.width > 200 && $0.bounds.height > 300 })
        #expect(shown.allSatisfy { $0.highlightedSelections?.isEmpty == false })
        window.close()
    }

    @Test func 内容で分けた案を描ける() async throws {
        for index in 1...8 {
            let line = index.isMultiple(of: 2) ? "超音波で距離を測る。" : "植物の土に水をやる。"
            try writePDF([[line]], to: folder.appending(path: "\(index).pdf"))
        }
        let workspace = Workspace(
            readStudent: nil, cache: StudentCache(file: folder.appending(path: "cache/students.json")))
        workspace.open(folder)
        await workspace.settle()

        _ = NSApplication.shared
        let screen = NSHostingView(rootView: SortSheet(workspace: workspace, scope: SortScope(pile: nil)))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 480, height: 520), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = screen
        screen.layoutSubtreeIfNeeded()
        let waiting = screen.fittingSize.height
        try await Task.sleep(for: .milliseconds(800))
        screen.layoutSubtreeIfNeeded()
        // 案の一覧が出ると、待っているときより高くなる
        #expect(screen.fittingSize.height > waiting + 100)
        window.close()
    }

    private func papers(in view: NSView) -> [PaperView] {
        view.subviews.flatMap { ($0 as? PaperView).map { [$0] } ?? papers(in: $0) }
    }
}
