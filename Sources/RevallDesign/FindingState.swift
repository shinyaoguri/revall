import SwiftUI

/// 修正版を受け取ったときの、指摘の状態
public enum FindingState: CaseIterable, Sendable {
    case new
    /// 元の表記が無くなったことを確かめられたときだけ使う
    case fixed
    case remaining
    /// 対応する箇所が見つからないときや、AI が推測したとき
    case needsCheck

    public var title: String {
        switch self {
        case .new: "新しい指摘"
        case .fixed: "直った"
        case .remaining: "残っている"
        case .needsCheck: "要確認"
        }
    }

    public var symbol: String {
        switch self {
        case .new: "plus.circle"
        case .fixed: "checkmark.circle.fill"
        case .remaining: "exclamationmark.triangle.fill"
        case .needsCheck: "questionmark.circle"
        }
    }

    var tint: Color {
        switch self {
        case .new: .primary
        case .fixed: .green
        case .remaining: .orange
        case .needsCheck: .blue
        }
    }
}

/// 指摘の状態。色は記号だけに付け、意味は記号の形と言葉で伝える
public struct StateLabel: View {
    let state: FindingState

    public init(_ state: FindingState) { self.state = state }

    public var body: some View {
        Label {
            Text(state.title)
        } icon: {
            Image(systemName: state.symbol).foregroundStyle(state.tint)
        }
    }
}
