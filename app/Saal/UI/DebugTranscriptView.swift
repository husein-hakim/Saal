import SwiftUI

/// The last dictation and how long each stage took. Held in memory only: it
/// disappears when Saal quits.
struct DebugTranscriptView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Last dictation").font(.headline)

            ScrollView {
                Text(appState.lastTranscript.isEmpty ? "Nothing yet." : appState.lastTranscript)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(appState.lastTranscript.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))

            if let timings = appState.lastTimings {
                Grid(alignment: .leading, horizontalSpacing: 24, verticalSpacing: 4) {
                    row("Audio", String(format: "%.1f s", appState.lastAudioSeconds))
                    row("Speech gate", ms(timings.speechGateMs))
                    row("Whisper", ms(timings.transcriptionMs))
                    row("Filter", ms(timings.filterMs))
                    row("Pipeline total", ms(timings.totalMs))
                }
                .font(.system(.callout, design: .monospaced))
            }

            Text("Kept in memory only. Nothing is written to disk.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(16)
        .frame(minWidth: 560, minHeight: 360)
    }

    private func ms(_ value: Double) -> String { String(format: "%.0f ms", value) }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
        }
    }
}
