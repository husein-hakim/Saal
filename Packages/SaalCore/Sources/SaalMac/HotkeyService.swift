import AppKit
import Carbon.HIToolbox

/// Watches the configured hotkey system-wide and reports intent, not raw key events:
/// start recording, finish (transcribe), or cancel (accidental tap / key chord).
///
/// Two mechanisms, because macOS offers no single API for both:
/// - Modifier-only keys (Right ⌥…): NSEvent monitors for `flagsChanged`. Global
///   key monitors only receive events once the app is trusted for Accessibility.
/// - Key combos (⌃⌥Space…): Carbon `RegisterEventHotKey`, which delivers both
///   press and release and needs no permission.
@MainActor
public final class HotkeyService {
    public enum Event: Sendable, Equatable {
        case start
        case finish
        case cancel
    }

    public enum RegistrationError: Error, LocalizedError, Equatable {
        case shortcutUnavailable(String)
        case needsAccessibility

        public var errorDescription: String? {
            switch self {
            case .shortcutUnavailable(let name): "\(name) is already used by another app. Pick a different shortcut in Settings."
            case .needsAccessibility: "Turn on \(Permissions.accessibilityName) for Saal so it can see the push-to-talk key in other apps."
            }
        }
    }

    public private(set) var configuration: HotkeyConfiguration
    private let handler: (Event) -> Void

    private var isActive = false            // between start and finish/cancel
    private var pressedAt: Date?
    private var monitors: [Any] = []
    private var carbonHotKey: EventHotKeyRef?
    private var carbonHandler: EventHandlerRef?

    public init(configuration: HotkeyConfiguration, handler: @escaping (Event) -> Void) {
        self.configuration = configuration
        self.handler = handler
    }

    /// (Re)registers the hotkey. Throws if it can't work, so Settings can say why.
    public func register(_ configuration: HotkeyConfiguration) throws {
        unregister()
        self.configuration = configuration

        switch configuration.trigger {
        case .modifier(let key):
            installModifierMonitors(for: key)
            if Permissions.accessibility != .granted { throw RegistrationError.needsAccessibility }
        case .combo(let keyCode, let modifiers):
            try installCarbonHotKey(keyCode: keyCode, modifiers: modifiers)
        }
    }

    public func unregister() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        if let carbonHotKey { UnregisterEventHotKey(carbonHotKey) }
        if let carbonHandler { RemoveEventHandler(carbonHandler) }
        carbonHotKey = nil
        carbonHandler = nil
        isActive = false
        pressedAt = nil
    }

    /// For the menu-bar button and pill: behaves like a toggle press.
    public func manualToggle() {
        isActive ? finish() : start()
    }

    // MARK: - Intent

    private func pressed() {
        switch configuration.mode {
        case .pushToTalk where !isActive: start()
        case .toggle: isActive ? finish() : start()
        default: break
        }
    }

    private func released() {
        guard configuration.mode == .pushToTalk, isActive, let pressedAt else { return }
        if Date().timeIntervalSince(pressedAt) < HotkeyConfiguration.minimumHoldSeconds {
            cancel()
        } else {
            finish()
        }
    }

    private func start() {
        isActive = true
        pressedAt = Date()
        handler(.start)
    }

    private func finish() {
        isActive = false
        pressedAt = nil
        handler(.finish)
    }

    private func cancel() {
        isActive = false
        pressedAt = nil
        handler(.cancel)
    }

    // MARK: - Modifier-only keys

    private func installModifierMonitors(for key: ModifierKey) {
        let onFlags: (NSEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated { self?.handleFlagsChanged(event, key: key) }
        }
        let onKeyDown: (NSEvent) -> Void = { [weak self] _ in
            MainActor.assumeIsolated { self?.handleOtherKeyWhileHeld() }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: onFlags) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { onFlags($0); return $0 }) { monitors.append(local) }
        if let globalKeys = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: onKeyDown) { monitors.append(globalKeys) }
    }

    private func handleFlagsChanged(_ event: NSEvent, key: ModifierKey) {
        guard event.keyCode == key.keyCode else { return }
        let isDown = event.modifierFlags.contains(key.flag)
        isDown ? pressed() : released()
    }

    /// Right ⌥ + E types "´" on many layouts. If another key is pressed while a
    /// modifier-only push-to-talk key is held, the user is typing, not dictating.
    private func handleOtherKeyWhileHeld() {
        guard isActive, configuration.mode == .pushToTalk, case .modifier = configuration.trigger else { return }
        cancel()
    }

    // MARK: - Carbon key combos

    private func installCarbonHotKey(keyCode: UInt32, modifiers: UInt32) throws {
        var eventTypes = [
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed)),
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased)),
        ]
        let context = Unmanaged.passUnretained(self).toOpaque()
        let installStatus = InstallEventHandler(GetApplicationEventTarget(), { _, event, userData in
            guard let event, let userData else { return noErr }
            let kind = GetEventKind(event)
            let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    kind == UInt32(kEventHotKeyPressed) ? service.pressed() : service.released()
                }
            }
            return noErr
        }, eventTypes.count, &eventTypes, context, &carbonHandler)

        let hotKeyID = EventHotKeyID(signature: OSType(0x5341_414C), id: 1)   // 'SAAL'
        let registerStatus = RegisterEventHotKey(keyCode, modifiers, hotKeyID, GetApplicationEventTarget(), 0, &carbonHotKey)

        guard installStatus == noErr, registerStatus == noErr else {
            unregister()
            throw RegistrationError.shortcutUnavailable(configuration.trigger.displayName)
        }
    }
}

private extension ModifierKey {
    var flag: NSEvent.ModifierFlags {
        switch self {
        case .rightOption: .option
        case .rightCommand: .command
        case .rightControl: .control
        case .function: .function
        }
    }
}
