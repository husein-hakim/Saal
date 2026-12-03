import Foundation

/// Decides whether a recording contains enough speech to be worth transcribing.
///
/// Whisper given silence or room noise tends to invent text ("Thank you.",
/// "[BLANK_AUDIO]"). The cheapest fix is to never send it that audio. This gate
/// measures loudness in 20 ms frames, estimates the room's noise floor from the
/// quietest frames, and counts frames clearly above it.
public struct SpeechGate: Sendable {
    public struct Analysis: Sendable, Equatable {
        public var speechSeconds: Double
        public var totalSeconds: Double
        public var noiseFloorDBFS: Float
        public var hasSpeech: Bool
    }

    /// Minimum total speech to accept a recording (default 0.25 s).
    public var minimumSpeechSeconds: Double = 0.25
    /// How far above the noise floor a frame must be to count as speech.
    public var marginAboveFloorDB: Float = 12
    /// Frames quieter than this are never speech, however quiet the room.
    public var absoluteFloorDBFS: Float = -50

    public init() {}

    public func analyze(_ samples: [Float], sampleRate: Int = 16_000) -> Analysis {
        let frameLength = sampleRate / 50   // 20 ms
        let totalSeconds = Double(samples.count) / Double(sampleRate)
        guard samples.count >= frameLength else {
            return Analysis(speechSeconds: 0, totalSeconds: totalSeconds, noiseFloorDBFS: -120, hasSpeech: false)
        }

        var levels: [Float] = []
        levels.reserveCapacity(samples.count / frameLength)
        samples.withUnsafeBufferPointer { buffer in
            var start = 0
            while start + frameLength <= buffer.count {
                var sumOfSquares: Float = 0
                for index in start..<(start + frameLength) {
                    sumOfSquares += buffer[index] * buffer[index]
                }
                let rms = (sumOfSquares / Float(frameLength)).squareRoot()
                levels.append(20 * log10(max(rms, 1e-6)))
                start += frameLength
            }
        }

        // Noise floor = 10th percentile frame level: robust to the speech itself.
        let sorted = levels.sorted()
        let noiseFloor = sorted[sorted.count / 10]
        let threshold = max(noiseFloor + marginAboveFloorDB, absoluteFloorDBFS)
        let speechFrames = levels.lazy.filter { $0 > threshold }.count
        let speechSeconds = Double(speechFrames * frameLength) / Double(sampleRate)

        return Analysis(
            speechSeconds: speechSeconds,
            totalSeconds: totalSeconds,
            noiseFloorDBFS: noiseFloor,
            hasSpeech: speechSeconds >= minimumSpeechSeconds
        )
    }
}
