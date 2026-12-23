import AppKit
import Carbon
import Foundation

/// A global keyboard shortcut: Carbon key code + modifier mask, plus the label
/// shown for the key. Two shortcuts with the same key code and modifiers are
/// the same combination even if their labels differ (see `combination`).
public struct HotkeyShortcut: Codable, Equatable, Hashable, Sendable {
    public let keyCode: UInt32
    public let modifiers: UInt32
    public let keyLabel: String

    public init(keyCode: UInt32, modifiers: UInt32, keyLabel: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.keyLabel = keyLabel
    }

    /// What Carbon registers: key code + modifiers. Used for duplicate checks.
    public var combination: [UInt32] { [keyCode, modifiers] }

    public var displayString: String {
        var value = ""
        if modifiers & UInt32(controlKey) != 0 { value += "⌃" }
        if modifiers & UInt32(optionKey) != 0 { value += "⌥" }
        if modifiers & UInt32(shiftKey) != 0 { value += "⇧" }
        if modifiers & UInt32(cmdKey) != 0 { value += "⌘" }
        return value + keyLabel
    }

    public static func from(event: NSEvent) -> HotkeyShortcut? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var modifiers: UInt32 = 0
        if flags.contains(.control) { modifiers |= UInt32(controlKey) }
        if flags.contains(.option) { modifiers |= UInt32(optionKey) }
        if flags.contains(.shift) { modifiers |= UInt32(shiftKey) }
        if flags.contains(.command) { modifiers |= UInt32(cmdKey) }
        guard modifiers != 0, let keyLabel = keyLabel(for: event) else { return nil }
        return HotkeyShortcut(
            keyCode: UInt32(event.keyCode),
            modifiers: modifiers,
            keyLabel: keyLabel
        )
    }

    public static func modifierDisplayString(for flags: NSEvent.ModifierFlags) -> String {
        let flags = flags.intersection(.deviceIndependentFlagsMask)
        var value = ""
        if flags.contains(.control) { value += "⌃" }
        if flags.contains(.option) { value += "⌥" }
        if flags.contains(.shift) { value += "⇧" }
        if flags.contains(.command) { value += "⌘" }
        return value
    }

    private static func keyLabel(for event: NSEvent) -> String? {
        switch Int(event.keyCode) {
        case kVK_Return: return "↩"
        case kVK_ANSI_KeypadEnter: return "⌤"
        case kVK_Tab: return "⇥"
        case kVK_Space: return "Space"
        case kVK_Delete: return "⌫"
        case kVK_ForwardDelete: return "⌦"
        case kVK_LeftArrow: return "←"
        case kVK_RightArrow: return "→"
        case kVK_UpArrow: return "↑"
        case kVK_DownArrow: return "↓"
        case kVK_Home: return "Home"
        case kVK_End: return "End"
        case kVK_PageUp: return "Page Up"
        case kVK_PageDown: return "Page Down"
        case kVK_F1: return "F1"
        case kVK_F2: return "F2"
        case kVK_F3: return "F3"
        case kVK_F4: return "F4"
        case kVK_F5: return "F5"
        case kVK_F6: return "F6"
        case kVK_F7: return "F7"
        case kVK_F8: return "F8"
        case kVK_F9: return "F9"
        case kVK_F10: return "F10"
        case kVK_F11: return "F11"
        case kVK_F12: return "F12"
        default:
            let value = event.charactersIgnoringModifiers?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            return value?.isEmpty == false ? value : nil
        }
    }
}

/// The three configurable global shortcuts.
public enum ShortcutSlot: CaseIterable, Sendable {
    case timer
    case floatingTimer
    case captureNote

    public var title: String {
        switch self {
        case .timer: return "Timer"
        case .floatingTimer: return "Floating timer"
        case .captureNote: return "Capture note"
        }
    }

    /// What pressing it does, shown under the title in Settings.
    public var detail: String {
        switch self {
        case .timer: return "Start, pause or resume"
        case .floatingTimer: return "Show or hide it"
        case .captureNote: return "Open or close the capture panel"
        }
    }
}

public struct HotkeySettings: Codable, Equatable, Sendable {
    public var timer: HotkeyShortcut
    public var floatingTimer: HotkeyShortcut
    public var captureNote: HotkeyShortcut

    public init(timer: HotkeyShortcut, floatingTimer: HotkeyShortcut, captureNote: HotkeyShortcut) {
        self.timer = timer
        self.floatingTimer = floatingTimer
        self.captureNote = captureNote
    }

    /// One ⇧⌥ family. Not ⌥Space (Raycast's default), ⌃⌥ (Rectangle) or
    /// ⇧⌘Space (1Password).
    public static let defaults = HotkeySettings(
        timer: HotkeyShortcut(
            keyCode: UInt32(kVK_Return),
            modifiers: UInt32(shiftKey | optionKey),
            keyLabel: "↩"
        ),
        floatingTimer: HotkeyShortcut(
            keyCode: UInt32(kVK_ANSI_P),
            modifiers: UInt32(shiftKey | optionKey),
            keyLabel: "P"
        ),
        captureNote: HotkeyShortcut(
            keyCode: UInt32(kVK_Space),
            modifiers: UInt32(shiftKey | optionKey),
            keyLabel: "Space"
        )
    )

    public var all: [HotkeyShortcut] { [timer, floatingTimer, captureNote] }

    public subscript(slot: ShortcutSlot) -> HotkeyShortcut {
        get {
            switch slot {
            case .timer: return timer
            case .floatingTimer: return floatingTimer
            case .captureNote: return captureNote
            }
        }
        set {
            switch slot {
            case .timer: timer = newValue
            case .floatingTimer: floatingTimer = newValue
            case .captureNote: captureNote = newValue
            }
        }
    }

    /// The other slot already bound to `shortcut`'s key combination, if any.
    public func slot(using shortcut: HotkeyShortcut, excluding slot: ShortcutSlot) -> ShortcutSlot? {
        ShortcutSlot.allCases.first { $0 != slot && self[$0].combination == shortcut.combination }
    }
}

public final class HotkeySettingsStore {
    private static let key = "globalHotkeySettings"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public func load() -> HotkeySettings {
        guard
            let data = defaults.data(forKey: Self.key),
            let settings = try? JSONDecoder().decode(HotkeySettings.self, from: data)
        else {
            return .defaults
        }
        return settings
    }

    public func save(_ settings: HotkeySettings) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
