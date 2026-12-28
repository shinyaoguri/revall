import CoreGraphics
import RevallDesign
import SwiftUI

/// 俯瞰の寸法。全員が 1 画面に収まる中で、一番大きい紙の幅を選ぶ
struct MapLayout: Equatable {
    /// 横に並べる山の数
    let columns: Int
    /// 紙の幅
    let thumb: CGFloat

    static let gap = Space.s
    static let headerHeight: CGFloat = 28
    private static let pileWidth: CGFloat = 320
    /// 大きいものから試す。一番小さくても収まらなければ、スクロールする
    private static let widths = stride(from: CGFloat(72), through: 24, by: -4)

    /// 名前を出しても読める大きさ
    var showsNames: Bool { thumb >= 56 }
    var cell: CGSize { Self.cell(thumb) }

    /// - Parameter counts: 山ごとの人数。新しい山を作る枠は 0
    init(area: CGSize, counts: [Int]) {
        let width = area.width - Space.m * 2
        let columns = max(1, min(counts.count, Int((width + Space.m) / (Self.pileWidth + Space.m))))
        let inner = (width - CGFloat(columns - 1) * Space.m) / CGFloat(columns) - Space.m * 2
        self.columns = columns
        thumb =
            Self.widths.first { thumb in
                Self.height(of: counts, columns: columns, inner: inner, thumb: thumb) <= area.height
            } ?? 24
    }

    static func cell(_ thumb: CGFloat) -> CGSize {
        CGSize(width: thumb, height: ReportThumb.height(for: thumb) + (thumb >= 56 ? 18 : 0))
    }

    static func perRow(in width: CGFloat, thumb: CGFloat) -> Int {
        max(1, Int((width + gap) / (thumb + gap)))
    }

    private static func height(of counts: [Int], columns: Int, inner: CGFloat, thumb: CGFloat) -> CGFloat {
        let perRow = perRow(in: inner, thumb: thumb)
        let rows = stride(from: 0, to: counts.count, by: columns).map { start in
            let most = counts[start..<min(start + columns, counts.count)].max() ?? 0
            let lines = max(1, (most + perRow - 1) / perRow)
            return headerHeight + CGFloat(lines) * (cell(thumb).height + gap) + Space.m * 2
        }
        return rows.reduce(Space.m) { $0 + $1 + Space.m }
    }
}

/// 同じ大きさのものを、左上から折り返して並べる
struct WrapLayout: Layout {
    let cell: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        // 幅を決めずに聞かれたら (無限大も含む)、1 列に並べた幅を答える
        let row = CGFloat(max(subviews.count, 1)) * (cell.width + MapLayout.gap) - MapLayout.gap
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? row
        let perRow = MapLayout.perRow(in: width, thumb: cell.width)
        let lines = max(1, (subviews.count + perRow - 1) / perRow)
        return CGSize(width: width, height: CGFloat(lines) * (cell.height + MapLayout.gap) - MapLayout.gap)
    }

    func placeSubviews(
        in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
    ) {
        let perRow = MapLayout.perRow(in: bounds.width, thumb: cell.width)
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(index % perRow) * (cell.width + MapLayout.gap),
                    y: bounds.minY + CGFloat(index / perRow) * (cell.height + MapLayout.gap)),
                proposal: ProposedViewSize(cell))
        }
    }
}
