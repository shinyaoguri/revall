import SwiftUI

/// 紙面の指摘と、末尾の指摘一覧を結びつける番号
public struct RedPenMark: View {
    let number: Int

    public init(_ number: Int) { self.number = number }

    public var body: some View {
        Text("\(number)")
            .font(.subheadline.bold().monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 5)
            .frame(minWidth: 18, minHeight: 18)
            .background(Look.redPen, in: .capsule)
            .accessibilityLabel("コメント \(number)")
    }
}
