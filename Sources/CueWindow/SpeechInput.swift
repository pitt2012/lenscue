@preconcurrency import AVFoundation
import Foundation
import Speech

enum SpeechInput {
    private enum InputError: LocalizedError {
        case microphonePermission, noMicrophone, noMandarinModel, unsupportedFormat

        var errorDescription: String? {
            switch self {
            case .microphonePermission: "请在「系统设置 → 隐私与安全性 → 麦克风」允许近镜提词使用麦克风。"
            case .noMicrophone: "没有可用的麦克风。请检查 Mac 的声音输入设置。"
            case .noMandarinModel: "这台 Mac 暂时没有可用的普通话识别模型。"
            case .unsupportedFormat: "当前麦克风的音频格式不可用。请更换声音输入设备后重试。"
            }
        }
    }

    @MainActor
    static func listen(status: (String) -> Void, heard: @escaping (String, Bool) -> Void) async throws {
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw InputError.microphonePermission }
        try Task.checkCancellation()

        let mandarin = Locale(identifier: "zh_CN")
        let module: any SpeechModule
        let readResults: () async throws -> Void
        if SpeechTranscriber.isAvailable,
           let locale = await SpeechTranscriber.supportedLocale(equivalentTo: mandarin) {
            let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
            module = transcriber
            readResults = {
                for try await result in transcriber.results {
                    heard(String(result.text.characters), result.isFinal)
                }
            }
        } else if let locale = await DictationTranscriber.supportedLocale(equivalentTo: mandarin) {
            let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
            module = transcriber
            readResults = {
                for try await result in transcriber.results {
                    heard(String(result.text.characters), result.isFinal)
                }
            }
        } else {
            throw InputError.noMandarinModel
        }

        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            status("正在下载普通话模型…")
            try await request.downloadAndInstall()
        }
        try Task.checkCancellation()
        status("正在启动麦克风…")

        let engine = AVAudioEngine()
        let microphone = engine.inputNode
        let microphoneFormat = microphone.outputFormat(forBus: 0)
        guard microphoneFormat.channelCount > 0, microphoneFormat.sampleRate > 0 else {
            throw InputError.noMicrophone
        }
        guard let speechFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [module], considering: microphoneFormat
        ) else {
            throw InputError.unsupportedFormat
        }

        let analyzer = SpeechAnalyzer(modules: [module])
        try await analyzer.prepareToAnalyze(in: speechFormat)
        try Task.checkCancellation()
        let (stream, feed) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(64))
        guard let capture = makeTap(input: microphoneFormat, output: speechFormat, feed: feed) else {
            throw InputError.unsupportedFormat
        }

        try await withTaskCancellationHandler {
            defer {
                feed.finish()
                Task { await analyzer.cancelAndFinishNow() }
            }
            try await analyzer.start(inputSequence: stream)
            try Task.checkCancellation()
            microphone.installTap(onBus: 0, bufferSize: 2048, format: microphoneFormat, block: capture)
            defer {
                engine.stop()
                microphone.removeTap(onBus: 0)
            }
            try engine.start()
            status("普通话跟读中")
            try await readResults()
        } onCancel: {
            feed.finish()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    // Construct the tap outside the main actor. AVAudioEngine invokes it on its audio queue.
    static func makeTap(
        input: AVAudioFormat, output: AVAudioFormat, feed: AsyncStream<AnalyzerInput>.Continuation
    ) -> (@Sendable (AVAudioPCMBuffer, AVAudioTime) -> Void)? {
        guard let audio = AudioInput(input: input, output: output) else { return nil }
        return { buffer, _ in
            if let sample = audio.convert(buffer) { feed.yield(sample) }
        }
    }

    // AVAudioEngine calls this tap serially. The converter is owned by this tap.
    private final class AudioInput: @unchecked Sendable {
        private let converter: AVAudioConverter?
        private let output: AVAudioFormat

        init?(input: AVAudioFormat, output: AVAudioFormat) {
            self.output = output
            converter = input == output ? nil : AVAudioConverter(from: input, to: output)
            if input != output && converter == nil { return nil }
        }

        func convert(_ buffer: AVAudioPCMBuffer) -> AnalyzerInput? {
            guard let converter else { return AnalyzerInput(buffer: buffer) }
            let ratio = output.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * ratio)) + 32
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return nil }
            var supplied = false
            var error: NSError?
            let result = converter.convert(to: converted, error: &error) { _, status in
                if supplied {
                    status.pointee = .noDataNow
                    return nil
                }
                supplied = true
                status.pointee = .haveData
                return buffer
            }
            guard result != .error, converted.frameLength > 0 else { return nil }
            return AnalyzerInput(buffer: converted)
        }
    }
}
