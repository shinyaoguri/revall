import Foundation
import Testing

@testable import Revall

@MainActor @Suite struct AppUpdateTests {
    @Test func 準備ができるまで知らせず更新も始めない() {
        let update = AppUpdate()
        #expect(update.ready == nil)
        #expect(!update.canCheck)
        update.install()
        #expect(update.ready == nil)
    }

    @Test func 終了を取り消しても知らせは残りもう一度更新できる() {
        let update = AppUpdate()
        var installs = 0
        update.prepare(AppUpdate.Ready(version: "0.2.0", page: nil) { installs += 1 })
        #expect(update.ready?.version == "0.2.0")
        #expect(installs == 0)

        update.install()
        #expect(update.ready?.version == "0.2.0")
        update.install()
        #expect(installs == 2)
    }

    @Test(arguments: ["0.0.1", "0.1.0", "1.0.0", "0.10.0"])
    func リリースした版は更新を使う(version: String) {
        #expect(AppUpdate.isEnabled(version: version))
    }

    @Test(arguments: [nil, "", "0.0.0", "1", "1.0", "1..0", "1.0.0-beta", "一.0.0"])
    func 手元で組み立てたものと版が読めないものは更新を使わない(version: String?) {
        #expect(!AppUpdate.isEnabled(version: version))
    }

    @Test func 更新を使わないアプリでは確認を始めない() {
        let updater = Updater()
        updater.start(version: "0.0.0")
        updater.check()
        #expect(!updater.update.canCheck)
    }
}
