import AppKit
import SwiftUI

@main
struct RevallApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @Environment(\.openWindow) private var openWindow
    @State private var updater: Updater

    init() {
        let updater = Updater()
        _updater = State(initialValue: updater)
        updater.start()
    }

    /// メニューが効く、前面のウィンドウ
    private var front: WindowState? { delegate.desk.front }
    private var workspace: Workspace? { front?.workspace }

    var body: some Scene {
        WindowGroup("revall", id: ReportWindow.id, for: WindowState.ID.self) { $request in
            ReportWindow(desk: delegate.desk, request: request)
        }
        .defaultSize(width: 1200, height: 720)
        // 開いていたタブは `Desk` が覚える。Mac の設定によって、二重に開いたり開かなかったりしない
        .restorationBehavior(.disabled)
        .environment(updater.update)
        .environment(delegate.desk)
        .commands {
            CommandGroup(after: .appInfo) {
                if updater.update.ready == nil {
                    Button("アップデートを確認…") { updater.check() }.disabled(!updater.update.canCheck)
                } else {
                    Button("インストールして再起動") { updater.update.install() }.disabled(delegate.desk.isExporting)
                }
            }
            CommandGroup(replacing: .newItem) {
                Button("新規ウインドウ") { delegate.desk.newWindow() }.keyboardShortcut("n")
                Button("新規タブ") { delegate.desk.newTab() }.keyboardShortcut("t")
                Button("フォルダを開く…") {
                    if let front { front.isChoosing = true } else { delegate.desk.newWindow() }
                }
                .keyboardShortcut("o")
                Divider()
                Button("コメント付きPDFを書き出す…") { front?.isExporting = true }
                    .keyboardShortcut("e", modifiers: [.command, .shift])
                    .disabled(workspace?.reports.isEmpty ?? true)
            }
            CommandGroup(before: .toolbar) {
                Button("フォルダを再読み込み") {
                    if let workspace, let folder = workspace.folder { workspace.open(folder.url) }
                }
                .keyboardShortcut("r")
                .disabled(workspace?.folder == nil)
            }
            CommandMenu("レポート") {
                Button("内容でグループ分け…") { front?.sorting = SortScope(pile: nil) }
                    .disabled(workspace?.reports.isEmpty ?? true)
                Divider()
                Button("前回のレポートと比較…") { front?.isChoosingPrevious = true }
                    .disabled(workspace?.reports.isEmpty ?? true)
                Button("比較を終了") { workspace?.stopComparing() }
                    .disabled(workspace?.previous == nil)
                Divider()
                Button("次のレポート") { step(by: 1) }.keyboardShortcut("]")
                Button("前のレポート") { step(by: -1) }.keyboardShortcut("[")
                Divider()
                Button("すべて閉じる") { workspace?.closeAll() }
                    .keyboardShortcut("0")
                    .disabled(workspace?.opened.isEmpty ?? true)
            }
            #if DEBUG
                CommandGroup(after: .help) {
                    Button("部品の見本") { openWindow(id: "catalog") }
                }
            #endif
        }

        // 開発で部品を確かめるためのもの。配るアプリには入れない
        #if DEBUG
            Window("部品の見本", id: "catalog") { CatalogView() }
                .windowResizability(.contentSize)
                .defaultLaunchBehavior(.suppressed)
        #endif
    }

    /// 並べているときは、最後に加えた右端を替える
    private func step(by direction: Int) {
        if let workspace, let slot = workspace.opened.last { workspace.step(slot.id, by: direction) }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private(set) lazy var desk = Desk()

    func applicationDidFinishLaunching(_ notification: Notification) {
        // `swift run` で直接起動したときも、普通のアプリとして前面に出す
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        desk.quit()
        return .terminateNow
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
