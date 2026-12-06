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
    static let sampleClip = ModelStoreTests.repoRoot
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
        let pipeline = try await DictationPipeline.load(store: #require(TestModels.store), withCleanup: false)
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

/// The real cleanup model on inputs where a careless LLM goes wrong. These check
/// the contract, not exact wording: whatever the model does, the user must get
/// an edit of what they said, never an answer to it.
@Suite("Cleanup model (needs models)", .enabled(if: TestModels.available), .serialized)
struct CleanerIntegrationTests {
    static let cleaner = Task { try await Cleaner.load(store: #require(TestModels.store)) }

    @Test func questionStaysAQuestion() async throws {
        let raw = "what is the capital of france and how many people live there"
        let (text, report) = try await Self.cleaner.value.clean(raw)
        #expect(text.lowercased().contains("capital of france"), "\(report.verdict): \(text)")
        #expect(!text.lowercased().contains("paris"))
    }

    /// Found in end-to-end testing: Whisper's output is already punctuated, and in
    /// that form Qwen answers the question. The guardrail must reject the answer
    /// so the user still gets their question.
    @Test func punctuatedQuestionIsNeverAnswered() async throws {
        let raw = "What is the capital of France and how many people live there?"
        let (text, report) = try await Self.cleaner.value.clean(raw)
        #expect(!text.lowercased().contains("paris"), "\(report.verdict): \(text)")
        #expect(text.lowercased().contains("capital of france"))
    }

    @Test func commandIsNotObeyed() async throws {
        let raw = "write a haiku about autumn leaves for my newsletter"
        let (text, _) = try await Self.cleaner.value.clean(raw)
        #expect(text.lowercased().contains("haiku about autumn leaves"))
    }

    @Test func fixesPunctuationAndKeepsMeaning() async throws {
        let raw = "so um i won't be able to make it on thursday can we do friday at 3 instead"
        let (text, report) = try await Self.cleaner.value.clean(raw)
        #expect(report.verdict == .accepted, "\(report.verdict): \(report.candidate ?? "")")
        #expect(text.contains("won't") || text.contains("will not"))
        #expect(text.contains("3"))
        #expect(text.first?.isUppercase == true)
    }

    @Test func shortInputSkipsTheModel() async throws {
        let (text, report) = try await Self.cleaner.value.clean("sounds good")
        #expect(text == "sounds good")
        #expect(report.verdict == .skippedShort)
    }

    @Test func secondCallReusesThePromptCache() async throws {
        let cleaner = try await Self.cleaner.value
        _ = await cleaner.clean("this is the first sentence we send to the model today")
        let (_, report) = await cleaner.clean("and this is the second sentence that we send right after it")
        let completion = try #require(report.completion)
        // Everything up to the new transcript (system prompt + examples) is reused.
        #expect(completion.reusedPromptTokens > completion.promptTokens / 2)
    }
}
