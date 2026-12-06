import Foundation

/// Decides whether the cleanup model's output is an *edit* of the transcript or
/// something else (an answer, a summary, an invented sentence). Pure code, no model.
///
/// The prompt asks the model to edit; the guardrail checks that it did. Any
/// failure means the user gets Whisper's raw text, so the worst case is never
/// worse than having no cleanup at all.
public struct Guardrail: Sendable {
    public enum Rejection: Sendable, Equatable, CustomStringConvertible {
        case empty
        case lengthChanged(ratio: Double)
        case tooManyWordsChanged(distance: Double)
        case numbersChanged
        case negationsChanged

        public var description: String {
            switch self {
            case .empty: "empty output"
            case .lengthChanged(let ratio): String(format: "length ratio %.2f", ratio)
            case .tooManyWordsChanged(let distance): String(format: "word edit distance %.2f", distance)
            case .numbersChanged: "numbers changed"
            case .negationsChanged: "negations changed"
            }
        }
    }

    /// Measurements for one raw/candidate pair, reported by SaalBench and the
    /// debug window so the thresholds can be tuned against labelled examples.
    public struct Measurement: Sendable, Equatable {
        public var lengthRatio: Double
        public var wordEditDistance: Double
        public var numbersMatch: Bool
        public var negationsMatch: Bool
    }

    /// Accept if cleaned word count is within these bounds of the raw word count.
    public var lengthRatioRange: ClosedRange<Double> = 0.6...1.25
    /// Reject if more than this share of words were substituted, inserted or deleted.
    public var maxWordEditDistance: Double = 0.40

    public init() {}

    public func measure(raw: String, candidate: String) -> Measurement {
        let rawWords = Self.normalizedWords(raw)
        let newWords = Self.normalizedWords(candidate)
        let base = Double(max(rawWords.count, 1))
        return Measurement(
            lengthRatio: Double(newWords.count) / base,
            wordEditDistance: Double(Self.editDistance(rawWords, newWords)) / base,
            numbersMatch: Self.numbers(in: rawWords) == Self.numbers(in: newWords),
            negationsMatch: Self.negationCount(rawWords) == Self.negationCount(newWords)
        )
    }

    /// `nil` means accept.
    public func check(raw: String, candidate: String) -> Rejection? {
        guard !candidate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        let m = measure(raw: raw, candidate: candidate)
        if !lengthRatioRange.contains(m.lengthRatio) { return .lengthChanged(ratio: m.lengthRatio) }
        if m.wordEditDistance > maxWordEditDistance { return .tooManyWordsChanged(distance: m.wordEditDistance) }
        if !m.numbersMatch { return .numbersChanged }
        if !m.negationsMatch { return .negationsChanged }
        return nil
    }

    // MARK: - Normalisation

    /// Spoken filler that cleanup is *supposed* to remove; ignored when comparing.
    static let fillers: Set<String> = ["um", "umm", "uh", "uhh", "er", "erm", "ah", "hmm", "mm", "mhm"]

    /// Lowercased words with punctuation stripped, filler removed, and spelled-out
    /// numbers turned into digits ("twenty five" → "25"), so that formatting edits
    /// cost nothing and only real word changes count.
    static func normalizedWords(_ text: String) -> [String] {
        var words: [String] = []
        for raw in text.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "-" || $0 == "/" }) {
            var word = String(raw)
            word = word.replacingOccurrences(of: "’", with: "'")
            word = word.replacingOccurrences(of: "%", with: " percent")
            for part in word.split(separator: " ") {
                let cleaned = part.filter { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "." }
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".'"))
                let token = cleaned
                if token.isEmpty || fillers.contains(token) { continue }
                words.append(token)
            }
        }
        return NumberWords.collapse(words)
    }

    static func numbers(in words: [String]) -> [String] {
        words.filter { $0.first?.isNumber == true }.sorted()
    }

    static let negations: Set<String> = ["not", "no", "never", "nothing", "nobody", "none", "nor", "cannot", "neither", "nowhere"]

    static func negationCount(_ words: [String]) -> Int {
        words.reduce(0) { count, word in
            count + ((negations.contains(word) || word.hasSuffix("n't")) ? 1 : 0)
        }
    }

    /// Levenshtein distance over words: substitutions, insertions and deletions each cost 1.
    static func editDistance(_ a: [String], _ b: [String]) -> Int {
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }
        var previous = Array(0...b.count)
        var current = [Int](repeating: 0, count: b.count + 1)
        for i in 1...a.count {
            current[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            swap(&previous, &current)
        }
        return previous[b.count]
    }
}

/// Turns runs of English number words into digit strings, so "fifteen" and "15"
/// compare equal. Covers what dictation produces: 0–999,999,999 and "a hundred".
enum NumberWords {
    static let units: [String: Int] = [
        "zero": 0, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12, "thirteen": 13,
        "fourteen": 14, "fifteen": 15, "sixteen": 16, "seventeen": 17, "eighteen": 18, "nineteen": 19,
    ]
    static let tens: [String: Int] = [
        "twenty": 20, "thirty": 30, "forty": 40, "fifty": 50, "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90,
    ]
    static let scales: [String: Int] = ["hundred": 100, "thousand": 1_000, "million": 1_000_000]

    static func isNumberWord(_ word: String) -> Bool {
        units[word] != nil || tens[word] != nil || scales[word] != nil
    }

    static func collapse(_ words: [String]) -> [String] {
        var output: [String] = []
        var index = 0
        while index < words.count {
            guard isNumberWord(words[index]) else {
                output.append(words[index])
                index += 1
                continue
            }
            var total = 0
            var current = 0
            while index < words.count, isNumberWord(words[index]) || (words[index] == "and" && index + 1 < words.count && isNumberWord(words[index + 1]) && current > 0) {
                let word = words[index]
                if let value = units[word] ?? tens[word] {
                    current += value
                } else if word == "hundred" {
                    current = max(current, 1) * 100
                } else if let scale = scales[word] {
                    total += max(current, 1) * scale
                    current = 0
                }
                index += 1
            }
            output.append(String(total + current))
        }
        return output
    }
}
