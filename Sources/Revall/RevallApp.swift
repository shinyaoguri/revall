import AppKit
import RevallDocuments
import SwiftUI

@main
struct RevallApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var isChoosing = false
    @State private var isExporting = false
    @State private var sorting: SortScope?
    @State private var workspace: Workspace

    init() {
        var readStudent: Workspace.ReadStudent?
        if StudentReader.isAvailable { readStudent = StudentReader.student(firstPage:fileName:) }
        _workspace = State(initialValue: Workspace(readStudent: readStudent))
    }

    var body: some Scene {
        Window("revall", id: "main") {
            MainView(
                workspace: workspace, isChoosing: $isChoosing, isExporting: $isExporting, sorting: $sorting
            )
            .frame(minWidth: 900, minHeight: 500)
        }
        .defaultSize(width: 1200, height: 720)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("フォルダを開く…") { isChoosing = true }.keyboardShortcut("o")
                Button("赤ペン入りPDFを書き出す…") { isExporting = true }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(workspace.reports.isEmpty)
            }
            CommandGroup(before: .toolbar) {
                Button("フォルダを読み直す") {
                    if let folder = workspace.folder { workspace.open(folder.url) }
                }
                .keyboardShortcut("r")
                .disabled(workspace.folder == nil)
            }
            CommandMenu("レポート") {
                Button("内容で分ける…") { sorting = SortScope(pile: nil) }
                    .disabled(workspace.reports.isEmpty)
                Divider()
                Button("次の人") { step(by: 1) }.keyboardShortcut("]")
                Button("前の人") { step(by: -1) }.keyboardShortcut("[")
                Divider()
                Button("全体に戻る") { workspace.closeAll() }
                    .keyboardShortcut("0")
                    .disabled(workspace.opened.isEmpty)
            }
            CommandGroup(after: .help) {
                Button("部品の見本") { openWindow(id: "catalog") }
            }
        }

        Window("部品の見本", id: "catalog") { CatalogView() }
            .windowResizability(.contentSize)
            .defaultLaunchBehavior(.suppressed)
    }

    /// 並べているときは、最後に加えた右端を替える
    private func step(by direction: Int) {
        if let slot = workspace.opened.last { workspace.step(slot.id, by: direction) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` で直接起動したときも、普通のアプリとして前面に出す
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
