import SwiftUI

/// レポートの文章を処理する場所
public enum ProcessingPlace: Equatable, Sendable {
    case thisMac
    /// - Parameter name: 送り先の名前 (例 Claude Code)
    case external(name: String)

    public var title: String {
        switch self {
        case .thisMac: "このMac上で処理"
        case .external(let name): "外部に送信：\(name)"
        }
    }

    public var symbol: String {
        switch self {
        case .thisMac: "desktopcomputer"
        case .external: "arrow.up.forward.circle"
        }
    }
}

/// AI を使う機能の、実行ボタンの近くに出す
public struct ProcessingPlaceLabel: View {
    let place: ProcessingPlace

    public init(_ place: ProcessingPlace) { self.place = place }

    public var body: some View {
        Label(place.title, systemImage: place.symbol)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
}
