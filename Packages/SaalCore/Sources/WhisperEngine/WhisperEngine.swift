import Foundation
internal import whisper

/// One transcribed segment as reported by whisper.cpp.
public struct WhisperSegment: Sendable, Equatable {
    public var text: String
    /// Probability that this segment contains no speech (0...1). High values on
    /// short or quiet audio are the usual source of "Thank you." hallucinations.
    public var noSpeechProbability: Float

    public init(text: String, noSpeechProbability: Float) {
        self.text = text
        self.noSpeechProbability = noSpeechProbability
    }
}

public enum WhisperEngineError: Error, LocalizedError {
    case modelNotFound(URL)
    case couldNotLoadModel(URL)
    case inferenceFailed(code: Int32)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .modelNotFound(let url): "Speech model not found at \(url.path). Run scripts/fetch-models.sh."
        case .couldNotLoadModel(let url): "Could not load the speech model at \(url.path)."
        case .inferenceFailed(let code): "Speech recognition failed (whisper error \(code))."
        case .cancelled: "Speech recognition was cancelled."
        }
    }
}

/// Owns one whisper.cpp context. whisper contexts must not be used from two
/// threads at once; the actor guarantees one caller at a time and keeps the
/// heavy work off the main thread. Load once, reuse for every dictation.
public actor WhisperEngine {
    public static let sampleRate = 16_000

    private let context: WhisperContextBox
    private let threadCount: Int32

    /// Loads the model. This is the slow part (tens to hundreds of ms plus Metal
    /// setup), which is why the app does it once at launch rather than per dictation.
    public init(modelURL: URL, useGPU: Bool = true) throws {
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw WhisperEngineError.modelNotFound(modelURL)
        }
        WhisperLogging.silence()

        var params = whisper_context_default_params()
        params.use_gpu = useGPU
        params.flash_attn = useGPU

        guard let pointer = whisper_init_from_file_with_params(modelURL.path, params) else {
            throw WhisperEngineError.couldNotLoadModel(modelURL)
        }
        context = WhisperContextBox(pointer)
        threadCount = Int32(Self.performanceCoreCount())
    }

    /// Runs one short transcription so the first real dictation doesn't pay for
    /// GPU pipeline compilation and buffer allocation.
    public func warmUp() throws {
        _ = try transcribe(samples: [Float](repeating: 0, count: Self.sampleRate))
    }

    /// Transcribes 16 kHz mono Float32 samples in [-1, 1].
    /// - Parameter initialPrompt: optional text that biases vocabulary (names, jargon).
    /// - Parameter beamSize: 1 decodes greedily (fastest). Larger values keep that
    ///   many candidate transcripts and pick the most likely, which fixes many
    ///   near-miss words at the cost of extra decoder passes.
    public func transcribe(
        samples: [Float], language: String = "en", initialPrompt: String? = nil, beamSize: Int = 1
    ) throws -> [WhisperSegment] {
        try Task.checkCancellation()

        var params = whisper_full_default_params(beamSize > 1 ? WHISPER_SAMPLING_BEAM_SEARCH : WHISPER_SAMPLING_GREEDY)
        if beamSize > 1 { params.beam_search.beam_size = Int32(beamSize) }
        params.n_threads = threadCount
        params.translate = false
        params.no_context = true          // each dictation is independent
        params.no_timestamps = true
        params.single_segment = false
        params.print_special = false
        params.print_progress = false
        params.print_realtime = false
        params.print_timestamps = false
        params.suppress_blank = true
        params.suppress_nst = true        // drop non-speech tokens like (music)

        let status: Int32 = language.withCString { languagePointer in
            (initialPrompt ?? "").withCString { promptPointer in
                params.language = languagePointer
                params.initial_prompt = initialPrompt == nil ? nil : promptPointer
                return samples.withUnsafeBufferPointer { buffer in
                    whisper_full(context.pointer, params, buffer.baseAddress, Int32(buffer.count))
                }
            }
        }

        try Task.checkCancellation()
        guard status == 0 else { throw WhisperEngineError.inferenceFailed(code: status) }

        let count = whisper_full_n_segments(context.pointer)
        return (0..<count).map { index in
            WhisperSegment(
                text: String(cString: whisper_full_get_segment_text(context.pointer, index)),
                noSpeechProbability: whisper_full_get_segment_no_speech_prob(context.pointer, index)
            )
        }
    }

    /// Number of performance cores; whisper.cpp is fastest when it doesn't
    /// spill onto efficiency cores.
    static func performanceCoreCount() -> Int {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("hw.perflevel0.physicalcpu", &value, &size, nil, 0) == 0, value > 0 {
            return Int(value)
        }
        return max(1, ProcessInfo.processInfo.activeProcessorCount - 2)
    }
}

/// Holds the C pointer and frees it exactly once when the engine goes away.
private final class WhisperContextBox: @unchecked Sendable {
    let pointer: OpaquePointer
    init(_ pointer: OpaquePointer) { self.pointer = pointer }
    deinit { whisper_free(pointer) }
}

enum WhisperLogging {
    /// whisper.cpp logs every model detail to stderr by default. Route it nowhere;
    /// our own metrics cover what we need, and the app must never log dictated text.
    static func silence() {
        whisper_log_set({ _, _, _ in }, nil)
    }
}
