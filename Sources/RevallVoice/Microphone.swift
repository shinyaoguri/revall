@preconcurrency import AVFoundation
import Foundation
import Speech

/// マイクの音を、音声認識が読める形で流す
///
/// `AVAudioEngine` では Bluetooth のマイクの音が届かないことがあるため、`AVCaptureSession` を使う。
final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate, @unchecked Sendable {
    /// 下の変数には、このキューの中だけで触れる
    private let queue = DispatchQueue(label: "com.shinyaoguri.Revall.microphone")
    private var session: AVCaptureSession?
    private var inputs: AsyncStream<AnalyzerInput>.Continuation?
    private var format: AVAudioFormat?
    private var isStopped = false

    /// - Returns: `stop()` すると終わる
    func start(in format: AVAudioFormat) throws -> AsyncStream<AnalyzerInput> {
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        try queue.sync {
            // 準備をしている間に、やめていることがある
            guard !isStopped else { return continuation.finish() }
            guard let device = AVCaptureDevice.default(for: .audio) else { throw DictationError.noMicrophone }
            let session = AVCaptureSession()
            let input = try AVCaptureDeviceInput(device: device)
            let output = AVCaptureAudioDataOutput()
            output.audioSettings = [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVLinearPCMBitDepthKey: format.streamDescription.pointee.mBitsPerChannel,
                AVLinearPCMIsFloatKey: format.commonFormat == .pcmFormatFloat32,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ]
            output.setSampleBufferDelegate(self, queue: queue)
            guard session.canAddInput(input), session.canAddOutput(output) else {
                throw DictationError.noMicrophone
            }
            session.addInput(input)
            session.addOutput(output)
            session.startRunning()
            self.session = session
            self.format = format
            inputs = continuation
            continuation.yield(silence: Silence.before, in: format)
        }
        return stream
    }

    func stop() {
        queue.async { [self] in
            isStopped = true
            session?.stopRunning()
            session = nil
            if let format { inputs?.yield(silence: Silence.after, in: format) }
            inputs?.finish()
            inputs = nil
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        let count = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
        guard let format, count > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count)
        else {
            return
        }
        buffer.frameLength = count
        let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
            sample, at: 0, frameCount: Int32(count), into: buffer.mutableAudioBufferList)
        if status == noErr { inputs?.yield(AnalyzerInput(buffer: buffer)) }
    }
}

/// 話の前後に足す無音の秒数
///
/// 無音が無いと、始めと終わりの言葉が落ち、間の言葉も抜けることを、合成音声で確かめた。
/// 話し終えてすぐにボタンを押しても、最後まで文字になるようにする。
private enum Silence {
    static let before = 0.4
    static let after = 0.8
}

extension AsyncStream.Continuation where Element == AnalyzerInput {
    fileprivate func yield(silence seconds: Double, in format: AVAudioFormat) {
        let count = AVAudioFrameCount(seconds * format.sampleRate)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: count) else { return }
        buffer.frameLength = count
        for part in UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList) {
            if let data = part.mData { memset(data, 0, Int(part.mDataByteSize)) }
        }
        yield(AnalyzerInput(buffer: buffer))
    }
}

/// 録音したファイルを、マイクのように少しずつ流す
enum Recording {
    static func read(_ url: URL, in format: AVAudioFormat) throws -> AsyncStream<AnalyzerInput> {
        let file = try AVAudioFile(forReading: url)
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        guard let converter = AVAudioConverter(from: file.processingFormat, to: format) else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        continuation.yield(silence: Silence.before, in: format)
        while true {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 4_096) else { break }
            var failure: NSError?
            let status = converter.convert(to: buffer, error: &failure) { count, status in
                guard let part = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: count),
                    (try? file.read(into: part, frameCount: count)) != nil, part.frameLength > 0
                else {
                    status.pointee = .endOfStream
                    return nil
                }
                status.pointee = .haveData
                return part
            }
            if let failure { throw failure }
            if buffer.frameLength > 0 { continuation.yield(AnalyzerInput(buffer: buffer)) }
            if status == .endOfStream || status == .error { break }
        }
        continuation.yield(silence: Silence.after, in: format)
        continuation.finish()
        return stream
    }
}
