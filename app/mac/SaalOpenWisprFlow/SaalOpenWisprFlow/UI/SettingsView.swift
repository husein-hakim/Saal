import SwiftUI

struct SettingsView: View {
    @AppStorage("whisperBinaryPath") private var whisperBinaryPath = AppConfiguration.defaultWhisperBinaryPath
    @AppStorage("whisperModelPath") private var whisperModelPath = AppConfiguration.defaultWhisperModelPath
    @AppStorage("llamaBinaryPath") private var llamaBinaryPath = AppConfiguration.defaultLlamaBinaryPath
    @AppStorage("rewriteModelPath") private var rewriteModelPath = AppConfiguration.defaultRewriteModelPath
    @AppStorage("rewriteMaxTokens") private var rewriteMaxTokens = AppConfiguration.defaultRewriteMaxTokens

    var body: some View {
        Form {
            Section("Local Pipeline") {
                TextField("Whisper binary", text: $whisperBinaryPath)
                TextField("Whisper model", text: $whisperModelPath)
                TextField("Llama completion binary", text: $llamaBinaryPath)
                TextField("Rewrite model", text: $rewriteModelPath)
            }

            Section("Rewrite") {
                Stepper("Max output tokens: \(rewriteMaxTokens)", value: $rewriteMaxTokens, in: 128...4096, step: 128)
            }

            Text("Relative paths resolve from the repository root. Absolute paths and ~ are also supported.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 560)
    }
}
