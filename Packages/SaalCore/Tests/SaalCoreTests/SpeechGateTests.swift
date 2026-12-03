import Foundation
import Testing
@testable import SaalCore

@Suite("Speech gate")
struct SpeechGateTests {
    let gate = SpeechGate()
    let rate = 16_000

    func noise(seconds: Double, amplitude: Float, seed: UInt64 = 42) -> [Float] {
        var generator = SeededGenerator(seed: seed)
        return (0..<Int(seconds * Double(rate))).map { _ in Float.random(in: -amplitude...amplitude, using: &generator) }
    }

    func tone(seconds: Double, amplitude: Float, frequency: Float = 220) -> [Float] {
        (0..<Int(seconds * Double(rate))).map { amplitude * sin(2 * .pi * frequency * Float($0) / Float(rate)) }
    }

    @Test func digitalSilenceIsNotSpeech() {
        #expect(gate.analyze([Float](repeating: 0, count: rate * 2)).hasSpeech == false)
    }

    @Test func steadyRoomNoiseIsNotSpeech() {
        #expect(gate.analyze(noise(seconds: 3, amplitude: 0.01)).hasSpeech == false)
    }

    @Test func voiceLevelBurstOverNoiseIsSpeech() {
        var audio = noise(seconds: 3, amplitude: 0.005)
        let burst = tone(seconds: 0.6, amplitude: 0.2)
        for (offset, sample) in burst.enumerated() { audio[rate + offset] += sample }
        let analysis = gate.analyze(audio)
        #expect(analysis.hasSpeech)
        #expect(abs(analysis.speechSeconds - 0.6) < 0.1)
    }

    @Test func shortClickIsNotSpeech() {
        var audio = noise(seconds: 2, amplitude: 0.005)
        for offset in 0..<(rate / 10) { audio[rate + offset] += 0.5 }   // 100 ms click
        #expect(gate.analyze(audio).hasSpeech == false)
    }

    @Test func tooShortInputIsNotSpeech() {
        #expect(gate.analyze([0.3, -0.3, 0.3]).hasSpeech == false)
    }
}

/// Deterministic RNG so the noise tests never flake.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
