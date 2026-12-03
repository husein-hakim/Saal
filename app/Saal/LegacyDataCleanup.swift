import AppKit

/// v0 kept every recording, transcript and prompt in
/// ~/Library/Application Support/SaalOpenWisprFlow. v0.1 keeps nothing, so on first
/// launch we offer to move that folder to the Trash (recoverable, never deleted outright).
@MainActor
enum LegacyDataCleanup {
    private static let askedKey = "legacyDataCleanupAsked"

    static func offerIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: askedKey) else { return }

        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let legacy = support.appendingPathComponent("SaalOpenWisprFlow", isDirectory: true)
        guard FileManager.default.fileExists(atPath: legacy.path) else {
            defaults.set(true, forKey: askedKey)
            return
        }

        let alert = NSAlert()
        alert.messageText = "Remove old recordings?"
        alert.informativeText = "An earlier version of Saal saved your recordings and transcripts in \(legacy.path). This version keeps nothing. Move that folder to the Trash?"
        alert.addButton(withTitle: "Move to Trash")
        alert.addButton(withTitle: "Keep")
        NSApplication.shared.activate()

        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.recycle([legacy]) { _, _ in }
        }
        defaults.set(true, forKey: askedKey)
    }
}
