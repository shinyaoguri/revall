import SwiftUI

/// 見つかった箇所を、前後の文と一緒に見せる 1 行
///
/// チェックは「指摘を付ける対象」、行の選択は「紙面に表示する箇所」で、2 つを連動させない。
public struct MatchRow: View {
    let before: String
    let hit: String
    let after: String
    let page: Int
    let number: Int?
    let isChecked: Binding<Bool>?

    /// - Parameters:
    ///   - number: すでに指摘を付けた箇所なら、紙面の番号
    ///   - isChecked: `nil` にすると、チェックを出さない
    public init(
        before: String, hit: String, after: String, page: Int, number: Int? = nil,
        isChecked: Binding<Bool>? = nil
    ) {
        self.before = before
        self.hit = hit
        self.after = after
        self.page = page
        self.number = number
        self.isChecked = isChecked
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            if let isChecked {
                Toggle("指摘を付ける対象にする", isOn: isChecked)
                    .toggleStyle(.checkbox)
                    .labelsHidden()
            }
            Text(Self.excerpt(before: before, hit: hit, after: after))
                .frame(maxWidth: .infinity, alignment: .leading)
            if let number { RedPenMark(number) }
            Text("\(page)ページ")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
    }

    /// 一致した文字だけに背景を付けた文
    public nonisolated static func excerpt(before: String, hit: String, after: String) -> AttributedString {
        var marked = AttributedString(hit)
        marked.swiftUI.backgroundColor = Look.hit
        marked.inlinePresentationIntent = .stronglyEmphasized
        return AttributedString(before) + marked + AttributedString(after)
    }
}
