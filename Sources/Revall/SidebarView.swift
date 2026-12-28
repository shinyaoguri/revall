import RevallCore
import RevallDesign
import SwiftUI

/// 左の列。フォルダごとのレポートと、付けた指摘
struct SidebarView: View {
    @Bindable var workspace: Workspace
    @State private var removing: Finding?

    var body: some View {
        List(selection: $workspace.scope) {
            if workspace.folder != nil {
                Section("レポート") {
                    Label("すべて", systemImage: "doc.on.doc")
                        .badge(workspace.reports.count)
                        .tag(Workspace.Scope.all)
                    ForEach(workspace.groups, id: \.self) { name in
                        Label(name, systemImage: "folder")
                            .badge(workspace.reports.count { $0.file.group == name })
                            .tag(Workspace.Scope.group(name))
                    }
                }
            }
            if !workspace.notebook.findings.isEmpty {
                Section("付けた指摘") {
                    ForEach(workspace.notebook.findings) { finding in
                        Label(finding.text, systemImage: "pencil.line")
                            .lineLimit(1)
                            .badge(finding.targets.count)
                            .help(finding.text)
                            .tag(Workspace.Scope.finding(finding.id))
                            .contextMenu {
                                Button("指摘を取り消す…", role: .destructive) { removing = finding }
                            }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) { status }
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

    @ViewBuilder private var status: some View {
        if workspace.namesLeft > 0 {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("学生名を読み取り中（残り\(workspace.namesLeft)）").font(.subheadline)
                ProcessingPlaceLabel(.thisMac)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Space.m)
        } else if workspace.folder != nil, !workspace.canReadNames {
            Text("Apple Intelligenceを使えないため、学生名の代わりにファイル名を表示しています。")
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(Space.m)
        }
    }
}
