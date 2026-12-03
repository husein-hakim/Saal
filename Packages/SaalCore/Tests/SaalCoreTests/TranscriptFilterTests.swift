import Testing
import WhisperEngine
@testable import SaalCore

@Suite("Transcript filter")
struct TranscriptFilterTests {
    let filter = TranscriptFilter()

    func segment(_ text: String, noSpeech: Float = 0.05) -> WhisperSegment {
        WhisperSegment(text: text, noSpeechProbability: noSpeech)
    }

    @Test func keepsNormalSpeech() {
        #expect(filter.clean([segment(" Send the report by Friday.")], speechSeconds: 2.5) == "Send the report by Friday.")
    }

    @Test func dropsBlankAudioTag() {
        #expect(filter.clean([segment(" [BLANK_AUDIO]")], speechSeconds: 0.4) == "")
    }

    @Test func removesInlineNonSpeechTags() {
        #expect(filter.clean([segment(" (music) Hello there [laughs] friend")], speechSeconds: 2) == "Hello there friend")
    }

    @Test func dropsHighNoSpeechSegments() {
        let result = filter.clean([segment(" Meet at noon.", noSpeech: 0.02), segment(" Thank you.", noSpeech: 0.9)], speechSeconds: 3)
        #expect(result == "Meet at noon.")
    }

    @Test func dropsSilenceHallucinationWhenLittleSpeech() {
        #expect(filter.clean([segment(" Thank you.")], speechSeconds: 0.3) == "")
    }

    @Test func keepsRealThankYouAfterEnoughSpeech() {
        #expect(filter.clean([segment(" Thank you.")], speechSeconds: 1.4) == "Thank you.")
    }

    @Test func joinsSegments() {
        #expect(filter.clean([segment(" First part."), segment(" Second part.")], speechSeconds: 4) == "First part. Second part.")
    }
}
