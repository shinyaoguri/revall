import AppKit
import RevallDesign
import SwiftUI
import UniformTypeIdentifiers

/// 赤ペン入りの PDF を、学生ごとに書き出す
struct ExportSheet: View {
    let workspace: Workspace
    @Environment(\.dismiss) private var dismiss
    @State private var includesUnmarked = false
    @State private var pile: Pile.ID?
    @State private var isChoosing = false

    private var targets: [Report] {
        workspace.exportTargets(in: pile, includingUnmarked: includesUnmarked)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let progress = workspace.exporting {
                writing(progress)
            } else if let outcome = workspace.exported {
                finished(outcome)
            } else {
                settings
            }
        }
        .padding(Space.l)
        .frame(width: 440)
        .interactiveDismissDisabled(workspace.exporting != nil)
        .onDisappear { workspace.forgetExport() }
    }

    @ViewBuilder private var settings: some View {
        Text("コメント付きPDFを書き出す").font(.title3.weight(.semibold))
        Text(targets.isEmpty ? "コメントのあるレポートがありません。" : "\(targets.count)個のPDFを書き出します。")
        Text("コメントした箇所に赤い下線と番号が付き、最後のページにコメントの一覧が入ります。元のPDFは変更されません。")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        if !workspace.isUnsorted {
            Picker("グループ", selection: $pile) {
                Text("すべて").tag(Pile.ID?.none)
                ForEach(workspace.piles) { Text($0.name).tag(Pile.ID?.some($0.id)) }
            }
            .fixedSize()
        }
        Toggle("コメントのないレポートも含める", isOn: $includesUnmarked)
        if workspace.lostTargets > 0 {
            Label(
                "PDFが変更されたか見つからないため、\(workspace.lostTargets)か所のコメントは含まれません。",
                systemImage: "exclamationmark.triangle")
        }
        HStack {
            Spacer()
            Button("キャンセル", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("保存先を選択…") { isChoosing = true }
                .keyboardShortcut(.defaultAction)
                .disabled(targets.isEmpty)
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { choice in
            switch choice {
            case .success(let url): workspace.export(targets, to: url)
            case .failure(let error): workspace.problem = "保存先を選択できませんでした。\(error.localizedDescription)"
            }
            // 失敗の知らせは主画面に出るので、シートを閉じて見えるようにする
            if workspace.problem != nil { dismiss() }
        }
    }

    @ViewBuilder private func writing(_ progress: (done: Int, total: Int)) -> some View {
        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
            Text("書き出し中…（\(progress.done)/\(progress.total)）")
        }
        HStack {
            Spacer()
            Button("キャンセル", role: .cancel) { workspace.cancelExport() }.keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder private func finished(_ outcome: ExportOutcome) -> some View {
        Text(outcome.isCancelled ? "書き出しをキャンセルしました" : "書き出しが完了しました").font(.title3.weight(.semibold))
        Text("\(outcome.written)個のPDFを「\(outcome.folder.lastPathComponent)」に保存しました。")
            .fixedSize(horizontal: false, vertical: true)
        if !outcome.failures.isEmpty {
            Label("\(outcome.failures.count)個のPDFを書き出せませんでした。", systemImage: "exclamationmark.triangle")
            List(outcome.failures) { failure in
                VStack(alignment: .leading) {
                    Text(failure.path)
                    Text(failure.reason).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(height: 140)
        }
        HStack {
            Spacer()
            Button("Finderで表示") { NSWorkspace.shared.activateFileViewerSelecting([outcome.folder]) }
            Button("完了") { dismiss() }.keyboardShortcut(.defaultAction)
        }
    }
}
