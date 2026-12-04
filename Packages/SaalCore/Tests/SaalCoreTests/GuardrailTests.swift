import Testing
@testable import SaalCore

@Suite("Guardrail")
struct GuardrailTests {
    let guardrail = Guardrail()

    @Test func acceptsPunctuationAndFillerEdits() {
        let raw = "so um i think we should uh move the meeting to thursday"
        let edit = "So I think we should move the meeting to Thursday."
        #expect(guardrail.check(raw: raw, candidate: edit) == nil)
    }

    @Test func acceptsRemovingARepetition() {
        let raw = "can you can you send me the the report by friday"
        #expect(guardrail.check(raw: raw, candidate: "Can you send me the report by Friday?") == nil)
    }

    @Test func rejectsAnAnswer() {
        let raw = "what's the capital of france"
        #expect(guardrail.check(raw: raw, candidate: "The capital of France is Paris.") != nil)
        #expect(guardrail.check(raw: raw, candidate: "Paris.") != nil)
    }

    @Test func rejectsASummary() {
        let raw = "i wanted to let you know that the build is green and the release notes are ready and we can ship on monday"
        let rejection = guardrail.check(raw: raw, candidate: "The build is ready; ship Monday.")
        #expect(rejection != nil)
    }

    @Test func rejectsChangedNumbers() {
        let raw = "we need fifteen chairs for the room"
        #expect(guardrail.check(raw: raw, candidate: "We need 50 chairs for the room.") == .numbersChanged)
    }

    @Test func spelledOutAndDigitNumbersMatch() {
        #expect(guardrail.check(raw: "we need fifteen chairs for the room", candidate: "We need 15 chairs for the room.") == nil)
        #expect(guardrail.check(raw: "about twenty five people are coming", candidate: "About 25 people are coming.") == nil)
        #expect(guardrail.check(raw: "it grew by fifty percent this year", candidate: "It grew by 50% this year.") == nil)
    }

    @Test func rejectsADroppedNegation() {
        let raw = "i don't think we should merge this today"
        #expect(guardrail.check(raw: raw, candidate: "I think we should merge this today.") == .negationsChanged)
    }

    @Test func rejectsEmptyOutput() {
        #expect(guardrail.check(raw: "send it over when you can", candidate: "  ") == .empty)
    }

    @Test func wordEditDistanceIsWordLevel() {
        #expect(Guardrail.editDistance(["a", "b", "c"], ["a", "x", "c"]) == 1)
        #expect(Guardrail.editDistance(["a", "b"], ["a", "b", "c", "d"]) == 2)
        #expect(Guardrail.editDistance([], ["a"]) == 1)
    }

    @Test func numberWordsCollapse() {
        #expect(NumberWords.collapse(["two", "hundred", "and", "five", "people"]) == ["205", "people"])
        #expect(NumberWords.collapse(["three", "thousand"]) == ["3000"])
        #expect(NumberWords.collapse(["one", "of", "them"]) == ["1", "of", "them"])
    }
}

@Suite("Cleaner output sanitising")
struct SanitizeTests {
    @Test func stripsLeadInsTagsAndQuotes() {
        #expect(Cleaner.sanitize("Here is the edited text: Send it Friday.", raw: "send it friday") == "Send it Friday.")
        #expect(Cleaner.sanitize("<transcript>Send it Friday.</transcript>", raw: "send it friday") == "Send it Friday.")
        #expect(Cleaner.sanitize("\"Send it Friday.\"", raw: "send it friday") == "Send it Friday.")
        #expect(Cleaner.sanitize("<think>hmm</think>\nSend it Friday.", raw: "send it friday") == "Send it Friday.")
    }

    @Test func keepsQuotesTheSpeakerUsed() {
        let raw = "\"quoted\" is how it starts"
        #expect(Cleaner.sanitize("\"Quoted\" is how it starts.\"", raw: raw).hasPrefix("\""))
    }
}
