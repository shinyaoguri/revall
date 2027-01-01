import RevallDesign
import SwiftUI

/// 新しい版の準備ができたことを知らせる帯
struct UpdateBar: View {
    @Environment(AppUpdate.self) private var update: AppUpdate?
    @Environment(Desk.self) private var desk: Desk?

    var body: some View {
        if let update, let ready = update.ready {
            HStack(spacing: Space.m) {
                Label("新しいバージョン \(ready.version) をインストールできます", systemImage: "arrow.down.app")
                if let page = ready.page { Link("リリースノート", destination: page) }
                Spacer()
                Button("インストールして再起動") { update.install() }
                    .disabled(desk?.isExporting == true)
                    .help("再起動しない場合は、次にrevallを終了したときにインストールされます")
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
        }
    }
}
