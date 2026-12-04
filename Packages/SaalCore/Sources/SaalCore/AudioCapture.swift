@preconcurrency import AVFoundation
import Foundation
import os

public enum AudioCaptureError: Error, LocalizedError {
    case microphonePermissionDenied
    case noInputDevice
    case couldNotCreateConverter
    case engineFailedToStart(String)

    public var errorDescription: String? {
        switch self {
        case .microphonePermissionDenied: "Microphone access is off. Turn it on in System Settings → Privacy & Security → Microphone."
        case .noInputDevice: "No microphone was found."
        case .couldNotCreateConverter: "Could not convert microphone audio to 16 kHz."
        case .engineFailedToStart(let reason): "The microphone could not start: \(reason)"
        }
    }
}

/// Records the microphone straight into memory as 16 kHz mono Float32, the format
/// Whisper expects. Nothing is written to disk: when `stop()` returns the samples,
/// the capture keeps no copy.
public final class AudioCapture: @unchecked Sendable {
    /// Hard cap so a stuck key can't record forever (and grow memory without bound).
    public var maximumSeconds: Double = 300

    /// Created on `start()` and dropped on `stop()`. A long-lived engine keeps the
    /// input device open after `stop()`, which keeps the mic indicator on and holds
    /// Bluetooth headsets in call mode (music turns quiet and mono). A fresh engine
    /// per dictation means the mic is open only while you hold the key.
    private var engine: AVAudioEngine?
    private let samples = OSAllocatedUnfairLock(initialState: [Float]())
    private let latestLevel = OSAllocatedUnfairLock(initialState: Float(0))
    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false
    )!
    private var isRunning = false

    public init() {}

    /// Loudness of the most recent audio chunk (about 0.25 s), mapped from
    /// -60…0 dBFS to 0…1. For drawing a level meter; 0 when not recording.
    public var level: Float { latestLevel.withLock { $0 } }

    public static var permission: AVAuthorizationStatus {
        AVCaptureDevice.authorizationStatus(for: .audio)
    }

    public static func requestPermission() async -> Bool {
        await AVCaptureDevice.requestAccess(for: .audio)
    }

    /// Starts recording. Call from one place at a time (the app's main actor).
    public func start() throws {
        guard !isRunning else { return }
        guard Self.permission == .authorized else { throw AudioCaptureError.microphonePermissionDenied }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw AudioCaptureError.noInputDevice
        }
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioCaptureError.couldNotCreateConverter
        }

        samples.withLock { $0.removeAll(keepingCapacity: true) }
        let maximumSamples = Int(maximumSeconds * targetFormat.sampleRate)
        let ratio = targetFormat.sampleRate / inputFormat.sampleRate
        let target = targetFormat

        // The tap runs on an audio thread. It only converts and appends under a
        // short lock: no logging, no actor hops, no UI work.
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [samples, latestLevel] buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
            guard let output = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }

            var consumed = false
            var error: NSError?
            converter.convert(to: output, error: &error) { _, status in
                if consumed {
                    status.pointee = .noDataNow
                    return nil
                }
                consumed = true
                status.pointee = .haveData
                return buffer
            }
            guard error == nil, let channel = output.floatChannelData?[0] else { return }

            let chunk = Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
            latestLevel.withLock { $0 = Self.normalizedLevel(chunk) }
            samples.withLock { stored in
                let room = maximumSamples - stored.count
                if room > 0 { stored.append(contentsOf: chunk.prefix(room)) }
            }
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            engine.reset()
            throw AudioCaptureError.engineFailedToStart(error.localizedDescription)
        }
        self.engine = engine
        isRunning = true
    }

    /// Stops recording and hands back everything captured. The internal buffer is
    /// cleared, so the audio exists only in the returned array.
    public func stop() -> [Float] {
        guard isRunning else { return [] }
        if let engine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            engine.reset()
        }
        engine = nil
        isRunning = false
        latestLevel.withLock { $0 = 0 }
        return samples.withLock { stored in
            let captured = stored
            stored.removeAll(keepingCapacity: false)
            return captured
        }
    }

    static func normalizedLevel(_ chunk: [Float]) -> Float {
        guard !chunk.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in chunk { sum += sample * sample }
        let rms = (sum / Float(chunk.count)).squareRoot()
        let dbfs = 20 * log10(max(rms, 1e-6))
        return min(1, max(0, (dbfs + 60) / 60))
    }

    /// Stops and throws the audio away (e.g. the user cancelled).
    public func cancel() {
        _ = stop()
    }
}
