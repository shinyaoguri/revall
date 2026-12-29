import CoreGraphics
import RevallDesign
import SwiftUI

/// 俯瞰の寸法。紙の大きさは下の帯のつまみで選び、狭いときだけ小さくする
struct MapLayout: Equatable {
    static let sizeKey = "thumbSize"
    static let standardSize = 112.0
    static let sizes = 40.0...160.0

    /// 横に並べる山の数
    let columns: Int
    /// 紙の幅
    let thumb: CGFloat
    /// 1 つも分けていないので、山の箱を出さない
    let isPlain: Bool

    static let gap = Space.m
    static let headerHeight: CGFloat = 28
    private static let pileWidth: CGFloat = 320

    /// 名前を出しても読める大きさ
    var showsNames: Bool { thumb >= 72 }
    var cell: CGSize {
        let names = showsNames ? ReportThumb.nameHeight : 0
        return CGSize(width: thumb, height: ReportThumb.height(for: thumb) + names)
    }

    /// - Parameter piles: 新しい山を作る枠も含めた数
    init(width: CGFloat, piles: Int, isPlain: Bool, size: CGFloat) {
        let width = width - Space.m * 2
        // 1 つの山に、3 人は並ぶようにする
        let pile = max(Self.pileWidth, (size + Self.gap) * 3 + Space.m * 2)
        columns = isPlain ? 1 : max(1, min(piles, Int((width + Space.m) / (pile + Space.m))))
        let inner =
            (width - CGFloat(columns - 1) * Space.m) / CGFloat(columns) - (isPlain ? 0 : Space.m * 2)
        // 紙面を開いて俯瞰が細くなっても、横に 2 人は並べる
        thumb = max(CGFloat(Self.sizes.lowerBound), min(size, ((inner - Self.gap) / 2).rounded(.down)))
        self.isPlain = isPlain
    }

    static func perRow(in width: CGFloat, thumb: CGFloat) -> Int {
        max(1, Int((width + gap) / (thumb + gap)))
    }
}

/// 同じ大きさのものを、左上から折り返して並べる。1 行に収まらないときは、右端まで均等に広げる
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
        let spread = (bounds.width + MapLayout.gap) / CGFloat(perRow)
        let step = subviews.count > perRow ? max(spread, cell.width) : cell.width + MapLayout.gap
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(
                    x: bounds.minX + CGFloat(index % perRow) * step,
                    y: bounds.minY + CGFloat(index / perRow) * (cell.height + MapLayout.gap)),
                proposal: ProposedViewSize(cell))
        }
    }
}
