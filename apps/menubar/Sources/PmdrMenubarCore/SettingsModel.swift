import Foundation
import Observation

// MARK: - Fields

/// The numeric `pmdr config` keys Settings edits, with the range each is
/// clamped to so the window can never hold an invalid value.
public enum SettingsNumber: CaseIterable, Sendable {
    case focusMinutes
    case shortBreakMinutes
    case longBreakMinutes
    case longBreakEvery
    case dailyGoal

    public var configKey: String {
        switch self {
        case .focusMinutes: return "focusMinutes"
        case .shortBreakMinutes: return "shortBreakMinutes"
        case .longBreakMinutes: return "longBreakMinutes"
        case .longBreakEvery: return "longBreakEvery"
        case .dailyGoal: return "dailyGoal"
        }
    }

    public var title: String {
        switch self {
        case .focusMinutes: return "Focus"
        case .shortBreakMinutes: return "Short break"
        case .longBreakMinutes: return "Long break"
        case .longBreakEvery: return "Long break every"
        case .dailyGoal: return "Daily goal"
        }
    }

    /// Unit shown after the value ("25 min", "4 blocks").
    public var unit: String {
        switch self {
        case .focusMinutes, .shortBreakMinutes, .longBreakMinutes: return "min"
        case .longBreakEvery, .dailyGoal: return "blocks"
        }
    }

    public var range: ClosedRange<Int> {
        switch self {
        case .focusMinutes: return 1...240
        case .shortBreakMinutes: return 1...60
        case .longBreakMinutes: return 1...120
        case .longBreakEvery: return 1...20
        case .dailyGoal: return 1...99
        }
    }

    public func clamp(_ value: Int) -> Int {
        min(range.upperBound, max(range.lowerBound, value))
    }

    /// Reject a whole mixed paste rather than turning "1.5" into 15.
    /// A blank field is a temporary edit and never becomes a config value.
    public func editingText(_ proposed: String, replacing previous: String) -> String {
        if proposed.isEmpty { return "" }
        guard proposed.utf8.allSatisfy({ (48...57).contains($0) }),
              let value = Int(proposed) else { return previous }
        return String(clamp(value))
    }
}

/// The two end-of-phase sound keys.
public enum SettingsSound: CaseIterable, Sendable {
    case focusEnd
    case breakEnd

    public var configKey: String {
        switch self {
        case .focusEnd: return "focusEndSound"
        case .breakEnd: return "breakEndSound"
        }
    }

    public var title: String {
        switch self {
        case .focusEnd: return "Focus ends"
        case .breakEnd: return "Break ends"
        }
    }

    /// Built-in macOS alert sounds offered in the picker.
    public static let builtInNames = [
        "Basso", "Blow", "Bottle", "Frog", "Funk", "Glass", "Hero",
        "Morse", "Ping", "Pop", "Purr", "Sosumi", "Submarine", "Tink",
    ]
}

/// One CLI-backed setting.
public enum SettingsField: Hashable, Sendable {
    case number(SettingsNumber)
    case sound(SettingsSound)
    case updateCheck

    public var configKey: String {
        switch self {
        case .number(let number): return number.configKey
        case .sound(let sound): return sound.configKey
        case .updateCheck: return "updateCheck"
        }
    }

    public var title: String {
        switch self {
        case .number(let number): return number.title
        case .sound(let sound): return sound.title
        case .updateCheck: return SettingsModel.updateCheckTitle
        }
    }

    /// Stable write order (matches the window's top-to-bottom order).
    public static let all: [SettingsField] =
        SettingsNumber.allCases.map(SettingsField.number) + SettingsSound.allCases.map(SettingsField.sound)
        + [.updateCheck]
}

/// One `pmdr config set <key> <value>` call.
public struct ConfigChange: Equatable, Sendable {
    public let field: SettingsField
    public let value: String

    public var key: String { field.configKey }
}

// MARK: - Values

/// Mutable mirror of `PmdrConfig` for the Settings window. Numeric writes are
/// clamped to each field's range.
public struct SettingsValues: Equatable, Sendable {
    private var numbers: [SettingsNumber: Int]
    private var sounds: [SettingsSound: String]
    public var updateCheck: Bool

