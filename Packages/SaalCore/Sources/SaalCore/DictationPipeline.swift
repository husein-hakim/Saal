import Foundation
import os
import WhisperEngine

/// How long each stage took, in milliseconds. Never contains text.
public struct StageTimings: Sendable, Equatable {
    public var speechGateMs: Double = 0
    public var transcriptionMs: Double = 0
    public var filterMs: Double = 0
    public var totalMs: Double = 0
}

public struct DictationResult: Sendable, Equatable {
    public enum Outcome: Sendable, Equatable {
        /// Text to insert.
        case text(String)
        /// The recording had too little speech; nothing was transcribed.
        case noSpeech
        /// Whisper ran but produced nothing usable after filtering.
        case emptyTranscript
    }

    public var outcome: Outcome
    public var rawTranscript: String
    public var audioSeconds: Double
    public var speechSeconds: Double
    public var timings: StageTimings
}

/// How Whisper decodes. `default` favours accuracy; dictations are short, so beam
/// search costs tens of milliseconds, not seconds.
public struct TranscriptionSettings: Sendable, Equatable {
    /// 1 = greedy. 5 is whisper.cpp's and OpenAI's usual beam width.
    public var beamSize: Int
    /// Text Whisper treats as what came just before the audio. Written in the style
    /// we want back (full sentences, punctuation, capitals), it steers the output
    /// toward that style. Later: the user's own vocabulary goes here too.
    public var prompt: String?

    public init(beamSize: Int = 5, prompt: String? = TranscriptionSettings.stylePrompt) {
        self.beamSize = beamSize
        self.prompt = prompt
    }

    public static let stylePrompt = "Okay, here's what I want to write. It's a normal sentence, with punctuation."
    public static let `default` = TranscriptionSettings()
    public static let greedy = TranscriptionSettings(beamSize: 1, prompt: nil)
}

/// Turns recorded samples into text: speech gate → Whisper → hallucination filter.
/// (Week 2 adds the cleanup LLM and guardrail between the filter and the result.)
///
/// The app and SaalBench both call `process(_:)`, so benchmarks measure exactly
/// what users get.
public actor DictationPipeline {
    private let whisper: WhisperEngine
    private let gate: SpeechGate
    private let filter: TranscriptFilter
    private let settings: TranscriptionSettings

    static let signposter = OSSignposter(subsystem: "com.saal.dictation", category: "pipeline")

    public init(
        whisper: WhisperEngine,
        settings: TranscriptionSettings = .default,
        gate: SpeechGate = SpeechGate(),
        filter: TranscriptFilter = TranscriptFilter()
    ) {
        self.whisper = whisper
        self.settings = settings
        self.gate = gate
        self.filter = filter
    }

    /// Loads the speech model from the store and warms it up.
    public static func load(
        store: ModelStore, sttModelID: String? = nil, settings: TranscriptionSettings = .default
    ) async throws -> DictationPipeline {
        guard let spec = sttModelID.flatMap(store.manifest.model(id:)) ?? store.manifest.defaultModel(for: .stt) else {
            throw WhisperEngineError.modelNotFound(store.directory)
        }
        let engine = try WhisperEngine(modelURL: store.url(for: spec))
        try await engine.warmUp()
        return DictationPipeline(whisper: engine, settings: settings)
    }

    public func process(_ samples: [Float]) async throws -> DictationResult {
        let clock = ContinuousClock()
        let start = clock.now
        var timings = StageTimings()
        let audioSeconds = Double(samples.count) / Double(WhisperEngine.sampleRate)

        let signpost = Self.signposter.beginInterval("dictation")
        defer { Self.signposter.endInterval("dictation", signpost) }

        let gateStart = clock.now
        let analysis = gate.analyze(samples)
        timings.speechGateMs = gateStart.duration(to: clock.now).milliseconds
        guard analysis.hasSpeech else {
            timings.totalMs = start.duration(to: clock.now).milliseconds
            return DictationResult(outcome: .noSpeech, rawTranscript: "", audioSeconds: audioSeconds,
                                   speechSeconds: analysis.speechSeconds, timings: timings)
        }

        let sttStart = clock.now
        let sttSignpost = Self.signposter.beginInterval("transcribe")
        let segments: [WhisperSegment]
        do {
            segments = try await whisper.transcribe(
                samples: samples, initialPrompt: settings.prompt, beamSize: settings.beamSize
            )
            Self.signposter.endInterval("transcribe", sttSignpost)
        } catch {
            Self.signposter.endInterval("transcribe", sttSignpost)
            throw error
        }
        timings.transcriptionMs = sttStart.duration(to: clock.now).milliseconds

        let filterStart = clock.now
        let text = filter.clean(segments, speechSeconds: analysis.speechSeconds)
        timings.filterMs = filterStart.duration(to: clock.now).milliseconds
        timings.totalMs = start.duration(to: clock.now).milliseconds

        return DictationResult(
            outcome: text.isEmpty ? .emptyTranscript : .text(text),
            rawTranscript: text,
            audioSeconds: audioSeconds,
            speechSeconds: analysis.speechSeconds,
            timings: timings
        )
    }
}

extension Duration {
    var milliseconds: Double {
        let parts = components
        return Double(parts.seconds) * 1_000 + Double(parts.attoseconds) / 1e15
    }
}
