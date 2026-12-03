import Foundation
import LlamaEngine
import Testing
import WhisperEngine
@testable import SaalCore

/// Locates the fetched models. Kept outside the suite so the suite's
/// `.enabled(if:)` trait doesn't refer back to the type it decorates.
enum TestModels {
    static let store: ModelStore? = {
        guard let manifest = try? ModelManifest(data: Data(contentsOf: ModelStoreTests.manifestURL)) else { return nil }
        return ModelStore(manifest: manifest)
    }()

    static var available: Bool {
        guard let store else { return false }
        return store.missingDefaultModels().isEmpty
    }

    /// A real recording if the local benchmark clips exist (they are not committed).
    static let sampleClip = ModelStoreTests.manifestURL
        .deletingLastPathComponent()
        .appendingPathComponent("benchmarks/test_audio/clean_short.wav")

    static var hasSampleClip: Bool { FileManager.default.fileExists(atPath: sampleClip.path) }
}

/// Runs only when the models have been fetched (scripts/fetch-models.sh), so CI
/// without models still passes the unit suites.
@Suite("Engines (needs models)", .enabled(if: TestModels.available))
struct EngineIntegrationTests {
    @Test func whisperAndLlamaLoadInOneProcess() async throws {
        // Both xcframeworks embed their own ggml; this proves they coexist.
        let store = try #require(TestModels.store)
        let whisper = try WhisperEngine(modelURL: store.url(for: #require(store.manifest.defaultModel(for: .stt))))
        let llama = try LlamaEngine(modelURL: store.url(for: #require(store.manifest.defaultModel(for: .cleanup))))

        let tokens = try await llama.tokenCount("Send the report by Friday.")
        #expect(tokens > 3 && tokens < 15)

        let segments = try await whisper.transcribe(samples: [Float](repeating: 0, count: 16_000))
        #expect(segments.allSatisfy { $0.noSpeechProbability >= 0 })
    }

    @Test func pipelineSkipsSilence() async throws {
        let pipeline = try await DictationPipeline.load(store: #require(TestModels.store))
        let result = try await pipeline.process([Float](repeating: 0, count: 32_000))
        #expect(result.outcome == .noSpeech)
        #expect(result.timings.transcriptionMs == 0)
    }

    @Test(.enabled(if: TestModels.hasSampleClip))
    func pipelineTranscribesRealSpeech() async throws {
        let pipeline = try await DictationPipeline.load(store: #require(TestModels.store))
        let samples = try AudioFileLoader.load16kMono(TestModels.sampleClip)
        let result = try await pipeline.process(samples)

        guard case .text(let text) = result.outcome else {
            Issue.record("Expected text, got \(result.outcome)")
            return
        }
        #expect(text.split(separator: " ").count >= 3)
        #expect(result.timings.transcriptionMs > 0)
        print("clean_short.wav → \(String(format: "%.0f", result.timings.transcriptionMs)) ms, \(result.audioSeconds) s audio")
    }
}
