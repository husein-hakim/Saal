import AppKit
import SwiftUI

@main
struct SaalOpenWisprFlowApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        MenuBarExtra("Saal", systemImage: menuBarSymbol) {
            Button(menuTitle) {
                appState.toggleDictation()
            }
            .disabled(appState.dictationState.isBusy)

            if let lastErrorMessage = appState.lastErrorMessage {
                Divider()
                Text(lastErrorMessage)
                Button("Dismiss Error") {
                    appState.resetError()
                }
            }

            Divider()

            Button("Show Notch Pill") {
                appDelegate.showNotchPill()
            }

            Button("Show Debug Output") {
                appDelegate.showDebugOutput()
            }

            Button("Reveal Last Run Folder") {
                appDelegate.revealLastRunFolder()
            }
            .disabled(appState.lastRunDirectory == nil)

            SettingsLink()

            Button("Quit Saal") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q")
        }

        Settings {
            SettingsView()
        }
    }

    private var menuTitle: String {
        switch appState.dictationState {
        case .recording:
            return "Stop Dictation"
        case .transcribing:
            return "Transcribing..."
        case .rewriting:
            return "Rewriting..."
        default:
            return "Start Dictation"
        }
    }

    private var menuBarSymbol: String {
        switch appState.dictationState {
        case .recording:
            return "record.circle.fill"
        case .transcribing, .rewriting:
            return "waveform"
        case .copied:
            return "checkmark.circle.fill"
        case .error:
            return "exclamationmark.triangle.fill"
        case .idle:
            return "mic"
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlayController: NotchOverlayWindowController?
    private var debugWindowController: DebugWindowController?
    private var hotKeyService: HotKeyService?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApplication.shared.setActivationPolicy(.accessory)

        let appState = AppState.shared
        let overlayController = NotchOverlayWindowController(appState: appState)
        self.overlayController = overlayController
        overlayController.showNearNotch()

        hotKeyService = HotKeyService {
            AppState.shared.toggleDictation()
        }
        hotKeyService?.registerOptionSpace()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(screenParametersDidChange),
            name: NSApplication.didChangeScreenParametersNotification,
            object: nil
        )
    }

    func showNotchPill() {
        overlayController?.showNearNotch()
    }

    @MainActor
    func showDebugOutput() {
        if debugWindowController == nil {
            debugWindowController = DebugWindowController(appState: AppState.shared)
        }

        debugWindowController?.showWindow(nil)
        NSApplication.shared.activate()
    }

    @MainActor
    func revealLastRunFolder() {
        guard let url = AppState.shared.lastRunDirectory else {
            return
        }

        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc private func screenParametersDidChange() {
        overlayController?.positionWindow()
    }
}
