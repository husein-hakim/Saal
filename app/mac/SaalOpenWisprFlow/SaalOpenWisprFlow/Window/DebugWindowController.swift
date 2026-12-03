import AppKit
import SwiftUI

final class DebugWindowController: NSWindowController {
    init(appState: AppState) {
        let hostingController = NSHostingController(rootView: DebugTranscriptView(appState: appState))
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )

        window.title = "Saal Debug Output"
        window.contentViewController = hostingController
        window.center()

        super.init(window: window)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
