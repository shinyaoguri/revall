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
                    Button("コメントを削除", systemImage: "trash") { removing = finding }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help("コメントをすべての箇所から削除")
                }
                .help(finding.text)
                .tag(finding.id)
            }
        }
        .overlay {
            if workspace.notebook.findings.isEmpty {
                ContentUnavailableView(
                    "コメントはありません", systemImage: "pencil.line", description: Text("検索結果にまとめて追加できます。"))
            }
        }
        .frame(width: 360, height: 300)
        .confirmationDialog(
            "このコメントを削除しますか？", isPresented: isRemoving, presenting: removing
        ) { finding in
            Button("削除", role: .destructive) { workspace.remove(finding.id) }
        } message: { finding in
            Text("「\(finding.text)」を、\(finding.targets.count)か所すべてから削除します。")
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