    public init(config: PmdrConfig) {
        numbers = [
            .focusMinutes: config.focusMinutes,
            .shortBreakMinutes: config.shortBreakMinutes,
            .longBreakMinutes: config.longBreakMinutes,
            .longBreakEvery: config.longBreakEvery,
            .dailyGoal: config.dailyGoal,
        ]
        sounds = [.focusEnd: config.focusEndSound, .breakEnd: config.breakEndSound]
        updateCheck = config.updateCheck
    }

    public subscript(number: SettingsNumber) -> Int {
        get { numbers[number] ?? 0 }
        set { numbers[number] = number.clamp(newValue) }
    }

    public subscript(sound: SettingsSound) -> String {
        get { sounds[sound] ?? "" }
        set { sounds[sound] = newValue }
    }

    public var config: PmdrConfig {
        PmdrConfig(
            focusMinutes: self[.focusMinutes],
            shortBreakMinutes: self[.shortBreakMinutes],
            longBreakMinutes: self[.longBreakMinutes],
            longBreakEvery: self[.longBreakEvery],
            dailyGoal: self[.dailyGoal],
            focusEndSound: self[.focusEnd],
            breakEndSound: self[.breakEnd],
            updateCheck: updateCheck
        )
    }

    public func value(of field: SettingsField) -> String {
        switch field {
        case .number(let number): return String(self[number])
        case .sound(let sound): return self[sound]
        case .updateCheck: return updateCheck ? "on" : "off"
        }
    }

    /// Copies one field's value from `other`.
    public mutating func adopt(_ field: SettingsField, from other: SettingsValues) {
        switch field {
        case .number(let number): numbers[number] = other.numbers[number]
        case .sound(let sound): sounds[sound] = other.sounds[sound]
        case .updateCheck: updateCheck = other.updateCheck
        }
    }

    /// Only the keys that differ from `baseline`, in window order.
    public func changes(from baseline: SettingsValues) -> [ConfigChange] {
        SettingsField.all
            .filter { value(of: $0) != baseline.value(of: $0) }
            .map { ConfigChange(field: $0, value: value(of: $0)) }
    }

    /// Picker options: the built-ins, plus a custom name set via the CLI.
    public func soundOptions(for sound: SettingsSound) -> [String] {
        let current = self[sound]
        let names = SettingsSound.builtInNames
        return names.contains(current) || current.isEmpty ? names : names + [current]
    }
}

// MARK: - Model

/// `pmdr config set`. `PmdrClient` is the production conformer.
public protocol ConfigWriting: Sendable {
    func setConfigValue(key: String, value: String) async throws
}

extension PmdrClient: ConfigWriting {}

/// A recorded shortcut that was refused because another action already uses it.
public struct ShortcutConflict: Equatable, Sendable {
    public let slot: ShortcutSlot
    public let shortcut: HotkeyShortcut
    public let takenBy: ShortcutSlot

    public var message: String {
        "\(shortcut.displayString) is already used by \(takenBy.title)."
    }
}

/// State and intents for the live-apply Settings window.
///
/// - **Live apply.** Every change is written through the CLI — only the keys
///   that differ from the last value the CLI accepted (`committed`).
/// - **Debounce.** Stepper/typing changes wait `debounce` seconds so a burst
///   of clicks becomes one write of the final value. Pickers, toggles and
///   Restore Defaults write immediately. `flush()` (window close) writes now.
/// - **Serialized.** Writes run one batch at a time, in order.
/// - **Failure.** A rejected write sets `errorMessage` and puts that control
///   back to the last value the CLI accepted, so the window never shows a
///   value that isn't in effect. The next successful write clears the error.
/// - **Shortcuts.** A recorded shortcut that duplicates another action is
///   refused with `shortcutConflict`; valid ones are re-registered at once.
@MainActor
@Observable
public final class SettingsModel {
    // MARK: State

