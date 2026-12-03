import Foundation

struct ProcessRunner {
    func run(executable: URL, arguments: [String], currentDirectoryURL: URL? = nil, standardInput: String? = nil) async throws -> String {
        try ensureFileExists(executable)

        return try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.currentDirectoryURL = currentDirectoryURL

            let outputPipe = Pipe()
            let errorPipe = Pipe()
            process.standardOutput = outputPipe
            process.standardError = errorPipe
            let outputCollector = PipeCollector()
            let errorCollector = PipeCollector()

            outputPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else {
                    return
                }
                outputCollector.append(data)
            }

            errorPipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                guard !data.isEmpty else {
                    return
                }
                errorCollector.append(data)
            }

            defer {
                outputPipe.fileHandleForReading.readabilityHandler = nil
                errorPipe.fileHandleForReading.readabilityHandler = nil
            }

            if let standardInput {
                let inputPipe = Pipe()
                process.standardInput = inputPipe
                try process.run()
                if let data = standardInput.data(using: .utf8) {
                    inputPipe.fileHandleForWriting.write(data)
                }
                try? inputPipe.fileHandleForWriting.close()
            } else {
                try process.run()
            }

            process.waitUntilExit()

            let output = outputCollector.string()
            let error = errorCollector.string()
            let combined = output + error

            guard process.terminationStatus == 0 else {
                throw LocalPipelineError.processFailed(
                    command: executable.lastPathComponent,
                    status: process.terminationStatus,
                    output: combined
                )
            }

            return output
        }.value
    }

    private func ensureFileExists(_ url: URL) throws {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw LocalPipelineError.missingFile(url.path)
        }
    }
}

private final class PipeCollector: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func append(_ newData: Data) {
        lock.lock()
        data.append(newData)
        lock.unlock()
    }

    func string() -> String {
        lock.lock()
        let snapshot = data
        lock.unlock()
        return String(data: snapshot, encoding: .utf8) ?? ""
    }
}
