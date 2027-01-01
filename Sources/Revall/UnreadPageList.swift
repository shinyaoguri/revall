import RevallCore
import RevallDesign
import SwiftUI

/// 一部のページだけ文字を読み取れないレポートの一覧。選ぶと、そのページを開く。ポップオーバーの中身にする
struct UnreadPageList: View {
    let reports: [Report]
    let open: (Place) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(reports) { report in
                Button {
                    let page = report.text.unreadablePages.first ?? 0
                    open(Place(report: report.id, page: page, location: 0, length: 0))
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(report.title)
                            Text(report.subtitle).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text(report.unreadablePagesTitle).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .help(report.id)
            }
            Divider()
            Text("スキャンや手書きのほか、図や写真だけのページも含みます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(Space.m)
        }
        .frame(width: 360, height: 300)
    }
}
