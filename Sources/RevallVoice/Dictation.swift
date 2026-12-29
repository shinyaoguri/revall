@preconcurrency import AVFoundation
import Foundation
import Speech

/// 話した内容を文字にできなかった理由
public enum DictationError: Error, Equatable {
    /// この Mac の音声認識が、日本語に対応していない
    case noJapanese
    /// マイクの使用が許可されていない
    case denied
    case noMicrophone
    /// `swift run` で直接起動していて、マイクの許可を求められない
    case notBundled
}

/// 音声認識。マイクの音も文字も、Mac の外へ送らない。1 回の聞き取りごとに作る
public final class Dictation: Sendable {
    public enum Event: Hashable, Sendable {
        /// 日本語の音声認識を、Apple からダウンロードしている。初回だけ
        case downloading
        case listening
        /// ここまでの文字。続きを聞くと、前の部分も変わることがある
        case heard(String)
    }

    /// 音声認識の種類
    public enum Engine: CaseIterable, Sendable {
        /// macOS 26 で加わった新しいもの。Mac によっては使えない
        case general
        /// Mac の音声入力と同じもの
        case dictation

        /// この Mac で、日本語に使えるもの。先のものを優先する
        public static var available: [Engine] {
            get async {
                var found: [Engine] = []
                for engine in allCases {
                    if await engine.locale != nil { found.append(engine) }
                }
                return found
            }
        }

        fileprivate var locale: Locale? {
            get async {
                let japanese = Locale(identifier: "ja_JP")
                switch self {
                case .general:
                    guard SpeechTranscriber.isAvailable else { return nil }
                    return await SpeechTranscriber.supportedLocale(equivalentTo: japanese)
                case .dictation:
                    return await DictationTranscriber.supportedLocale(equivalentTo: japanese)
                }
            }
        }
    }

    private let microphone = Microphone()

    public init() {}

    /// 聞き取りを始める。`stop()` で終えると、最後の言葉まで文字にしてから終わる
    /// - Parameter hints: 出てきそうな言葉。聞き間違いを減らすために使う
    public func listen(hints: [String]) -> AsyncThrowingStream<Event, any Error> {
        AsyncThrowingStream { continuation in
            let work = Task { [microphone] in
                do {
                    guard Bundle.main.object(forInfoDictionaryKey: "NSMicrophoneUsageDescription") != nil
                    else {
                        throw DictationError.notBundled
                    }
                    guard await AVCaptureDevice.requestAccess(for: .audio) else {
                        throw DictationError.denied
                    }
                    try await Self.transcribe(hints: hints) {
                        try microphone.start(in: $0)
                    } report: {
                        continuation.yield($0)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
                microphone.stop()
            }
            continuation.onTermination = { [microphone] _ in
                microphone.stop()
                work.cancel()
            }
        }
    }

    /// 話し終えた
    public func stop() { microphone.stop() }

    /// 録音したファイルを、マイクと同じ道すじで文字にする。認識の正しさを確かめるときに使う
    /// - Parameter engine: `nil` なら、アプリと同じように選ぶ
    public static func transcribe(
        _ file: URL, hints: [String], engine: Engine? = nil
    ) async throws -> String {
        let heard = Heard()
        try await transcribe(hints: hints, engine: engine) {
            try Recording.read(file, in: $0)
        } report: { event in
            if case .heard(let text) = event { heard.text = text }
        }
        return heard.text
    }

    /// `report` は 1 つずつ順に呼ばれる
    private final class Heard: @unchecked Sendable { var text = "" }

    private static func transcribe(
        hints: [String], engine: Engine? = nil,
        from source: (AVAudioFormat) throws -> AsyncStream<AnalyzerInput>,
        report: @escaping @Sendable (Event) -> Void
    ) async throws {
        let available = await Engine.available
        guard let engine = engine ?? available.first, let locale = await engine.locale else {
            throw DictationError.noJapanese
        }
        let transcriber = Transcriber(engine, locale: locale)
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber.module]) {
            report(.downloading)
            try await request.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber.module])
        else { throw DictationError.noJapanese }
        let analyzer = SpeechAnalyzer(modules: [transcriber.module])
        let context = AnalysisContext()
        context.contextualStrings[.general] = Array(hints.prefix(100))
        try await analyzer.setContext(context)

        async let results: Void = transcriber.collect { report(.heard($0)) }
        try Task.checkCancellation()
        let inputs = try source(format)
        report(.listening)
        if let end = try await analyzer.analyzeSequence(inputs), !Task.isCancelled {
            try await analyzer.finalizeAndFinish(through: end)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        try await results
    }
}

/// 2 種類の音声認識を、同じように使う
private enum Transcriber {
    case general(SpeechTranscriber)
    case dictation(DictationTranscriber)

    init(_ engine: Dictation.Engine, locale: Locale) {
        // 条件に句読点は要らない。言葉の途中に入ると、かえって読み違える
        switch engine {
        case .general:
            self = .general(
                SpeechTranscriber(
                    locale: locale, transcriptionOptions: [], reportingOptions: [.volatileResults],
                    attributeOptions: []))
        case .dictation:
            self = .dictation(
                DictationTranscriber(
                    locale: locale, contentHints: [.shortForm], transcriptionOptions: [],
                    reportingOptions: [.volatileResults, .frequentFinalization], attributeOptions: []))
        }
    }

    var module: any SpeechModule {
        switch self {
        case .general(let transcriber): transcriber
        case .dictation(let transcriber): transcriber
        }
    }

    /// 結果が届くたびに、始めからの文字を渡す
    func collect(_ report: @Sendable (String) -> Void) async throws {
        var confirmed = ""
        func add(_ text: AttributedString, isFinal: Bool) {
            let text = String(text.characters)
            if isFinal { confirmed += text }
            report(isFinal ? confirmed : confirmed + text)
        }
        switch self {
        case .general(let transcriber):
            for try await result in transcriber.results { add(result.text, isFinal: result.isFinal) }
        case .dictation(let transcriber):
            for try await result in transcriber.results { add(result.text, isFinal: result.isFinal) }
        }
    }
}
