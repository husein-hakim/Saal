import Foundation

struct LocalTranscriptionService {
    private let runner = ProcessRunner()

    func transcribe(audioURL: URL) async throws -> String {
        let configuration = AppConfiguration.current
        let whisperBinary = try AppPathResolver.resolve(configuration.whisperBinaryPath)
        let whisperModel = try AppPathResolver.resolve(configuration.whisperModelPath)
        try ensureFileExists(whisperModel)

        let outputBase = audioURL.deletingLastPathComponent().appendingPathComponent("raw")
        _ = try await runner.run(
            executable: whisperBinary,
            arguments: [
                "-m", whisperModel.path,
                "-f", audioURL.path,
                "-otxt",
                "-of", outputBase.path,
                "-nt"
            ],
            currentDirectoryURL: audioURL.deletingLastPathComponent()
        )

        let transcriptURL = outputBase.appendingPathExtension("txt")
        let transcript = try String(contentsOf: transcriptURL, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !transcript.isEmpty else {
            throw LocalPipelineError.emptyTranscript
        }

        return transcript
    }

    private func ensureFileExists(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LocalPipelineError.missingFile(url.path)
        }
    }
}
