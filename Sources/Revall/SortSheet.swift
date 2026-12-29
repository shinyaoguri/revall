import RevallCore
import RevallDesign
import SwiftUI

/// 内容で分けるレポートの範囲
struct SortScope: Identifiable {
    /// `nil` なら全員
    let pile: Pile.ID?
    var id: String { pile.map { "pile/\($0)" } ?? "all" }
}

/// 内容の近さで分けた案を見せ、確かめてから山にする
struct SortSheet: View {
    let workspace: Workspace
    let scope: SortScope
    @Environment(\.dismiss) private var dismiss
    @State private var grouping: Grouping?
    @State private var isWorking = true
    @State private var choice = 0

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(title).font(.title3.weight(.semibold))
            if isWorking {
                ProgressView("内容を比較中…")
                    .frame(maxWidth: .infinity, minHeight: 160)
            } else if let grouping {
                proposal(grouping)
            } else {
                Text("グループに分けられませんでした。内容の違いが小さいか、文字を読み取れるレポートが\(Grouping.minimumReports)件未満です。")
                    .fixedSize(horizontal: false, vertical: true)
            }
            buttons
        }
        .padding(Space.l)
        .frame(width: 480)
        .task {
            grouping = await workspace.grouping(in: scope.pile)
            choice = grouping?.recommended ?? 0
            isWorking = false
        }
    }

    private var title: String {
        scope.pile.map { "「\(Pile.name(of: $0))」を内容でグループ分け" } ?? "内容でグループ分け"
    }

    @ViewBuilder private func proposal(_ grouping: Grouping) -> some View {
        let option = grouping.options[choice]
        Text("似た言葉が使われているレポートをまとめます。")
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
        Stepper("グループ数：\(option.piles.count)", value: $choice, in: 0...(grouping.options.count - 1))
            .fixedSize()
        if option.isVague {
            Label("内容の違いが小さいため、正しく分かれていない可能性があります。", systemImage: "questionmark.circle")
        }
        List {
            ForEach(Array(option.piles.enumerated()), id: \.offset) { _, pile in
                row(
                    pile.name.isEmpty ? "新規グループ" : pile.name, count: pile.reports.count,
                    detail: pile.words.isEmpty
                        ? "共通するキーワードはありません" : "キーワード：" + pile.words.joined(separator: "、"))
            }
            if !option.rest.isEmpty {
                row(
                    Pile.name(of: scope.pile ?? Arrangement.unsorted), count: option.rest.count,
                    detail: "ほかに似たレポートがないか、文字を読み取れないレポート")
            }
        }
        .frame(height: 260)
        Text(
            (scope.pile == nil ? "現在のグループは置き換えられます。" : "")
                + "「編集」メニューの「取り消す」で元に戻せます。"
        )
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func row(_ name: String, count: Int, detail: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.headline)
                Spacer()
                Text("\(count)人").foregroundStyle(.secondary)
            }
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        HStack {
            ProcessingPlaceLabel(.thisMac)
            Spacer()
            if !isWorking, grouping == nil {
                Button("閉じる") { dismiss() }.keyboardShortcut(.defaultAction)
            } else {
                Button("キャンセル", role: .cancel) { dismiss() }.keyboardShortcut(.cancelAction)
                Button("適用") {
                    if let grouping { workspace.adopt(grouping.options[choice], in: scope.pile) }
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(grouping == nil)
            }
        }
    }
}
