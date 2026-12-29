import SwiftUI

/// 俯瞰に並べる、1 人分のレポート
///
/// 検索の一致は下の帯と件数、開いているものは枠と番号、指摘を付けたものは赤い点で示す。
public struct ReportThumb: View {
    public struct Status: Equatable, Sendable {
        /// 検索に一致した箇所の数
        public var hits = 0
        /// 一致した箇所に、指摘を付ける対象がある
        public var isTarget = false
        /// 検索しているが、一致していない
        public var isDimmed = false
        /// 並べて開いているときの、左からの番号
        public var order: Int?
        public var isMarked = false
        /// 前回のコメントの状態。比べていなければ `nil`
        public var review: FindingState?

        public init() {}
    }

    let image: CGImage?
    let name: String?
    let detail: String
    let width: CGFloat
    let status: Status

    /// - Parameters:
    ///   - name: 下に出す名前。小さくて読めないときは `nil`
    ///   - detail: 名前の下に添える、学籍番号など
    public init(image: CGImage?, name: String?, detail: String = "", width: CGFloat, status: Status) {
        self.image = image
        self.name = name
        self.detail = detail
        self.width = width
        self.status = status
    }

    /// 名前と、その下の 1 行の高さ
    public nonisolated static let nameHeight: CGFloat = 40

    /// 紙を収める枠の高さ。A4 の縦横の比
    public nonisolated static func height(for width: CGFloat) -> CGFloat { (width * 1.414).rounded() }

    public var body: some View {
        VStack(spacing: Space.xs) {
            paper.frame(width: width, height: Self.height(for: width), alignment: .bottom)
            if let name {
                VStack(spacing: 0) {
                    Text(name).font(.callout)
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(width: width, height: Self.nameHeight - Space.xs, alignment: .top)
            }
        }
        .opacity(status.isDimmed && status.order == nil ? 0.4 : 1)
        .contentShape(.rect)
    }

    /// プレビューのように、PDF の縦横の比のまま見せる
    @ViewBuilder private var sheet: some View {
        if let image {
            Image(decorative: image, scale: 2).resizable().interpolation(.high).scaledToFit()
        } else {
            Look.paper.aspectRatio(1 / 1.414, contentMode: .fit)
                .overlay { Image(systemName: "doc").foregroundStyle(Look.paperInk.opacity(0.3)) }
        }
    }

    private var paper: some View {
        sheet
            .overlay(alignment: .bottom) { if status.hits > 0 { band } }
            .clipShape(.rect(cornerRadius: 2))
            .overlay { RoundedRectangle(cornerRadius: 2).strokeBorder(.separator) }
            .shadow(radius: 2, y: 1)
            .overlay {
                if status.order != nil {
                    RoundedRectangle(cornerRadius: 4).inset(by: -3).strokeBorder(.tint, lineWidth: 3)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let order = status.order { OrderBadge(order).offset(x: 7, y: -7) }
            }
            .overlay(alignment: .bottomTrailing) {
                if let review = status.review {
                    Image(systemName: review.symbol)
                        .foregroundStyle(review.tint)
                        .background(Look.paper, in: .circle)
                        .offset(x: 5, y: 5)
                        .accessibilityLabel(review.title)
                }
            }
            .overlay(alignment: .topLeading) {
                if status.isMarked {
                    Circle().fill(Look.redPen).stroke(Look.paper, lineWidth: 1.5)
                        .frame(width: 8, height: 8).offset(x: -2, y: -2)
                }
            }
    }

    private var band: some View {
        Text("\(status.hits)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(Look.paperInk)
            .frame(maxWidth: .infinity)
            .background(status.isTarget ? Look.hitBand : Look.idleBand)
    }
}

/// 並べて開いているレポートの、左からの番号。俯瞰と紙面を結びつける
public struct OrderBadge: View {
    let number: Int

    public init(_ number: Int) { self.number = number }

    public var body: some View {
        Text("\(number)")
            .font(.caption.bold().monospacedDigit())
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(.tint, in: .circle)
            .accessibilityLabel("左から\(number)番目")
    }
}