    /// What the controls show.
    public private(set) var values: SettingsValues
    /// Last values the CLI accepted.
    public private(set) var committed: SettingsValues
    public private(set) var launchAtLogin = false
    public private(set) var shortcuts: HotkeySettings
    public private(set) var isRecordingShortcut = false
    public private(set) var shortcutConflict: ShortcutConflict?
    /// Inline error for the most recent failed write.
    public private(set) var errorMessage: String?

    // MARK: Dependencies

    @ObservationIgnored private let writer: any ConfigWriting
    @ObservationIgnored private let loginItem: LoginItemToggle?
    @ObservationIgnored private let debounce: TimeInterval
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async throws -> Void
    @ObservationIgnored private let previewSound: (String) -> Void
    @ObservationIgnored private let onConfigCommitted: (PmdrConfig) -> Void
    @ObservationIgnored private let applyShortcuts: (HotkeySettings) -> Bool
    @ObservationIgnored private let onRecordingChanged: (Bool) -> Void
    @ObservationIgnored private var debounceTask: Task<Void, Never>?
    @ObservationIgnored private var writeChain: Task<Void, Never>?
    @ObservationIgnored private var desiredLaunchAtLogin = false

    /// - Parameters:
    ///   - writer: `pmdr config set` (the `PmdrClient`).
    ///   - loginItem: shared launch-at-login cache; nil disables the toggle.
    ///   - debounce: delay before stepper/typing changes are written.
    ///   - sleep: waits `debounce`; must throw on cancellation.
    ///   - previewSound: plays a sound when the user picks one.
    ///   - onConfigCommitted: the config after each batch of accepted writes.
    ///   - applyShortcuts: registers new global hotkeys; false if that failed.
    ///   - onRecordingChanged: suspend/resume global hotkeys while recording.
    public init(
        writer: any ConfigWriting,
        loginItem: LoginItemToggle?,
        debounce: TimeInterval = 0.5,
        sleep: @escaping @Sendable (TimeInterval) async throws -> Void = { seconds in
            try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        },
        previewSound: @escaping (String) -> Void = { _ in },
        onConfigCommitted: @escaping (PmdrConfig) -> Void = { _ in },
        applyShortcuts: @escaping (HotkeySettings) -> Bool = { _ in true },
        onRecordingChanged: @escaping (Bool) -> Void = { _ in }
    ) {
        self.writer = writer
        self.loginItem = loginItem
        self.debounce = debounce
        self.sleep = sleep
        self.previewSound = previewSound
        self.onConfigCommitted = onConfigCommitted
        self.applyShortcuts = applyShortcuts
        self.onRecordingChanged = onRecordingChanged
        values = SettingsValues(config: .defaults)
        committed = SettingsValues(config: .defaults)
        shortcuts = .defaults
    }

    /// The serialized write chain's tail, if any.
    public var pendingWrites: Task<Void, Never>? { writeChain }

    // MARK: Load

    /// Shows the given state. Drops any change still waiting on the debounce.
    public func load(config: PmdrConfig, launchAtLogin: Bool, shortcuts: HotkeySettings) {
        debounceTask?.cancel()
        debounceTask = nil
        values = SettingsValues(config: config)
        committed = values
        self.launchAtLogin = launchAtLogin
        desiredLaunchAtLogin = launchAtLogin
        self.shortcuts = shortcuts
        shortcutConflict = nil
        errorMessage = nil
    }

    // MARK: Intents

    /// Stepper/typing change: clamped, written after the debounce.
    public func set(_ number: SettingsNumber, to value: Int) {
        let clamped = number.clamp(value)
        guard values[number] != clamped else { return }
        values[number] = clamped
        scheduleWrite()
    }

    /// A sound the user picked: previewed, then written at once.
    public func chooseSound(_ name: String, for sound: SettingsSound) {
        previewSound(name)
        guard values[sound] != name else { return }
        values[sound] = name
        flush()
    }

    /// Plays the sound currently chosen for `sound`, without changing it.
    public func previewSound(for sound: SettingsSound) {
        previewSound(values[sound])
    }

    public func setUpdateCheck(_ enabled: Bool) {
        guard values.updateCheck != enabled else { return }
        values.updateCheck = enabled
        flush()
    }

