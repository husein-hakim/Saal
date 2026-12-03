import AppKit
import SwiftUI

final class NotchOverlayWindowController: NSWindowController {
    private let appState: AppState

    init(appState: AppState) {
        self.appState = appState

        let hostingController = NSHostingController(rootView: NotchPillView(appState: appState))
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 232, height: 54),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )

        panel.contentViewController = hostingController
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false

        super.init(window: panel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func showNearNotch() {
        guard let window else {
            return
        }

        positionWindow()
        window.alphaValue = 0
        window.orderFrontRegardless()

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.16
            window.animator().alphaValue = 1
        }
    }

    func positionWindow() {
        guard let window, let screen = NSScreen.main else {
            return
        }

        let frame = screen.visibleFrame
        let size = window.frame.size
        let x = frame.midX - size.width / 2
        let y = frame.maxY - size.height - 4
        window.setFrameOrigin(NSPoint(x: x, y: y))
    }
}
