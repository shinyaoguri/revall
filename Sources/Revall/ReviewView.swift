import RevallCore
import RevallDesign
import SwiftUI

/// 前回と今回の紙面を左右に並べ、1 つのコメントが修正されたかを確かめる
struct ReviewView: View {
    let workspace: Workspace
    let item: ReviewItem
    /// 見ている箇所。同じコメントが、1 人に何か所も付いていることがある
    @State private var index = 0

    private var spot: ReviewSpot? {
        item.spots.isEmpty ? nil : item.spots[min(index, item.spots.count - 1)]
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HStack(spacing: 0) {
                pane(
                    "前回", in: workspace.previous, report: item.previous, place: spot?.before.place,
                    lost: "前回のPDFが変更されたため、箇所を表示できません")
                Divider()
                pane(
                    "今回", in: workspace, report: item.report, place: spot?.now?.place,
                    lost: "該当する箇所が見つかりません")
            }
        }
        .onChange(of: item.id, initial: true) {
            index = item.spots.firstIndex { $0.state != .fixed } ?? 0
        }
    }

    private var header: some View {
        HStack(spacing: Space.s) {
            RedPenMark(item.number)
            VStack(alignment: .leading, spacing: 0) {
                Text(item.finding.text).font(.headline).lineLimit(2).help(item.finding.text)
                Text(workspace.report(item.report)?.title ?? item.report)
                    .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
            if item.spots.count > 1 {
                Stepper(
                    "\(min(index, item.spots.count - 1) + 1)/\(item.spots.count)か所", value: $index,
                    in: 0...(item.spots.count - 1)
                )
                .fixedSize()
            }
            Picker("状態", selection: state) {
                Text(FindingState.remaining.title).tag(ReviewState.remaining)
                Text(FindingState.needsCheck.title).tag(ReviewState.needsCheck)
                Text(FindingState.fixed.title).tag(ReviewState.fixed)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
    }

    private var state: Binding<ReviewState> {
        Binding {
            workspace.notebook.state(of: item)
        } set: {
            workspace.decide($0, for: [item])
        }
    }

    @ViewBuilder private func pane(
        _ title: String, in source: Workspace?, report id: Report.ID, place: Place?, lost: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(title).font(.headline)
                if place == nil { Label(lost, systemImage: "questionmark.circle").font(.subheadline) }
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            if let source, let report = source.report(id) {
                PageView(
                    report: report, place: place ?? .top(of: id), hits: place.map { [$0] } ?? [],
                    isAligned: false, marks: source.marks(on: report))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}
