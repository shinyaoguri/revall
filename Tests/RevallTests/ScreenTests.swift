import AppKit
import RevallCore
import RevallDesign
import RevallDocuments
import SwiftUI
import Testing

@testable import Revall

@MainActor @Suite final class ScreenTests {
    private let folder = temporaryFolder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func 選んだ大きさで並べ俯瞰が細いときだけ小さくする() {
        let plain = MapLayout(width: 1200, piles: 2, isPlain: true, size: 112)
        #expect(plain.columns == 1)
        #expect(plain.thumb == 112)
        #expect(plain.showsNames)
        #expect(MapLayout.perRow(in: 1200 - Space.m * 2, thumb: plain.thumb) == 9)

        let piles = MapLayout(width: 1200, piles: 4, isPlain: false, size: 112)
        #expect(piles.columns == 2)
        #expect(piles.thumb == 112)
        // 紙面を 4 つ開いても、横に 2 人は並ぶ
        let narrow = MapLayout(width: 240, piles: 4, isPlain: false, size: 160)
        #expect(narrow.columns == 1)
        #expect(MapLayout.perRow(in: 240 - Space.m * 4, thumb: narrow.thumb) == 2)
        #expect(!MapLayout(width: 1200, piles: 2, isPlain: true, size: 48).showsNames)
        #expect(MapLayout(width: 0, piles: 1, isPlain: false, size: 112).thumb == 40)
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
                workspace: workspace, asking: Asking(), isChoosing: .constant(false),
                isExporting: .constant(false), sorting: .constant(nil),
                isChoosingPrevious: .constant(false)))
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

    @Test func 前回と今回の紙面を並べて描ける() async throws {
        let first = folder.appending(path: "1", directoryHint: .isDirectory)
        let second = folder.appending(path: "2", directoryHint: .isDirectory)
        try writePDF([["センサーを使う。", "センサーの値。"]], to: first.appending(path: "a.pdf"))
        try writePDF([["センサを使う。", "センサーの値。"]], to: second.appending(path: "a.pdf"))
        let cache = StudentCache(file: folder.appending(path: "cache/students.json"))
        let old = Workspace(readStudent: nil, cache: cache)
        old.open(first)
        await old.settle()
        old.query = "センサー"
        await old.settle()
        old.apply("センサーはセンサと書く")
        let workspace = Workspace(readStudent: nil, cache: cache)
        workspace.open(second)
        await workspace.settle()
        workspace.compare(with: first)
        await workspace.settle()
        let item = try #require(workspace.comparison?.items.first)
        #expect(item.spots.map(\.state) == [.fixed, .remaining])
        workspace.reviewingID = item.id

        _ = NSApplication.shared
        let screen = NSHostingView(
            rootView: HStack {
                ReviewList(workspace: workspace)
                ReviewView(workspace: workspace, item: item)
            })
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 1200, height: 720), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = screen
        try await Task.sleep(for: .milliseconds(500))
        screen.layoutSubtreeIfNeeded()
        let shown = papers(in: screen)
        #expect(shown.count == 2)
        #expect(shown.allSatisfy { $0.highlightedSelections?.isEmpty == false })
        window.close()
    }

    @Test func 文字を読み取れないページを開ける() async throws {
        try writePDF(
            [.text(["1. 目的"]), .text(["2. 方法"]), .scan(["手書きの考察"]), .scan(["手書きの結論"])],
            to: folder.appending(path: "a.pdf"))
        let workspace = Workspace(
            readStudent: nil, cache: StudentCache(file: folder.appending(path: "cache/students.json")))
        workspace.open(folder)
        await workspace.settle()
        let report = try #require(workspace.partlyUnread.first)
        #expect(report.unreadablePagesTitle == "3〜4ページ")
        workspace.open(Place(report: report.id, page: 2, location: 0, length: 0))

        _ = NSApplication.shared
        let screen = NSHostingView(rootView: ReadingView(workspace: workspace))
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.titled],
            backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = screen
        try await Task.sleep(for: .milliseconds(500))
        screen.layoutSubtreeIfNeeded()
        let paper = try #require(papers(in: screen).first)
        let page = try #require(paper.currentDestination?.page)
        #expect(paper.document?.index(for: page) == 2)
        try snapshot(screen, "reading")
        window.contentView = NSHostingView(rootView: UnreadPageList(reports: [report]) { _ in })
        try await Task.sleep(for: .milliseconds(500))
        try snapshot(try #require(window.contentView), "list")
        window.close()
    }

    private func snapshot(_ view: NSView, _ name: String) throws {
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        let folder = URL(filePath: "build/screens")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let png = image.representation(using: .png, properties: [:])
        try png?.write(to: folder.appending(path: "\(name).png"))
    }

    private func papers(in view: NSView) -> [PaperView] {
        view.subviews.flatMap { ($0 as? PaperView).map { [$0] } ?? papers(in: $0) }
    }
}
