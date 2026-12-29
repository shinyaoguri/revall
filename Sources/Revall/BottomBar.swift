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
                Text("コメント「\(finding.text)」を表示中").lineLimit(1).help(finding.text)
                Button("表示を終了") { workspace.shownFindingID = nil }.fixedSize()
            } else if let reports = workspace.filtered?.passing.count, !workspace.isSearching,
                workspace.selection.isEmpty
            {
                // 文字数や見出しだけの条件では、コメントを追加する箇所が無い
                Text("\(reports)件のレポートが条件に一致").fixedSize()
                Button("グループにまとめる") { workspace.gather() }.fixedSize().disabled(reports == 0)
            } else if workspace.canChoose {
                SelectionBar(count: workspace.selection) {
                    workspace.gather()
                } action: {
                    isWriting = true
                }
                .popover(isPresented: $isWriting, arrowEdge: .top) { editor }
            }
            if showsSize {
                Slider(value: $size, in: MapLayout.sizes) {
                    Text("アイコンサイズ")
                } minimumValueLabel: {
                    Image(systemName: "square.grid.3x3")
                } maximumValueLabel: {
                    Image(systemName: "square.grid.2x2")
                }
                .labelsHidden()
                .controlSize(.small)
                .frame(width: 150)
                .help("アイコンサイズ")
            }
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(minHeight: 44)
    }

    /// 小さな紙だけでは誰か分からないので、名前と一致した文を出す
    private var note: AttributedString {
        guard let id = workspace.peeked, let report = workspace.report(id) else {
            return AttributedString("クリックすると開きます。⌘クリックすると並べて表示します。")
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
