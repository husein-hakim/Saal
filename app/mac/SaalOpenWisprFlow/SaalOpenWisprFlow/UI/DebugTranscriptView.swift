import AppKit
import SwiftUI

struct DebugTranscriptView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Latest Run")
                        .font(.headline)
                    Text(appState.lastRunDirectory?.path ?? "No dictation run yet")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button("Reveal Run Folder") {
                    revealRunFolder()
                }
                .disabled(appState.lastRunDirectory == nil)
            }
            .padding(16)

            Divider()

            HStack(spacing: 0) {
                DebugTextPane(
                    title: "Whisper Raw Transcript",
                    text: appState.lastRawTranscript,
                    placeholder: "Raw transcript will appear here after Whisper finishes."
                )

                Divider()

                DebugTextPane(
                    title: "Qwen Rewrite",
                    text: appState.lastRewrittenText,
                    placeholder: "Rewritten clipboard text will appear here after Qwen finishes."
                )
            }
        }
        .frame(minWidth: 720, minHeight: 420)
    }

    private func revealRunFolder() {
        guard let url = appState.lastRunDirectory else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([url])
    }
}

private struct DebugTextPane: View {
    let title: String
    let text: String
    let placeholder: String

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.semibold))

                Spacer()

                Button("Copy") {
                    ClipboardService().copy(text)
                }
                .disabled(text.isEmpty)
            }

            ScrollView {
                Text(text.isEmpty ? placeholder : text)
                    .font(.system(.body, design: .monospaced))
                    .foregroundStyle(text.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .textSelection(.enabled)
                    .padding(12)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
