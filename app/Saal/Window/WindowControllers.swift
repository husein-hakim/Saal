import AppKit
import SwiftUI

/// Hosts the notch island: a transparent, borderless panel pinned to the top edge
/// of the screen with the notch, above the menu bar.
///
/// The panel is bigger than the island so the island can grow without resizing the
/// window mid-animation. It ignores the mouse except while the pointer is over the
/// island itself, so the empty area never blocks clicks on the menu bar.
@MainActor
final class NotchOverlayWindowController: NSWindowController {
    private static let canvas = CGSize(width: 640, height: 220)
    private let model: IslandModel
    private var mouseMonitors: [Any] = []

    init(appState: AppState) {
        let screen = Self.targetScreen()
        model = IslandModel(geometry: .of(screen))

        let panel = IslandPanel(
            contentRect: NSRect(origin: .zero, size: Self.canvas),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        let host = NSHostingView(rootView: NotchIslandView(appState: appState, model: model))
        host.sizingOptions = []
        panel.contentView = host
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false
        panel.isMovable = false
        panel.ignoresMouseEvents = true
        panel.acceptsMouseMovedEvents = true
        super.init(window: panel)
        installMouseMonitors()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show() {
        positionWindow()
        window?.orderFrontRegardless()
    }

    /// Pins the canvas to the top edge, centred on the notch. Called again when
    /// displays change.
    func positionWindow() {
        guard let window else { return }
        let screen = Self.targetScreen()
        model.geometry = .of(screen)
        let origin = NSPoint(
            x: screen.frame.midX - Self.canvas.width / 2,
            y: screen.frame.maxY - Self.canvas.height
        )
        window.setFrame(NSRect(origin: origin, size: Self.canvas), display: true)
    }

    /// The built-in display if it has a notch, otherwise the menu bar screen.
    private static func targetScreen() -> NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 }
            ?? NSScreen.screens.first
            ?? NSScreen.main!
    }

    // MARK: Hover

    private func installMouseMonitors() {
        // Pointer-move events carry no keystrokes, so watching them needs no permission.
        let global = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateHover() }
        }
        let local = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged]) { [weak self] event in
            MainActor.assumeIsolated { self?.updateHover() }
            return event
        }
        mouseMonitors = [global, local].compactMap { $0 }
    }

    private func updateHover() {
        guard let window else { return }
        let frame = window.frame
        let size = model.islandSize
        let island = CGRect(
            x: frame.midX - size.width / 2,
            y: frame.maxY - size.height,
            width: size.width,
            height: size.height
        ).insetBy(dx: -2, dy: -2)
        let inside = island.contains(NSEvent.mouseLocation)
        if inside != model.isHovering { model.isHovering = inside }
        if window.ignoresMouseEvents == inside { window.ignoresMouseEvents = !inside }
    }
}

/// A panel that may sit over the menu bar and never takes keyboard focus.
private final class IslandPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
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
