import SaalCore
import SaalMac
import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        Form {
            Section("Dictation key") {
                Picker("Key", selection: triggerBinding) {
                    ForEach(HotkeyConfiguration.presetTriggers, id: \.self) { trigger in
                        Text(trigger.displayName).tag(trigger)
                    }
                }
                Picker("Mode", selection: modeBinding) {
                    Text("Hold to talk").tag(HotkeyConfiguration.Mode.pushToTalk)
                    Text("Press to start, press to stop").tag(HotkeyConfiguration.Mode.toggle)
                }
                .pickerStyle(.radioGroup)
                if let warning = appState.hotkeyWarning {
                    Label(warning, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }

            Section("Cleanup") {
                Toggle("Clean up text with the on-device language model", isOn: $appState.cleanupEnabled)
                Text("Fixes punctuation, filler words and misheard words. If an edit changes your words too much, Saal pastes exactly what Whisper heard instead.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                PermissionRow(
                    title: "Microphone",
                    detail: "To hear you. Audio is processed in memory and never saved.",
                    status: Permissions.microphone,
                    fix: Permissions.openMicrophoneSettings
                )
                PermissionRow(
                    title: Permissions.accessibilityName,
                    detail: "To see the dictation key in other apps and paste the text where your cursor is.",
                    status: Permissions.accessibility,
                    fix: Permissions.openAccessibilitySettings
                )
            }

            Section("Privacy") {
                Text("Nothing leaves your Mac, and nothing is kept. Audio stays in memory and is discarded after transcription. No recordings, transcripts or history are written to disk. Your clipboard is restored after each paste.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            if let store = appState.modelStore {
                Section("Models") {
                    LabeledContent("Folder") {
                        Text(store.directory.path).textSelection(.enabled).font(.caption)
                    }
                    ForEach(store.manifest.models.filter(\.default)) { model in
                        LabeledContent(model.id) {
                            Text(store.isInstalled(model) ? "Installed" : "Missing")
                                .foregroundStyle(store.isInstalled(model) ? .green : .orange)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520)
        .padding(.vertical, 8)
    }

    private var triggerBinding: Binding<HotkeyConfiguration.Trigger> {
        Binding(
            get: { appState.hotkey.trigger },
            set: { appState.updateHotkey(HotkeyConfiguration(trigger: $0, mode: appState.hotkey.mode)) }
        )
    }

    private var modeBinding: Binding<HotkeyConfiguration.Mode> {
        Binding(
            get: { appState.hotkey.mode },
            set: { appState.updateHotkey(HotkeyConfiguration(trigger: appState.hotkey.trigger, mode: $0)) }
        )
    }
}

private struct PermissionRow: View {
    let title: String
    let detail: String
    let status: Permissions.Status
    let fix: @MainActor () -> Void

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if status == .granted {
                Label("On", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            } else {
                Button("Open Settings…") { fix() }
            }
        }
    }
}
