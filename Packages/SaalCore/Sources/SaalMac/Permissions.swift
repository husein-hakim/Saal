import AppKit
@preconcurrency import ApplicationServices
import SaalCore

/// The two permissions Saal needs, with their live status and a way to fix each.
///
/// - Microphone: to record. macOS shows its own prompt the first time.
/// - Accessibility: to see the push-to-talk key while another app is focused and
///   to paste into that app. macOS never prompts on its own; the user must enable
///   Saal in System Settings, so the app explains why and links straight there.
public enum Permissions {
    public enum Status: Sendable, Equatable { case granted, denied, notDetermined }

    public static var microphone: Status {
        switch AudioCapture.permission {
        case .authorized: .granted
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    public static var accessibility: Status {
        AXIsProcessTrusted() ? .granted : .denied
    }

    public static func requestMicrophone() async -> Bool {
        await AudioCapture.requestPermission()
    }

    /// Asks macOS to show its "would like to control this computer" dialog, which
    /// offers a button to open the right Settings pane. Only shown once per app
    /// version by the system; `openAccessibilitySettings()` always works.
    @MainActor
    public static func promptForAccessibility() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    @MainActor
    public static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    @MainActor
    public static func openMicrophoneSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")
    }

    @MainActor
    private static func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
