import RevallCore
import RevallDesign
import SwiftUI

/// 付けた指摘の一覧。選ぶと、付けた箇所を表示する。ポップオーバーの中身にする
struct FindingList: View {
    @Bindable var workspace: Workspace
    @State private var removing: Finding?

    var body: some View {
        List(selection: $workspace.shownFindingID) {
            ForEach(workspace.notebook.findings) { finding in
                HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                    Text(finding.text).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                    Text("\(finding.targets.count)か所").font(.subheadline).foregroundStyle(.secondary)
                    Button("指摘を取り消す", systemImage: "trash") { removing = finding }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("この指摘を、付けたすべての箇所から外す")
                }
                .help(finding.text)
                .tag(finding.id)
            }
        }
        .overlay {
            if workspace.notebook.findings.isEmpty {
                ContentUnavailableView(
                    "付けた指摘はありません", systemImage: "pencil.line", description: Text("検索した箇所にまとめて付けられます"))
            }
        }
        .frame(width: 360, height: 300)
        .confirmationDialog(
            "この指摘を取り消しますか？", isPresented: isRemoving, presenting: removing
        ) { finding in
            Button("取り消す", role: .destructive) { workspace.remove(finding.id) }
        } message: { finding in
            Text("「\(finding.text)」を、付けた\(finding.targets.count)か所すべてから外します。")
        }
    }

    private var isRemoving: Binding<Bool> {
        Binding {
            removing != nil
        } set: { isShown in
            if !isShown { removing = nil }
        }
    }
}
