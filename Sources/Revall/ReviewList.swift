import RevallCore
import RevallDesign
import SwiftUI

/// 前回のコメントが修正されたかを、全員分まとめて確かめる一覧
struct ReviewList: View {
    private enum Order: String, CaseIterable {
        case comment = "コメントごと"
        case student = "学生ごと"
    }

    /// 1 つのコメントか、1 人の学生の分
    private struct Batch: Identifiable {
        let id: String
        let title: String
        var items: [ReviewItem]
    }

    @Bindable var workspace: Workspace
    @AppStorage("reviewOrder") private var order = Order.comment
    /// `nil` なら、すべて
    @State private var filter: FindingState?

    var body: some View {
        if let comparison = workspace.comparison {
            VStack(spacing: 0) {
                HStack(spacing: Space.s) {
                    states(comparison.items)
                    Spacer(minLength: 0)
                    Picker("並べ方", selection: $order) {
                        ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                }
                .padding(.horizontal, Space.m)
                .padding(.vertical, Space.s)
                list(comparison)
            }
        } else {
            ProgressView("前回のレポートと比較中…").frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func states(_ items: [ReviewItem]) -> some View {
        let counts = Dictionary(grouping: items, by: workspace.state(of:)).mapValues(\.count)
        return Picker("状態", selection: $filter) {
            Text("すべて（\(items.count)）").tag(FindingState?.none)
            ForEach([FindingState.remaining, .needsCheck, .fixed], id: \.self) { state in
                Text("\(state.title)（\(counts[state] ?? 0)）").tag(FindingState?.some(state))
            }
        }
        .labelsHidden()
        .fixedSize()
    }

    private func list(_ comparison: Comparison) -> some View {
        let shown = comparison.items.filter { filter == nil || workspace.state(of: $0) == filter }
        return List(selection: $workspace.reviewingID) {
            ForEach(batches(shown)) { batch in
                Section {
                    ForEach(batch.items) { item in row(item).tag(item.id) }
                } header: {
                    header(batch, all: comparison.items)
                }
            }
            if filter == nil, !comparison.missing.isEmpty {
                Section("修正版が見つからない学生（\(comparison.missing.count)人）") {
                    ForEach(comparison.missing, id: \.self) { id in
                        Text(workspace.previous?.report(id)?.title ?? id).foregroundStyle(.secondary)
                            .selectionDisabled()
                    }
                }
            }
        }
        .overlay {
            if shown.isEmpty, filter != nil || comparison.missing.isEmpty {
                ContentUnavailableView("コメントはありません", systemImage: "pencil.line")
            }
        }
    }

    private func batches(_ items: [ReviewItem]) -> [Batch] {
        var batches: [Batch] = []
        var places: [String: Int] = [:]
        for item in items {
            let id = order == .comment ? item.finding.id.uuidString : item.previous
            if let place = places[id] {
                batches[place].items.append(item)
            } else {
                places[id] = batches.count
                let title = order == .comment ? item.finding.text : name(of: item)
                batches.append(Batch(id: id, title: title, items: [item]))
            }
        }
        return batches
    }

    private func name(of item: ReviewItem) -> String { workspace.report(item.report)?.title ?? item.report }

    private func header(_ batch: Batch, all: [ReviewItem]) -> some View {
        let unsure = batch.items.filter { workspace.state(of: $0) == .needsCheck }
        let whole = all.filter {
            (order == .comment ? $0.finding.id.uuidString : $0.previous) == batch.id
        }
        let fixed = whole.count { workspace.state(of: $0) == .fixed }
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(batch.title).font(.headline).foregroundStyle(.primary).lineLimit(2).help(batch.title)
            Spacer(minLength: 0)
            Text("\(fixed)/\(whole.count)\(order == .comment ? "人" : "件")が修正済み")
                .font(.subheadline).fixedSize()
            Menu("操作", systemImage: "ellipsis.circle") {
                Button("要確認の\(unsure.count)件を修正済みにする") { workspace.decide(.fixed, for: unsure) }
                Button("要確認の\(unsure.count)件を未修正にする") { workspace.decide(.remaining, for: unsure) }
            }
            .labelStyle(.iconOnly)
            .menuStyle(.borderlessButton)
            .fixedSize()
            .disabled(unsure.isEmpty)
        }
    }

    private func row(_ item: ReviewItem) -> some View {
        // 残っている箇所を先に見せる
        let spot = item.spots.first { $0.state != .fixed } ?? item.spots.first
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            StateLabel(workspace.state(of: item)).labelStyle(.iconOnly).help(workspace.state(of: item).title)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(order == .comment ? name(of: item) : item.finding.text).lineLimit(1)
                if let spot {
                    excerpt("前回", spot.before)
                    if let now = spot.now { excerpt("今回", now) }
                }
            }
            Spacer(minLength: 0)
            if item.spots.count > 1 {
                Text("\(item.spots.count)か所").font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, Space.xs)
        .contextMenu {
            Button("修正済みにする") { workspace.decide(.fixed, for: [item]) }
            Button("未修正にする") { workspace.decide(.remaining, for: [item]) }
            if workspace.notebook.isDecided(item) {
                Divider()
                Button("自動判定に戻す") { workspace.decide(nil, for: [item]) }
            }
        }
    }

    private func excerpt(_ label: String, _ match: Match) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Text(label).foregroundStyle(.secondary)
            Text(
                MatchRow.excerpt(
                    before: String(match.before.suffix(8)), hit: match.hit,
                    after: String(match.after.prefix(20)))
            )
        }
        .font(.subheadline)
        .lineLimit(1)
    }
}

/// 下の帯。未修正のコメントを、今回のレポートに引き継ぐ
struct ReviewBar: View {
    let workspace: Workspace

    var body: some View {
        let count = workspace.carriable.count
        HStack(spacing: Space.m) {
            Text("未修正のコメントを引き継ぐと、同じ番号のまま今回のレポートに追加されます。")
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(count == 0 ? "未修正のコメントを引き継ぐ" : "未修正の\(count)件を引き継ぐ") {
                workspace.carryRemaining()
            }
            .buttonStyle(.borderedProminent)
            .disabled(count == 0)
            .fixedSize()
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(minHeight: 44)
    }
}
