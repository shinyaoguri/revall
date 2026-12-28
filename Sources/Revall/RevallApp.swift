import AppKit
import SwiftUI

@main
struct RevallApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        Window("revall", id: "main") {
            MainView().frame(minWidth: 900, minHeight: 500)
        }
        .defaultSize(width: 1100, height: 640)

        Window("部品の見本", id: "catalog") { CatalogView() }
            .windowResizability(.contentSize)
            .defaultLaunchBehavior(.suppressed)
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
