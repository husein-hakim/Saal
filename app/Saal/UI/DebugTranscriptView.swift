import SwiftUI

/// The last dictation and how long each stage took. Held in memory only: it
/// disappears when Saal quits.
struct DebugTranscriptView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Last dictation").font(.headline)

            TextPanel(title: "Pasted", text: appState.lastTranscript)
            if appState.lastCleanup != nil {
                TextPanel(title: "Whisper (before cleanup)", text: appState.lastRawTranscript)
            }
            if let cleanup = appState.lastCleanup {
                VStack(alignment: .leading, spacing: 4) {
                    Label("Cleanup \(cleanup.verdict.description)", systemImage: cleanup.verdict == .accepted ? "checkmark.seal" : "arrow.uturn.backward")
                        .foregroundStyle(cleanup.verdict == .accepted ? .green : .orange)
                    if let m = cleanup.measurement {
                        Text(String(format: "length ratio %.2f · word edit distance %.2f · numbers %@ · negations %@",
                                    m.lengthRatio, m.wordEditDistance,
                                    m.numbersMatch ? "same" : "changed", m.negationsMatch ? "same" : "changed"))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                    if case .rejected = cleanup.verdict, let candidate = cleanup.candidate {
                        Text("Rejected edit: \(candidate)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }

            if let timings = appState.lastTimings {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 4) {
                    row("Audio", String(format: "%.1f s", appState.lastAudioSeconds))
                    row("Speech gate", ms(timings.speechGateMs))
                    row("Whisper", ms(timings.transcriptionMs))
                    row("Filter", ms(timings.filterMs))
                    row("Cleanup", ms(timings.cleanupMs))
                    if let completion = appState.lastCleanup?.completion {
                        row("  prefill", "\(ms(completion.prefillMs)) · \(completion.promptTokens - completion.reusedPromptTokens) new of \(completion.promptTokens) tokens")
                        row("  generate", "\(ms(completion.generateMs)) · \(completion.generatedTokens) tokens")
                    }
                    row("Pipeline total", ms(timings.totalMs))
                }
                .font(.system(.callout, design: .monospaced))
            }

            Text("Kept in memory only. Nothing is written to disk.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(minWidth: 620, minHeight: 480)
    }

    private struct TextPanel: View {
        let title: String
        let text: String
        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    Text(text.isEmpty ? "Nothing yet." : text)
                        .font(.system(.body, design: .monospaced))
                        .foregroundStyle(text.isEmpty ? .secondary : .primary)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(minHeight: 60, maxHeight: 140)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private func ms(_ value: Double) -> String { String(format: "%.0f ms", value) }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
