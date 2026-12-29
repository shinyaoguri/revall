import RevallCore
import RevallDesign
import SwiftUI

/// 画面の下の帯。左はポインタを重ねたレポート、右は対象にまとめて行う動作
struct BottomBar: View {
    let workspace: Workspace
    /// 俯瞰の紙の大きさを変えるつまみを出す
    let showsSize: Bool
    @AppStorage(MapLayout.sizeKey) private var size = MapLayout.standardSize
    @State private var isWriting = false
    @State private var draft = ""

    var body: some View {
        HStack(spacing: Space.m) {
            Text(note).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
            if let finding = workspace.shownFinding {
                Text("付けた指摘「\(finding.text)」を表示中").lineLimit(1).help(finding.text)
                Button("表示を終える") { workspace.shownFindingID = nil }.fixedSize()
            } else if workspace.isSearching, !workspace.result.matches.isEmpty {
                SelectionBar(count: workspace.selection) {
                    workspace.gather()
                } action: {
                    isWriting = true
                }
                .popover(isPresented: $isWriting, arrowEdge: .top) { editor }
            }
            if showsSize {
                Slider(value: $size, in: MapLayout.sizes) {
                    Text("紙の大きさ")
                } minimumValueLabel: {
                    Image(systemName: "square.grid.3x3")
                } maximumValueLabel: {
                    Image(systemName: "square.grid.2x2")
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 150)
                .help("俯瞰に並べる紙の大きさ")
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(minHeight: 44)
    }

    /// 小さな紙だけでは誰か分からないので、名前と一致した文を出す
    private var note: AttributedString {
        guard let id = workspace.peeked, let report = workspace.report(id) else {
            return AttributedString("レポートを選ぶと中身を開きます。⌘を押しながら選ぶと、横に並びます。")
        }
        var name = AttributedString(report.title + "　")
        name.inlinePresentationIntent = .stronglyEmphasized
        guard let match = workspace.result.matches.first(where: { $0.place.report == id }) else {
            return name + AttributedString(report.subtitle)
        }
        return name + MatchRow.excerpt(before: match.before, hit: match.hit, after: match.after)
    }

    private var editor: some View {
        // 音声入力と文章の整形は、まだ作っていない
        FindingEditor(
            count: workspace.selection, place: .thisMac, text: $draft, dictate: nil,
            cancel: { isWriting = false },
            apply: {
                workspace.apply(draft)
                draft = ""
                isWriting = false
            })
    }
}
