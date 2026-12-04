import AppKit
import SaalMac
import SwiftUI

@main
struct SaalApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState.shared

    var body: some Scene {
        MenuBarExtra("Saal", systemImage: menuBarSymbol) {
            Button(menuTitle) { appState.toggleFromUI() }
                .disabled(appState.state.isBusy || appState.state == .needsModels)

            Text("Hold \(appState.hotkey.trigger.displayName) to dictate")

            if !appState.accessibilityGranted {
                Divider()
                Text("\(Permissions.accessibilityName) is off: text is copied, not pasted")
                Button("Allow \(Permissions.accessibilityName)…") { Permissions.openAccessibilitySettings() }
            } else if let warning = appState.hotkeyWarning {
                Divider()
                Text(warning)
                Button("Open \(Permissions.accessibilityName) Settings…") { Permissions.openAccessibilitySettings() }
            }

            if appState.state == .needsModels {
                Divider()
                Text("Models missing: run scripts/fetch-models.sh")
                Button("Check Again") { appState.loadModels() }
            }

            Divider()
            Button("Show Last Dictation") { appDelegate.showDebugWindow() }
            SettingsLink { Text("Settings…") }
                .keyboardShortcut(",")
            Button("Quit Saal") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }

        Settings {
            SettingsView()
                .environmentObject(appState)
        }
    }

    private var menuTitle: String {
        switch appState.state {
        case .recording: "Stop Dictation"
        case .transcribing: "Transcribing…"
        case .loading: "Loading models…"
        default: "Start Dictation"
        }
    }

    private var menuBarSymbol: String {
        switch appState.state {
        case .recording: "record.circle.fill"
        case .transcribing, .loading: "waveform"
        case .inserted: "checkmark.circle.fill"
        case .error, .needsModels: "exclamationmark.triangle.fill"
        case .idle, .noSpeech: "mic"
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var overlay: NotchOverlayWindowController?
    private var debugWindow: DebugWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // A second copy (say, one from Xcode and one from another build folder) would
        // draw a second island and fight over the hotkey. Keep the first one.
        let me = NSRunningApplication.current
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0 != me }
        if !others.isEmpty {
            NSApplication.shared.terminate(nil)
            return
        }
        NSApplication.shared.setActivationPolicy(.accessory)
        let overlay = NotchOverlayWindowController(appState: .shared)
        overlay.show()
        self.overlay = overlay
        AppState.shared.launch()
        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.overlay?.positionWindow() }
        }
        // Coming back from System Settings: pick up a newly granted permission.
        NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { AppState.shared.refreshPermissions() }
        }
    }

    func showDebugWindow() {
        if debugWindow == nil { debugWindow = DebugWindowController(appState: .shared) }
        debugWindow?.showWindow(nil)
        NSApplication.shared.activate()
    }
}
