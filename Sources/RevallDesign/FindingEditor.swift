import SwiftUI

/// 選んだ箇所すべてに付ける指摘を書く。ポップオーバーの中身にする
public struct FindingEditor: View {
    let count: SelectionCount
    let place: ProcessingPlace
    @Binding var text: String
    let dictate: (() -> Void)?
    let cancel: () -> Void
    let apply: () -> Void

    /// - Parameter dictate: 音声入力を始める動作。使えないときは `nil` にすると、ボタンが無効になる
    public init(
        count: SelectionCount, place: ProcessingPlace, text: Binding<String>,
        dictate: (() -> Void)?, cancel: @escaping () -> Void, apply: @escaping () -> Void
    ) {
        self.count = count
        self.place = place
        _text = text
        self.dictate = dictate
        self.cancel = cancel
        self.apply = apply
    }

    /// 空白だけの指摘は付けさせない
    public nonisolated static func canApply(_ text: String, to count: SelectionCount) -> Bool {
        !count.isEmpty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("\(count.title)にコメントを追加").font(.title3.weight(.semibold))
            TextField("コメント", text: $text, prompt: Text("学生へのコメント"), axis: .vertical)
                .lineLimit(3...8)
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
            HStack {
                Button("音声入力", systemImage: "mic") { dictate?() }
                    .disabled(dictate == nil)
                Spacer()
                ProcessingPlaceLabel(place)
            }
            HStack {
                Spacer()
                Button("キャンセル", role: .cancel, action: cancel)
                    .keyboardShortcut(.cancelAction)
                // 複数行の入力欄では Return が改行になるので、⌘Return で付ける
                Button("追加", action: apply)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!Self.canApply(text, to: count))
            }
        }
        .padding(Space.l)
        .frame(width: 340)
    }
}
