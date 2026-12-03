import Foundation
import WhisperEngine

/// Removes the text Whisper produces when there was no real speech.
///
/// Two rules, both conservative:
/// 1. Drop a segment whose no-speech probability is high, and drop bracketed
///    non-speech tags such as `[BLANK_AUDIO]` or `(music)`.
/// 2. If what's left is one of Whisper's well-known silence phrases ("Thank you.")
///    *and* the speech gate measured very little speech, treat it as empty.
///    A real "thank you" after a second of speech is kept.
public struct TranscriptFilter: Sendable {
    public var noSpeechThreshold: Float = 0.6
    public var shortSpeechSeconds: Double = 1.0

    static let silencePhrases: Set<String> = [
        "thank you", "thanks", "thank you very much", "thanks for watching",
        "thank you for watching", "you", "bye", "okay", "so",
    ]

    public init() {}

    public func clean(_ segments: [WhisperSegment], speechSeconds: Double) -> String {
        let kept = segments
            .filter { $0.noSpeechProbability < noSpeechThreshold }
            .map { Self.removeNonSpeechTags(from: $0.text) }
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let text = kept.joined(separator: " ")
        if speechSeconds < shortSpeechSeconds, Self.silencePhrases.contains(Self.normalize(text)) {
            return ""
        }
        return text
    }

    static func removeNonSpeechTags(from text: String) -> String {
        text.replacingOccurrences(of: #"\[[^\]]*\]|\([^)]*\)|\*[^*]*\*"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    static func normalize(_ text: String) -> String {
        text.lowercased()
            .components(separatedBy: CharacterSet.letters.union(.whitespaces).inverted).joined()
            .split(separator: " ").joined(separator: " ")
    }
}
