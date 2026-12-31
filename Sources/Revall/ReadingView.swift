import RevallCore
import RevallDesign
import SwiftUI

/// 開いたレポートを、横に並べて読む
struct ReadingView: View {
    @Bindable var workspace: Workspace

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Space.s) {
                alignment
                Spacer(minLength: 0)
                Toggle(
                    workspace.isAdding ? "並べるレポートを選択してください" : "並べて表示",
                    systemImage: "plus.rectangle.on.rectangle", isOn: $workspace.isAdding
                )
                .toggleStyle(.button)
                .help("次に選択したレポートを並べて表示（⌘クリックでも可）")
                Button("すべて閉じる") { workspace.closeAll() }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            Divider()
            HStack(spacing: 0) {
                ForEach(Array(workspace.opened.enumerated()), id: \.element.id) { index, slot in
                    if index > 0 { Divider() }
                    if let report = workspace.report(slot.place.report) {
                        PaneView(workspace: workspace, slot: slot, report: report, order: index + 1)
                    }
                }
            }
        }
    }

    /// 節の見出しは推測なので、見つかったものだけを出す
    @ViewBuilder private var alignment: some View {
        let headings = workspace.alignable
        let isShort = headings.count <= 5 && headings.map(\.count).reduce(0, +) <= 20
        let picker = Picker("表示位置", selection: aligned) {
            Text("検索結果").tag(String?.none)
            ForEach(headings, id: \.self) { Text($0).tag(String?.some($0)) }
            if let current = workspace.aligned, !headings.contains(current) {
                Text(current).tag(String?.some(current))
            }
        }
        .fixedSize()
        if isShort { picker.pickerStyle(.segmented) } else { picker.pickerStyle(.menu) }
    }

    private var aligned: Binding<String?> {
        Binding {
            workspace.aligned
        } set: {
            workspace.align(to: $0)
        }
    }
}

/// 並べた紙面の 1 つ
private struct PaneView: View {
    let workspace: Workspace
    let slot: Workspace.Opened
    let report: Report
    let order: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                OrderBadge(order)
                VStack(alignment: .leading, spacing: 0) {
                    Text(report.title).font(.headline)
                    Text(report.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .help(report.id)
                Spacer(minLength: 0)
                Button("前のレポート", systemImage: "chevron.left") { workspace.step(slot.id, by: -1) }
                Button("次のレポート", systemImage: "chevron.right") { workspace.step(slot.id, by: 1) }
                Button("閉じる", systemImage: "xmark") { workspace.close(slot.id) }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            notes
            PageView(
                report: report, place: slot.place, hits: hits, isAligned: workspace.aligned != nil,
                marks: workspace.marks(on: report))
        }
        .frame(maxWidth: .infinity)
    }

    private var unreadNote: String? {
        if report.text.hasNoText { return "文字を読み取れないため、検索できません" }
        guard !report.text.unreadablePages.isEmpty else { return nil }
        return "\(report.unreadablePagesTitle)は文字を読み取れないため、検索できません"
    }

    private var hits: [Place] { workspace.result.matches.map(\.place).filter { $0.report == report.id } }

    /// 文字を読み取れないこと、見出しが無いこと、付けた指摘
    @ViewBuilder private var notes: some View {
        let items = workspace.notebook.items(for: report.id)
        let shown = 3
        if unreadNote != nil || workspace.lacksAligned(report.id) || !items.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let unreadNote { Label(unreadNote, systemImage: "exclamationmark.triangle") }
                if let heading = workspace.aligned, workspace.lacksAligned(report.id) {
                    Label("「\(heading)」の見出しが見つかりません", systemImage: "questionmark.circle")
                }
                ForEach(items.prefix(shown), id: \.number) { item in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        RedPenMark(item.number)
                        Text(item.text).lineLimit(1).help(item.text)
                    }
                }
                if items.count > shown {
                    let rest = items.dropFirst(shown).map { "\($0.number)　\($0.text)" }
                    Text("ほか\(rest.count)件").foregroundStyle(.secondary)
                        .help(rest.joined(separator: "\n"))
                }
            }
            .font(.subheadline)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Space.m)
            .padding(.bottom, Space.s)
        }
    }
}
