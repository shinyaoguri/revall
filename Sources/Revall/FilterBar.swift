import RevallCore
import RevallDesign
import SwiftUI

/// 話すか書いた内容で、全員のレポートを絞り込む帯。直した条件を見せ、手で変えられるようにする
struct FilterBar: View {
    @Bindable var workspace: Workspace
    @Bindable var asking: Asking
    /// 絞り込みをやめて、帯をしまう
    let close: () -> Void
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            phrase
            if let status { Text(status).font(.subheadline).foregroundStyle(.secondary) }
            if let note = asking.note { Label(note, systemImage: "exclamationmark.triangle") }
            ForEach($workspace.filter.conditions) { $condition in
                ConditionRow(
                    condition: $condition, titles: workspace.headingTitles,
                    complete: { workspace.completed(ReportFilter([$0])).conditions[0] },
                    remove: { workspace.filter.conditions.removeAll { $0.id == condition.id } })
            }
            summary
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { isWriting = true }
        .onDisappear { asking.cancel() }
    }

    private var phrase: some View {
        HStack(spacing: Space.s) {
            if asking.stage == .idle || asking.stage == .reading {
                Button("音声入力", systemImage: "mic") { asking.start(for: workspace) }
                    .disabled(asking.stage == .reading)
            } else {
                Button("音声入力を終了", systemImage: "stop.fill") { asking.finish() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
            TextField(
                "絞り込む条件", text: $asking.phrase, prompt: Text("例：考察が短くて、「センサー」と書いている人")
            )
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .focused($isWriting)
            .disabled(asking.stage != .idle)
            .onSubmit { if !asking.phrase.isEmpty { asking.submit(for: workspace) } }
            ProcessingPlaceLabel(.thisMac).fixedSize()
            Button("フィルタを解除", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("フィルタを解除")
        }
    }

    private var status: String? {
        switch asking.stage {
        case .idle: nil
        case .starting: "音声認識を準備中…"
        case .downloading: "日本語の音声認識をダウンロード中…（初回のみ）"
        case .listening: "音声を入力中…"
        case .reading: "条件を作成中…"
        }
    }

    private var summary: some View {
        HStack(spacing: Space.s) {
            Menu("条件を追加") {
                ForEach(Condition.Kind.allCases, id: \.self) { kind in
                    Button(kind.label) { add(kind) }
                }
            }
            .fixedSize()
            if workspace.filter.conditions.count > 1 {
                Picker("条件の組み合わせ", selection: $workspace.filter.matchesAny) {
                    Text("すべての条件に一致").tag(false)
                    Text("いずれかの条件に一致").tag(true)
                }
                .labelsHidden()
                .fixedSize()
            }
            if let filtered = workspace.filtered {
                Text("\(filtered.passing.count)件のレポートが条件に一致").fixedSize()
                if !filtered.undecided.isEmpty {
                    Label(
                        "\(filtered.undecided.count)件は、見出しまたは文字を読み取れないため判定できません。",
                        systemImage: "questionmark.circle"
                    )
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .help(names(of: filtered.undecided))
                }
            }
        }
    }

    private func names(of reports: Set<Report.ID>) -> String {
        workspace.reports.filter { reports.contains($0.id) }.map(\.title).joined(separator: "、")
    }

    private func add(_ kind: Condition.Kind) {
        let condition = Condition(kind: kind, isGuess: kind.usesLetters)
        workspace.filter.conditions += workspace.completed(ReportFilter([condition])).conditions
    }
}

/// 条件 1 つ。調べる節、種類、言葉か字数の順に並べる
private struct ConditionRow: View {
    @Binding var condition: Condition
    let titles: [String]
    /// 字数の目安を入れ直す
    let complete: (Condition) -> Condition
    let remove: () -> Void

    var body: some View {
        HStack(spacing: Space.s) {
            Picker("検索する範囲", selection: changing(\.section)) {
                Text(condition.kind == .lacksSection ? "見出しを選択" : "レポート全体").tag("")
                Divider()
                ForEach(choices, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            Picker("条件", selection: changing(\.kind)) {
                ForEach(Condition.Kind.allCases, id: \.self) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            if condition.kind.usesWord {
                TextField("語句", text: $condition.word)
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(maxWidth: 200)
            }
            if condition.kind.usesLetters {
                TextField("文字数", value: letters, format: .number.grouping(.never))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .frame(width: 72)
                Text("文字")
                if condition.isGuess {
                    Text(guess).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Button("条件を削除", systemImage: "minus.circle", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("条件を削除")
        }
    }

    /// 話に出た見出しがレポートに無くても、そのまま見せる
    private var choices: [String] {
        condition.section.isEmpty || titles.contains(condition.section)
            ? titles : [condition.section] + titles
    }

    private var guess: String {
        if condition.letters == 0 { return "見出しが見つからないため、文字数を自動で設定できません" }
        return condition.kind == .shorter ? "目安（短いほうから約25%）" : "目安（長いほうから約25%）"
    }

    /// 節や種類を変えたら、目安も決め直す
    private func changing<Value>(_ path: WritableKeyPath<Condition, Value>) -> Binding<Value> {
        Binding {
            condition[keyPath: path]
        } set: { value in
            var changed = condition
            changed[keyPath: path] = value
            if changed.kind.usesLetters, changed.letters == 0 { changed.isGuess = true }
            condition = changed.isGuess && changed.kind.usesLetters ? complete(changed) : changed
        }
    }

    /// 手で直した数は、目安ではない
    private var letters: Binding<Int> {
        Binding {
            condition.letters
        } set: { value in
            guard value != condition.letters else { return }
            condition.letters = max(value, 0)
            condition.isGuess = false
        }
    }
}

extension Condition.Kind {
    fileprivate var label: String {
        switch self {
        case .includes: "次の語句を含む"
        case .excludes: "次の語句を含まない"
        case .shorter: "文字数が次より少ない"
        case .longer: "文字数が次の値以上"
        case .lacksSection: "見出しがない"
        }
    }
}
