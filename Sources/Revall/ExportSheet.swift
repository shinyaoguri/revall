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
        Text("赤ペン入りのPDFを書き出す").font(.title3.weight(.semibold))
        Text(targets.isEmpty ? "指摘を付けたレポートがありません。" : "\(targets.count)件を、元と同じファイル名で書き出します。")
        Text("本文に赤い下線と番号を入れ、最後に指摘の一覧を付けます。選んだ場所に新しいフォルダを作り、元のPDFは変えません。")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        Picker("書き出す山", selection: $pile) {
            Text("すべて").tag(Pile.ID?.none)
            ForEach(workspace.piles) { Text($0.name).tag(Pile.ID?.some($0.id)) }
        }
        .fixedSize()
        Toggle("指摘のないレポートも、そのまま入れる", isOn: $includesUnmarked)
        if workspace.lostTargets > 0 {
            Label(
                "PDFが変わったか見つからないため、\(workspace.lostTargets)か所の指摘は入りません。",
                systemImage: "exclamationmark.triangle")
        }
        HStack {
            Spacer()
            Button("キャンセル", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
            Button("保存先を選ぶ…") { isChoosing = true }
                .keyboardShortcut(.defaultAction)
                .disabled(targets.isEmpty)
        }
        .fileImporter(isPresented: $isChoosing, allowedContentTypes: [.folder]) { choice in
            switch choice {
            case .success(let url): workspace.export(targets, to: url)
            case .failure(let error): workspace.problem = "保存先を選べませんでした。\(error.localizedDescription)"
            }
            // 失敗の知らせは主画面に出るので、シートを閉じて見えるようにする
            if workspace.problem != nil { dismiss() }
        }
    }

    @ViewBuilder private func writing(_ progress: (done: Int, total: Int)) -> some View {
        ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1))) {
            Text("書き出しています（\(progress.done)/\(progress.total)）")
        }
        HStack {
            Spacer()
            Button("やめる", role: .cancel) { workspace.cancelExport() }.keyboardShortcut(.cancelAction)
        }
    }

    @ViewBuilder private func finished(_ outcome: ExportOutcome) -> some View {
        Text(outcome.isCancelled ? "途中でやめました" : "書き出しました").font(.title3.weight(.semibold))
        Text("\(outcome.written)件を「\(outcome.folder.lastPathComponent)」に入れました。")
            .fixedSize(horizontal: false, vertical: true)
        if !outcome.failures.isEmpty {
            Label("\(outcome.failures.count)件は書き出せませんでした。", systemImage: "exclamationmark.triangle")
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
