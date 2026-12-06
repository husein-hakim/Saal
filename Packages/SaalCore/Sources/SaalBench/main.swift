// saal-bench: runs the same DictationPipeline the app uses over audio files and
// prints the transcript and latency for each, per model.
//
//   swift run -c release saal-bench --model whisper-base.en --model whisper-large-v3-turbo-q5_0 clip.wav ...
//
// Options:
//   --model ID     speech model from models.json (repeatable; default: the app's default)
//   --greedy       greedy decoding with no prompt (the old behaviour), instead of beam 5 + prompt
//   --runs N       timed runs per file after one warm-up run (default 3); the median is shown
//   --no-cleanup   skip the cleanup LLM (Whisper only)
//
// Latency covers speech gate + Whisper + filter + cleanup, with the models already
// loaded and warm: what a user waits for after releasing the key, minus the paste.

import Foundation
import SaalCore

struct Options {
    var models: [String] = []
    var settings = TranscriptionSettings.default
    var runs = 3
    var cleanup = true
    var files: [URL] = []
}

func parse(_ arguments: [String]) -> Options {
    var options = Options()
    var iterator = arguments.makeIterator()
    while let argument = iterator.next() {
        switch argument {
        case "--model": if let id = iterator.next() { options.models.append(id) }
        case "--greedy": options.settings = .greedy
        case "--no-cleanup": options.cleanup = false
        case "--runs": options.runs = max(1, Int(iterator.next() ?? "") ?? 3)
        default: options.files.append(URL(fileURLWithPath: argument))
        }
    }
    return options
}

func median(_ values: [Double]) -> Double {
    let sorted = values.sorted()
    return sorted[sorted.count / 2]
}

let options = parse(Array(CommandLine.arguments.dropFirst()))
guard !options.files.isEmpty else {
    FileHandle.standardError.write(Data("usage: saal-bench [--model ID]... [--greedy] [--runs N] FILE...\n".utf8))
    exit(2)
}

let store = ModelStore(manifest: try ModelManifest.bundled())
let audio = try options.files.map { ($0.lastPathComponent, try AudioFileLoader.load16kMono($0)) }
let modelIDs = options.models.isEmpty
    ? [store.manifest.defaultModel(for: .stt)!.id]
    : options.models
let mode = (options.settings.beamSize > 1 ? "beam \(options.settings.beamSize) + prompt" : "greedy")
    + (options.cleanup ? ", cleanup on" : ", cleanup off")

for id in modelIDs {
    let loadStart = ContinuousClock.now
    let pipeline = try await DictationPipeline.load(
        store: store, sttModelID: id, settings: options.settings, withCleanup: options.cleanup
    )
    let elapsed = ContinuousClock.now - loadStart
    let loadSeconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    print("\n## \(id)  (\(mode), load + warm-up \(String(format: "%.1f", loadSeconds)) s)\n")

    var totalAudio = 0.0
    var totalMs = 0.0
    var verdicts: [String: Int] = [:]
    for (name, samples) in audio {
        var last: DictationResult?
        var times: [Double] = []
        var whisperTimes: [Double] = []
        var cleanupTimes: [Double] = []
        for run in 0...options.runs {
            let result = try await pipeline.process(samples, cleanup: options.cleanup)
            if run > 0 {  // run 0 is a warm-up
                times.append(result.timings.totalMs)
                whisperTimes.append(result.timings.transcriptionMs)
                cleanupTimes.append(result.timings.cleanupMs)
            }
            last = result
        }
        guard let result = last else { continue }
        let seconds = Double(samples.count) / 16_000
        let ms = median(times)
        totalAudio += seconds
        totalMs += ms
        print(String(format: "%-24@ %5.1f s audio  %6.0f ms  (whisper %4.0f, cleanup %4.0f)",
                     name as NSString, seconds, ms, median(whisperTimes), median(cleanupTimes)))
        switch result.outcome {
        case .text(let text):
            if let cleanup = result.cleanup {
                verdicts[cleanup.verdict.description, default: 0] += 1
                print("    raw:   \(result.rawTranscript)")
                print("    final: \(text)")
                var line = "    cleanup \(cleanup.verdict)"
                if let m = cleanup.measurement {
                    line += String(format: " (ratio %.2f, wed %.2f)", m.lengthRatio, m.wordEditDistance)
                }
                if case .rejected = cleanup.verdict, let candidate = cleanup.candidate {
                    line += "\n    rejected edit: \(candidate)"
                }
                print(line)
            } else {
                print("    \(text)")
            }
        case .noSpeech: print("    (no speech)")
        case .emptyTranscript: print("    (empty)")
        }
    }
    print(String(format: "\n   total: %.1f s of audio in %.0f ms (%.0fx real time)", totalAudio, totalMs, totalAudio * 1000 / totalMs))
    if !verdicts.isEmpty {
        print("   cleanup: " + verdicts.sorted { $0.key < $1.key }.map { "\($0.key) ×\($0.value)" }.joined(separator: ", "))
    }
}
