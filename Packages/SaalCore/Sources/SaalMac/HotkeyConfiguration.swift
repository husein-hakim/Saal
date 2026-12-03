import Carbon.HIToolbox
import Foundation

/// Which key starts dictation, and whether you hold it or tap it.
public struct HotkeyConfiguration: Codable, Sendable, Equatable {
    public enum Mode: String, Codable, Sendable, CaseIterable {
        /// Hold to record, release to transcribe (default).
        case pushToTalk
        /// Press once to start, again to stop.
        case toggle
    }

    public enum Trigger: Codable, Sendable, Equatable, Hashable {
        /// A single modifier key held on its own, e.g. Right Option.
        case modifier(ModifierKey)
        /// A key combination, e.g. ⌃⌥Space. Uses Carbon virtual key codes and modifier masks.
        case combo(keyCode: UInt32, carbonModifiers: UInt32)
    }

    public var trigger: Trigger
    public var mode: Mode

    public init(trigger: Trigger, mode: Mode) {
        self.trigger = trigger
        self.mode = mode
    }

    /// Hold Right ⌥: a single key that is rarely bound to anything and easy to hold.
    public static let `default` = HotkeyConfiguration(trigger: .modifier(.rightOption), mode: .pushToTalk)

    /// Choices offered in Settings until the shortcut recorder lands (week 3).
    public static let presetTriggers: [Trigger] = [
        .modifier(.rightOption),
        .modifier(.rightCommand),
        .modifier(.rightControl),
        .modifier(.function),
        .combo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(controlKey | optionKey)),
        .combo(keyCode: UInt32(kVK_Space), carbonModifiers: UInt32(cmdKey | shiftKey)),
    ]

    /// Taps shorter than this are treated as accidental in push-to-talk mode.
    public static let minimumHoldSeconds: Double = 0.15
}

public enum ModifierKey: String, Codable, Sendable, CaseIterable {
    case rightOption, rightCommand, rightControl, function

    /// The virtual key code macOS reports in flagsChanged events for this key.
    public var keyCode: UInt16 {
        switch self {
        case .rightOption: UInt16(kVK_RightOption)
        case .rightCommand: UInt16(kVK_RightCommand)
        case .rightControl: UInt16(kVK_RightControl)
        case .function: UInt16(kVK_Function)
        }
    }

    public var displayName: String {
        switch self {
        case .rightOption: "Right ⌥ Option"
        case .rightCommand: "Right ⌘ Command"
        case .rightControl: "Right ⌃ Control"
        case .function: "fn / Globe"
        }
    }
}

extension HotkeyConfiguration.Trigger {
    public var displayName: String {
        switch self {
        case .modifier(let key):
            return key.displayName
        case .combo(let keyCode, let modifiers):
            var symbols = ""
            if modifiers & UInt32(controlKey) != 0 { symbols += "⌃" }
            if modifiers & UInt32(optionKey) != 0 { symbols += "⌥" }
            if modifiers & UInt32(shiftKey) != 0 { symbols += "⇧" }
            if modifiers & UInt32(cmdKey) != 0 { symbols += "⌘" }
            return symbols + (keyCode == UInt32(kVK_Space) ? "Space" : "Key \(keyCode)")
        }
    }

    /// Modifier-only triggers need Accessibility to be seen while other apps are focused.
    public var needsAccessibility: Bool {
        if case .modifier = self { return true }
        return false
    }
}

extension HotkeyConfiguration {
    static let defaultsKey = "hotkeyConfiguration"

    public static func load(from defaults: UserDefaults = .standard) -> HotkeyConfiguration {
        guard let data = defaults.data(forKey: defaultsKey),
              let configuration = try? JSONDecoder().decode(HotkeyConfiguration.self, from: data) else {
            return .default
        }
        return configuration
    }

    public func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) { defaults.set(data, forKey: Self.defaultsKey) }
    }
}
