import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation
import os
import Speech

public struct SpeechUpdate: Sendable {
    public let text: String
    public let isFinal: Bool
    public let timestamp: Date

    public init(text: String, isFinal: Bool, timestamp: Date = Date()) {
        self.text = text
        self.isFinal = isFinal
        self.timestamp = timestamp
    }
}

public enum LiveSpeechError: LocalizedError {
    case speechUnavailable
    case localeUnsupported
    case invalidInputFormat
    case converterCreationFailed
    case deviceSelectionFailed(OSStatus)

    public var errorDescription: String? {
        switch self {
        case .speechUnavailable:
            return "On-device speech recognition is not available on this Mac."
        case .localeUnsupported:
            return "Could not find an installed English speech model on this Mac."
        case .invalidInputFormat:
            return "Could not read audio format from the selected microphone."
        case .converterCreationFailed:
            return "Could not configure live audio stream for speech recognition."
        case .deviceSelectionFailed(let status):
            return "Could not switch to the selected microphone (OSStatus \(status))."
        }
    }
}

/// Real-time on-device streaming speech engine powered by Apple's macOS 26+ `SpeechAnalyzer`
/// and `SpeechTranscriber` on the Apple Neural Engine.
/// Streams live word-by-word updates with automatic punctuation, zero VAD clipping, and zero
/// Swift Task allocations on the CoreAudio render thread.
public actor LiveSpeechEngine {
    private let audioEngine = AVAudioEngine()
    private nonisolated let rmsLock = OSAllocatedUnfairLock<Float>(initialState: 0)

    private var analyzer: SpeechAnalyzer?
    private var inputContinuation: AsyncStream<AnalyzerInput>.Continuation?
    private var resultsTask: Task<Void, Never>?

    public init() {}

    /// Thread-safe, zero-allocation read of current smoothed microphone level (0...1).
    public nonisolated var currentAudioLevel: Float {
        rmsLock.withLock { $0 }
    }

    public static func requestMicrophonePermission() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            return true
        case .notDetermined:
            return await AVCaptureDevice.requestAccess(for: .audio)
        case .denied, .restricted:
            return false
        @unknown default:
            return false
        }
    }

    public static func resolveBestLocale() async -> Locale? {
        if let localMatch = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) {
            return localMatch
        }
        let installed = await SpeechTranscriber.installedLocales
        if let firstEnglish = installed.first(where: { $0.language.languageCode?.identifier == "en" }) {
            return firstEnglish
        }
        return await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "en_US"))
    }

    /// Ensures the speech asset for the resolved locale is ready on-device.
    public static func ensureLocaleReady() async -> Locale? {
        guard SpeechTranscriber.isAvailable else { return nil }
        guard let locale = await resolveBestLocale() else { return nil }
        let probe = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let status = await AssetInventory.status(forModules: [probe])
        if status == .supported {
            // Reserve/verify locale if not yet installed; already-installed English locales run immediately.
            _ = try? await AssetInventory.reserve(locale: locale)
        }
        return locale
    }

    public func start(
        deviceID: AudioDeviceID?,
        contextualStrings: [String],
        onUpdate: @escaping @Sendable (SpeechUpdate) -> Void,
        onError: @escaping @Sendable (String) -> Void
    ) async throws {
        await stop()

        guard SpeechTranscriber.isAvailable else {
            throw LiveSpeechError.speechUnavailable
        }
        guard let locale = await Self.ensureLocaleReady() else {
            throw LiveSpeechError.localeUnsupported
        }

        let transcriber = SpeechTranscriber(
            locale: locale,
            preset: .progressiveTranscription
        )

        let inputNode = audioEngine.inputNode
        if let deviceID, let audioUnit = inputNode.audioUnit {
            var mutableDeviceID = deviceID
            let status = AudioUnitSetProperty(
                audioUnit,
                kAudioOutputUnitProperty_CurrentDevice,
                kAudioUnitScope_Global,
                0,
                &mutableDeviceID,
                UInt32(MemoryLayout<AudioDeviceID>.size)
            )
            if status != noErr {
                throw LiveSpeechError.deviceSelectionFailed(status)
            }
        }

        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw LiveSpeechError.invalidInputFormat
        }

        let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
            compatibleWith: [transcriber],
            considering: inputFormat
        ) ?? AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!

        let needsConversion = !Self.formatsMatch(inputFormat, targetFormat)
        let converter: AVAudioConverter?
        if needsConversion {
            guard let conv = AVAudioConverter(from: inputFormat, to: targetFormat) else {
                throw LiveSpeechError.converterCreationFailed
            }
            converter = conv
        } else {
            converter = nil
        }

        let context = AnalysisContext()
        let cleanedHints = contextualStrings
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleanedHints.isEmpty {
            context.contextualStrings[.general] = cleanedHints
        }

        let speechAnalyzer = SpeechAnalyzer(
            modules: [transcriber],
            options: .init(priority: .userInitiated, modelRetention: .processLifetime)
        )
        try? await speechAnalyzer.setContext(context)
        try await speechAnalyzer.prepareToAnalyze(in: targetFormat)

        let (inputStream, continuation) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingNewest(64))

        self.analyzer = speechAnalyzer
        self.inputContinuation = continuation

        // Consume live word-by-word and finalized transcription results
        let consumerTask = Task.detached(priority: .userInitiated) {
            do {
                for try await result in transcriber.results {
                    let text = String(result.text.characters)
                        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty else { continue }
                    onUpdate(SpeechUpdate(text: text, isFinal: result.isFinal, timestamp: Date()))
                }
            } catch is CancellationError {
                // Normal shutdown
            } catch {
                onError(error.localizedDescription)
            }
        }

        self.resultsTask = consumerTask

        try await speechAnalyzer.start(inputSequence: inputStream)

        // CoreAudio render tap: ZERO Task allocations, only converts PCM -> AnalyzerInput and updates atomic RMS.
        let rmsBox = rmsLock
        inputNode.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { buffer, _ in
            let level = Self.computeNormalizedLevel(from: buffer)
            rmsBox.withLock { current in
                current = current * 0.5 + level * 0.5
            }

            if let converter {
                if let converted = Self.convertBuffer(buffer, using: converter, to: targetFormat) {
                    continuation.yield(AnalyzerInput(buffer: converted))
                }
            } else if let copy = Self.copyBuffer(buffer) {
                continuation.yield(AnalyzerInput(buffer: copy))
            }
        }

        audioEngine.prepare()
        try audioEngine.start()
    }

    public func updateContextualStrings(_ hints: [String]) async {
        guard let currentAnalyzer = analyzer else { return }
        let context = AnalysisContext()
        let cleaned = hints
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !cleaned.isEmpty {
            context.contextualStrings[.general] = cleaned
            try? await currentAnalyzer.setContext(context)
        }
    }

    public func stop() async {
        audioEngine.inputNode.removeTap(onBus: 0)
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        audioEngine.reset()
        rmsLock.withLock { $0 = 0 }

        let oldAnalyzer = analyzer
        let oldContinuation = inputContinuation
        let oldTask = resultsTask
        analyzer = nil
        inputContinuation = nil
        resultsTask = nil

        oldContinuation?.finish()
        oldTask?.cancel()
        if let oldAnalyzer {
            await oldAnalyzer.cancelAndFinishNow()
        }
    }

    /// Transcribes a local audio file completely offline via `SpeechAnalyzer` (used for automated verification).
    public static func transcribeAudioFile(
        at url: URL,
        contextualStrings: [String] = []
    ) async throws -> String {
        guard let locale = await ensureLocaleReady() else {
            throw LiveSpeechError.localeUnsupported
        }
        let transcriber = SpeechTranscriber(locale: locale, preset: .progressiveTranscription)
        let context = AnalysisContext()
        if !contextualStrings.isEmpty {
            context.contextualStrings[.general] = contextualStrings
        }
        let analyzer = SpeechAnalyzer(
            modules: [transcriber],
            options: .init(priority: .userInitiated, modelRetention: .whileInUse)
        )
        try? await analyzer.setContext(context)

        let collectTask = Task {
            var finals: [String] = []
            var lastVolatile = ""
            for try await res in transcriber.results {
                let text = String(res.text.characters)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if res.isFinal {
                    if !text.isEmpty { finals.append(text) }
                    lastVolatile = ""
                } else {
                    lastVolatile = text
                }
            }
            if finals.isEmpty && !lastVolatile.isEmpty {
                finals.append(lastVolatile)
            }
            return finals.joined(separator: " ")
        }

        let audioFile = try AVAudioFile(forReading: url)
        try await analyzer.start(inputAudioFile: audioFile, finishAfterFile: true)
        return try await collectTask.value
    }

    // MARK: - PCM Helpers

    private static func formatsMatch(_ a: AVAudioFormat, _ b: AVAudioFormat) -> Bool {
        a.sampleRate == b.sampleRate
            && a.channelCount == b.channelCount
            && a.commonFormat == b.commonFormat
            && a.isInterleaved == b.isInterleaved
    }

    private static func copyBuffer(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: buffer.frameLength) else {
            return nil
        }
        copy.frameLength = buffer.frameLength
        if let src = buffer.floatChannelData, let dst = copy.floatChannelData {
            let channels = Int(buffer.format.channelCount)
            let bytes = Int(buffer.frameLength) * MemoryLayout<Float>.size
            for ch in 0..<channels {
                memcpy(dst[ch], src[ch], bytes)
            }
            return copy
        }
        if let src = buffer.int16ChannelData, let dst = copy.int16ChannelData {
            let channels = Int(buffer.format.channelCount)
            let bytes = Int(buffer.frameLength) * MemoryLayout<Int16>.size
            for ch in 0..<channels {
                memcpy(dst[ch], src[ch], bytes)
            }
            return copy
        }
        return nil
    }

    private static func convertBuffer(
        _ inputBuffer: AVAudioPCMBuffer,
        using converter: AVAudioConverter,
        to targetFormat: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        let ratio = targetFormat.sampleRate / inputBuffer.format.sampleRate
        let outCapacity = AVAudioFrameCount(ceil(Double(inputBuffer.frameLength) * ratio)) + 64
        guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: outCapacity) else {
            return nil
        }

        var error: NSError?
        var consumed = false
        let status = converter.convert(to: outputBuffer, error: &error) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return inputBuffer
        }

        guard status != .error, error == nil, outputBuffer.frameLength > 0 else {
            return nil
        }
        return outputBuffer
    }

    private static func computeNormalizedLevel(from buffer: AVAudioPCMBuffer) -> Float {
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0 }

        var sumSquares: Float = 0
        if let floatData = buffer.floatChannelData?[0] {
            let stride = max(1, count / 128)
            var samplesCount = 0
            var i = 0
            while i < count {
                let v = floatData[i]
                sumSquares += v * v
                samplesCount += 1
                i += stride
            }
            let rms = sqrtf(sumSquares / Float(max(1, samplesCount)))
            return min(1.0, max(0.0, (rms - 0.002) * 16.0))
        }
        if let int16Data = buffer.int16ChannelData?[0] {
            let stride = max(1, count / 128)
            var samplesCount = 0
            var i = 0
            while i < count {
                let v = Float(int16Data[i]) / 32768.0
                sumSquares += v * v
                samplesCount += 1
                i += stride
            }
            let rms = sqrtf(sumSquares / Float(max(1, samplesCount)))
            return min(1.0, max(0.0, (rms - 0.002) * 16.0))
        }
        return 0
    }
}
