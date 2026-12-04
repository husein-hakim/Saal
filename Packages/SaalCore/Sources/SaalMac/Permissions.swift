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

    /// What System Settings calls the Accessibility list. macOS 27 renamed it
    /// "Device Control and Data Access"; the permission itself is the same.
    public static var accessibilityName: String {
        ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 27, minorVersion: 0, patchVersion: 0))
            ? "Device Control" : "Accessibility"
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
        openPrivacyPane("Privacy_Accessibility")
    }

    @MainActor
    public static func openMicrophoneSettings() {
        openPrivacyPane("Privacy_Microphone")
    }

    /// System Settings (macOS 13+) only deep-links to a privacy list through the
    /// Privacy & Security extension ID; the older `com.apple.preference.security`
    /// form now stops at the top of Privacy & Security.
    @MainActor
    private static func openPrivacyPane(_ anchor: String) {
        let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?\(anchor)")!
        NSWorkspace.shared.open(url)
    }
}
