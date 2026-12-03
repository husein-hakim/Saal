import AVFoundation
import Foundation

final class AudioRecorder: NSObject, AVAudioRecorderDelegate {
    private var recorder: AVAudioRecorder?
    private var outputURL: URL?

    func startRecording(to url: URL) async throws {
        let granted = await requestMicrophoneAccess()
        guard granted else {
            throw LocalPipelineError.microphonePermissionDenied
        }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]

        let recorder = try AVAudioRecorder(url: url, settings: settings)
        recorder.delegate = self
        recorder.isMeteringEnabled = true

        guard recorder.record() else {
            throw LocalPipelineError.recorderUnavailable
        }

        self.recorder = recorder
        self.outputURL = url
    }

    func stopRecording() throws -> URL {
        guard let recorder, let outputURL else {
            throw LocalPipelineError.recorderUnavailable
        }

        recorder.stop()
        self.recorder = nil
        self.outputURL = nil
        return outputURL
    }

    private func requestMicrophoneAccess() async -> Bool {
        await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                continuation.resume(returning: granted)
            }
        }
    }
}
