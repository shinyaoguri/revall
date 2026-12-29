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

/// 画面の下に置く、選んだ件数と、選んだものにまとめて行う動作
public struct SelectionBar: View {
    let count: SelectionCount
    let gather: () -> Void
    let action: () -> Void

    /// - Parameters:
    ///   - gather: 選んだ人を 1 つの山にまとめる動作
    ///   - action: 指摘を書き始める動作
    public init(count: SelectionCount, gather: @escaping () -> Void, action: @escaping () -> Void) {
        self.count = count
        self.gather = gather
        self.action = action
    }

    public var body: some View {
        HStack(spacing: Space.s) {
            Text(count.isEmpty ? "選択されていません" : "\(count.title)を選択中")
                .foregroundStyle(count.isEmpty ? .secondary : .primary)
            Button("グループにまとめる", action: gather).disabled(count.isEmpty)
            Button("コメントを追加…", action: action)
                .buttonStyle(.borderedProminent)
                .disabled(count.isEmpty)
        }
        .fixedSize()
    }
}
