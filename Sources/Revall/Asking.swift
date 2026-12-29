import Foundation
import Observation
import RevallCore
import RevallVoice

/// マイクを使う順番。聞き取りは、同時に 1 つのタブだけで行う
@MainActor
final class ListeningTurn {
    static let shared = ListeningTurn()

    private weak var current: Asking?

    init() {}

    /// ほかのタブの聞き取りを止めて、替わる
    func take(_ asking: Asking) {
        if let current, current !== asking { current.interrupt("別のタブまたはウィンドウで音声入力を開始したため、停止しました。") }
        current = asking
    }
}

/// 話すか書いた内容を、絞り込みの条件に直す進み具合
@MainActor @Observable
final class Asking {
    enum Stage {
        case idle
        /// マイクの許可と、音声認識の準備を待っている
        case starting
        case downloading
        case listening
        /// 言語モデルが条件に直している
        case reading
    }

    /// 1 回の聞き取り
    struct Hearing {
        let events: AsyncThrowingStream<Dictation.Event, any Error>
        let stop: @Sendable () -> Void
    }

    typealias Listen = @MainActor (_ hints: [String]) -> Hearing
    typealias Read = @Sendable (_ phrase: String) async throws -> PhraseReading

    /// 話した内容。聞き間違いは、手で直してからもう一度条件にできる
    var phrase = ""
    private(set) var stage = Stage.idle
    /// 条件にできなかったことや、使えない理由
    private(set) var note: String?

    private let listen: Listen
    private let read: Read
    private let obstacle: () -> String?
    private let turn: ListeningTurn
    private var hearing: Hearing?
    private var work: Task<Void, Never>?

    /// - Parameters:
    ///   - obstacle: 言語モデルを使えない理由。使えるなら `nil`
    ///   - turn: 同時に聞き取らないようにする範囲
    init(
        listen: @escaping Listen = { hints in
            let dictation = Dictation()
            return Hearing(events: dictation.listen(hints: hints), stop: { dictation.stop() })
        },
        read: @escaping Read = { try await PhraseReader.read($0) },
        obstacle: @escaping () -> String? = { PhraseReader.obstacle },
        turn: ListeningTurn = .shared
    ) {
        self.listen = listen
        self.read = read
        self.obstacle = obstacle
        self.turn = turn
    }

    /// 聞き取りを始める。終えると、そのまま条件に直す
    func start(for workspace: Workspace) {
        cancel()
        turn.take(self)
        phrase = ""
        note = nil
        stage = .starting
        // 実際の見出しと、前に探した言葉は、また話に出てきやすい
        let hearing = listen(workspace.headingTitles + workspace.notebook.findings.map(\.query))
        self.hearing = hearing
        work = Task {
            do {
                for try await event in hearing.events {
                    switch event {
                    case .downloading: stage = .downloading
                    case .listening: stage = .listening
                    case .heard(let text): phrase = text
                    }
                }
            } catch {
                guard !Task.isCancelled else { return }
                self.hearing = nil
                stage = .idle
                note = Self.reason(for: error)
                return
            }
            guard !Task.isCancelled else { return }
            self.hearing = nil
            await interpret(for: workspace)
        }
    }

    /// 話し終えた
    func finish() { hearing?.stop() }

    /// 書いた内容を条件に直す
    func submit(for workspace: Workspace) {
        cancel()
        work = Task { await interpret(for: workspace) }
    }

    func cancel() {
        hearing?.stop()
        hearing = nil
        work?.cancel()
        work = nil
        stage = .idle
    }

    /// 途中で止める。ここまでの文字は残し、条件に直すかは人が決める
    func interrupt(_ reason: String) {
        guard hearing != nil else { return }
        cancel()
        note = reason
    }

    /// 終わるまで待つ (テスト用)
    func settle() async { await work?.value }

    private func interpret(for workspace: Workspace) async {
        note = nil
        let phrase = phrase.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !phrase.isEmpty else {
            stage = .idle
            note = "音声を認識できませんでした。もう一度話すか、文字で入力してください。"
            return
        }
        if let obstacle = obstacle() {
            stage = .idle
            note = "\(obstacle)「条件を追加」から条件を選択してください。"
            return
        }
        stage = .reading
        do {
            let reading = try await read(phrase)
            guard !Task.isCancelled else { return }
            // 1 つも条件にできなければ、いまの絞り込みを変えない
            if !reading.filter.conditions.isEmpty { workspace.filter = workspace.completed(reading.filter) }
            note = Self.note(for: reading)
        } catch {
            guard !Task.isCancelled else { return }
            note = "条件を作成できませんでした。別の表現で入力するか、「条件を追加」から選択してください。"
        }
        stage = .idle
    }

    private static func note(for reading: PhraseReading) -> String? {
        let usable = "使用できる条件は、語句の有無、文字数、見出しの有無です。"
        let leftover = reading.leftover.map { "「\($0)」" }.joined()
        if reading.filter.conditions.isEmpty {
            return "\(leftover.isEmpty ? "この内容" : leftover)からは条件を作成できません。\(usable)"
        }
        return leftover.isEmpty ? nil : "\(leftover)は条件に含まれていません。\(usable)"
    }

    private static func reason(for error: any Error) -> String {
        switch error as? DictationError {
        case .noJapanese: "このMacの音声認識は日本語に対応していません。文字で入力してください。"
        case .denied: "マイクへのアクセスが許可されていません。システム設定の「プライバシーとセキュリティ」の「マイク」で、revallを許可してください。"
        case .noMicrophone: "マイクが見つかりません。マイクを接続して、もう一度お試しください。"
        case .notBundled: "この起動方法ではマイクを使用できません。build/Revall.appを開いてください。"
        case nil: "音声認識を使用できませんでした。\(error.localizedDescription)"
        }
    }
}
