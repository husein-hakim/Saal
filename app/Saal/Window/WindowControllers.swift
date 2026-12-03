import AppKit
import SwiftUI

/// Floating, non-activating panel that hosts the pill. Clicking it never steals
/// focus from the app you are dictating into.
final class NotchOverlayWindowController: NSWindowController {
    @MainActor
    init(appState: AppState) {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 54),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = NSHostingController(rootView: NotchPillView(appState: appState))
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        super.init(window: panel)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    @MainActor
    func show() {
        positionWindow()
        window?.orderFrontRegardless()
    }

    /// Centres the pill just below the menu bar of the screen that has one.
    @MainActor
    func positionWindow() {
        guard let window, let screen = NSScreen.screens.first ?? NSScreen.main else { return }
        let frame = screen.visibleFrame
        let size = window.frame.size
        window.setFrameOrigin(NSPoint(x: frame.midX - size.width / 2, y: frame.maxY - size.height - 4))
    }
}

final class DebugWindowController: NSWindowController {
    @MainActor
    init(appState: AppState) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Saal — Last Dictation"
        window.contentViewController = NSHostingController(rootView: DebugTranscriptView(appState: appState))
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
}
