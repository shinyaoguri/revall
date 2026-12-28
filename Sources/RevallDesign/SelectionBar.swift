import SwiftUI

/// 選んだ人数と箇所数
public struct SelectionCount: Equatable, Sendable {
    public let people: Int
    public let places: Int

    public init(people: Int, places: Int) {
        self.people = people
        self.places = places
    }

    public var isEmpty: Bool { places == 0 }
    /// 例: 4人・5か所
    public var title: String { "\(people)人・\(places)か所" }
}

/// 一覧の下に置く、選んだ件数と主ボタン
public struct SelectionBar: View {
    let count: SelectionCount
    let action: () -> Void

    public init(count: SelectionCount, action: @escaping () -> Void) {
        self.count = count
        self.action = action
    }

    public var body: some View {
        HStack(spacing: Space.s) {
            Text(count.isEmpty ? "対象を選んでください" : "\(count.title)を選択中")
                .foregroundStyle(count.isEmpty ? .secondary : .primary)
            Spacer()
            Button("指摘を付ける…", action: action)
                .buttonStyle(.borderedProminent)
                .disabled(count.isEmpty)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
    }
}