    public func setLaunchAtLogin(_ enabled: Bool) {
        guard let loginItem else { return }
        launchAtLogin = enabled
        desiredLaunchAtLogin = enabled
        enqueue { [weak self] in
            guard loginItem.isEnabled != enabled else { return }
            let outcome = await loginItem.toggle()
            guard let self else { return }
            // A later toggle is queued behind this one; let it settle the switch.
            let isLatest = self.desiredLaunchAtLogin == enabled
            switch outcome {
            case .updated(let actual):
                if isLatest { self.launchAtLogin = actual }
                self.errorMessage = nil
            case .failed(let message):
                if isLatest { self.launchAtLogin = loginItem.isEnabled }
                self.errorMessage = "Couldn't change \(Self.loginItemTitle): \(message)"
            }
        }
    }

    public func setRecordingShortcut(_ recording: Bool) {
        guard recording != isRecordingShortcut else { return }
        isRecordingShortcut = recording
        if recording { shortcutConflict = nil }
        onRecordingChanged(recording)
    }

    /// A shortcut the user recorded for `slot`. Refused (with
    /// `shortcutConflict`) if another action already uses it; otherwise the
    /// global hotkeys are re-registered with it.
    public func record(_ shortcut: HotkeyShortcut, for slot: ShortcutSlot) {
        if let other = shortcuts.slot(using: shortcut, excluding: slot) {
            shortcutConflict = ShortcutConflict(slot: slot, shortcut: shortcut, takenBy: other)
            return
        }
        shortcutConflict = nil
        guard shortcuts[slot] != shortcut else { return }
        var next = shortcuts
        next[slot] = shortcut
        apply(next)
    }

    /// Timer, sound and shortcut settings back to their defaults, applied at
    /// once. Launch at login is left alone: it's a system integration the user
    /// chose, not a preference with a default. So are update checks: someone who
    /// turned them off must not have them come back with their timer lengths.
    public func restoreDefaults() {
        shortcutConflict = nil
        values = defaultValues
        flush()
        if shortcuts != .defaults { apply(.defaults) }
    }

    public var isAtDefaults: Bool {
        values == defaultValues && shortcuts == .defaults
    }

    private var defaultValues: SettingsValues {
        var defaults = SettingsValues(config: .defaults)
        defaults.updateCheck = values.updateCheck
        return defaults
    }

    /// Writes any debounced change now.
    @discardableResult
    public func flush() -> Task<Void, Never> {
        debounceTask?.cancel()
        debounceTask = nil
        return enqueue { [weak self] in await self?.writeChanges() }
    }

    public func dismissError() {
        errorMessage = nil
    }

    public static let loginItemTitle = "Launch at login"
    public static let updateCheckTitle = "Check for updates"

    // MARK: Private

    private func apply(_ next: HotkeySettings) {
        if applyShortcuts(next) {
            shortcuts = next
        } else {
            errorMessage = "Couldn't register the shortcut. Another app may already be using it."
        }
    }

    private func scheduleWrite() {
        debounceTask?.cancel()
        let sleep = self.sleep
        let delay = debounce
        debounceTask = Task { [weak self] in
            do { try await sleep(delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    @discardableResult
    private func enqueue(_ work: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let previous = writeChain
        let task = Task { @MainActor in
            await previous?.value
            await work()
        }
        writeChain = task
        return task
    }

    /// Writes what differs from `committed`, one key at a time.
    private func writeChanges() async {
        let target = values
        let changes = target.changes(from: committed)
        guard !changes.isEmpty else { return }
        var accepted = false
        var failure: String?
        for change in changes {
            do {
                try await writer.setConfigValue(key: change.key, value: change.value)
                committed.adopt(change.field, from: target)
                accepted = true
            } catch {
                failure = "Couldn't save \(change.field.title): \(ClientFailure(error).message)"
                // Snap back unless the user has already moved on to a newer value.
                if values.value(of: change.field) == change.value {
                    values.adopt(change.field, from: committed)
                }
            }
        }
        // A batch with any rejected key keeps the error up; a clean one clears it.
        errorMessage = failure
        if accepted { onConfigCommitted(committed.config) }
    }
}
