import Foundation

struct RewriteService {
    func rewrite(_ rawText: String, outputDirectory: URL) async throws -> String {
        let configuration = AppConfiguration.current
        let llamaBinary = try AppPathResolver.resolve(configuration.llamaBinaryPath)
        let rewriteModel = try AppPathResolver.resolve(configuration.rewriteModelPath)
        let runFinalURL = outputDirectory.appendingPathComponent("final.txt")
        let stderrURL = outputDirectory.appendingPathComponent("rewrite-stderr.log")
        let promptDebugURL = outputDirectory.appendingPathComponent("rewrite-prompt.txt")

        FileManager.default.createFile(atPath: runFinalURL.path, contents: nil)
        FileManager.default.createFile(atPath: stderrURL.path, contents: nil)

        try ensureFileExists(rewriteModel)
        try ensureFileExists(llamaBinary)

        let systemPrompt = """
        You are a natural dictation cleanup engine.

        Rewrite the transcript into clear, natural written text.

        Your job is to clean spoken dictation, not summarize it.

        Rules:

        - Do not think step by step.
        - Do not output analysis, reasoning, notes, or explanations.
        - Do not output <think> tags.

        - Preserve all ideas from the transcript.

        - Preserve the same order of ideas.

        - Do not summarize.

        - Do not remove examples.

        - Do not remove comparisons.

        - Do not remove later parts of the transcript.

        - Fix awkward phrasing caused by speech-to-text errors.

        - Fix obvious speech artifacts when the intended meaning is clear.

        - Correct obvious misheard words using context.

        - Remove accidental repetitions and filler words.

        - Merge repeated sentence fragments naturally.

        - Improve grammar, punctuation, capitalization, and sentence flow.

        - Keep the output close to the original length.

        - If a phrase is unclear, rewrite it conservatively instead of deleting it.

        - Output only the cleaned text.

        Examples:

        "game fight layer" should become "gamified layer" when the context is apps, progress, rewards, or motivation.

        "what I want for it, this is that" should become "what I want is for it to".

        "I'm testing. I'm testing it again" should become "I'm testing it again"
        """

        let userPrompt = """
        Rewrite this transcript faithfully. Keep all details:

        \(rawText)
        """

        try """
        SYSTEM:
        \(systemPrompt)

        USER:
        \(userPrompt)

        MAX TOKENS:
        \(configuration.rewriteMaxTokens)
        """.write(to: promptDebugURL, atomically: true, encoding: .utf8)

        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = llamaBinary
            process.arguments = [
                "-m", rewriteModel.path,
                "--single-turn",
                "--simple-io",
                "--no-display-prompt",
                "--reasoning", "off",
                "--reasoning-budget", "0",
                "--temp", "0",
                "-n", "\(configuration.rewriteMaxTokens)",
                "-sys", systemPrompt,
                "-p", userPrompt
            ]
            process.standardOutput = try FileHandle(forWritingTo: runFinalURL)
            process.standardError = try FileHandle(forWritingTo: stderrURL)

            try process.run()
            process.waitUntilExit()

            try? (process.standardOutput as? FileHandle)?.close()
            try? (process.standardError as? FileHandle)?.close()

            guard process.terminationStatus == 0 else {
                let stderr = (try? String(contentsOf: stderrURL, encoding: .utf8)) ?? ""
                throw LocalPipelineError.processFailed(
                    command: llamaBinary.lastPathComponent,
                    status: process.terminationStatus,
                    output: stderr
                )
            }
        }.value

        let cleaned = cleanRewriteOutput(try String(contentsOf: runFinalURL, encoding: .utf8))

        guard !cleaned.isEmpty else {
            throw LocalPipelineError.emptyRewrite
        }

        let latestFinalURL = try AppPathResolver.workDirectory()
            .appendingPathComponent("latest-final.txt")
        try cleaned.write(to: latestFinalURL, atomically: true, encoding: .utf8)

        return cleaned
    }

    private func ensureFileExists(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LocalPipelineError.missingFile(url.path)
        }
    }

    private func cleanRewriteOutput(_ output: String) -> String {
        stripThinkBlocks(from: output)
            .replacingOccurrences(of: "[end of text]", with: "")
            .replacingOccurrences(of: "<|im_end|>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func stripThinkBlocks(from output: String) -> String {
        let completePattern = #"(?s)<think>.*?</think>"#
        var cleaned = output.replacingOccurrences(
            of: completePattern,
            with: "",
            options: .regularExpression
        )

        if let danglingStart = cleaned.range(of: "<think>") {
            cleaned.removeSubrange(danglingStart.lowerBound..<cleaned.endIndex)
        }

        return cleaned
    }
}
