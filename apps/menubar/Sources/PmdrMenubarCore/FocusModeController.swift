import Foundation
@preconcurrency import Intents
import os.log

/// Runs a user's Shortcut by name. Abstracted so tests can record runs instead
/// of launching `/usr/bin/shortcuts`.
public protocol ShortcutRunning: Sendable {
    func run(named name: String) async throws
}

/// Reports whether a macOS Focus is already on. `nil` means pmdr can't tell.
public protocol FocusStatusReading: Sendable {
    func isFocused() async -> Bool?
}

/// The Shortcuts pmdr runs. pmdr ships them signed in its bundle; the user
/// adds them once, when they turn Focus mode on. An empty name means off.
public struct FocusModeShortcuts: Equatable, Sendable {
    public var on: String
    public var off: String

    public static let bundledOn = "pmdr Focus On"
    public static let bundledOff = "pmdr Focus Off"
    public static let bundledNames = [bundledOn, bundledOff]
    public static let userDefaultsEnabledKey = "focusModeEnabled"

    public init(on: String = "", off: String = "") {
        self.on = on
        self.off = off
    }

    /// Both are needed: pmdr never turns on a Focus it can't turn off again.
    public var isEnabled: Bool { !on.isEmpty && !off.isEmpty }

    public static func fromUserDefaults(_ defaults: UserDefaults = .standard) -> FocusModeShortcuts {
        defaults.bool(forKey: userDefaultsEnabledKey)
            ? FocusModeShortcuts(on: bundledOn, off: bundledOff)
            : FocusModeShortcuts()
    }

    /// Bundled Shortcuts the user hasn't added yet.
    public static func missing(from installed: [String]) -> [String] {
        bundledNames.filter { !installed.contains($0) }
    }
}

/// Turns a macOS Focus on while a pomodoro focus phase runs, through two
/// Shortcuts the user owns. macOS has no public API that sets Focus.
///
/// Level-triggered: each status says whether Focus *should* be on, and a
/// Shortcut runs only when that answer changes. A paused focus still counts as
/// focus, and a waiting break does not.
///
/// pmdr only turns off a Focus it turned on. When a Focus is already on as a
/// session starts, pmdr leaves it to the user and doesn't touch it at the end.
@MainActor
public final class FocusModeController {
    private let runner: ShortcutRunning
    private let focusStatus: FocusStatusReading
    private let shortcuts: () -> FocusModeShortcuts
    private let log = OSLog(subsystem: "dev.pmdr.menubar", category: "focus-mode")

    /// What the last status asked for.
    private var wantsFocus = false
    /// The off Shortcut to run when the session ends, set only when pmdr
    /// turned Focus on. Kept by name so a Settings change mid-session still
    /// undoes what pmdr did.
    private var ownedOffShortcut: String?
    private var chain: Task<Void, Never>?

    public init(
        runner: ShortcutRunning,
        focusStatus: FocusStatusReading,
        shortcuts: @escaping () -> FocusModeShortcuts
    ) {
        self.runner = runner
        self.focusStatus = focusStatus
        self.shortcuts = shortcuts
    }

    public static func wantsFocus(_ status: Status) -> Bool {
        switch status {
        case .running(let active), .paused(let active):
            return active.phase == .focus
        case .idle:
            return false
        }
    }

    /// Feed every status the app shows. Returns the queued work so tests can
    /// await it. Runs are serialized, so a fast start → stop can't overlap.
    @discardableResult
    public func update(for status: Status) -> Task<Void, Never> {
        let want = Self.wantsFocus(status)
        guard want != wantsFocus else { return chain ?? Task {} }
        wantsFocus = want
        return enqueue { controller in
            if want {
                await controller.turnOn()
            } else {
                await controller.turnOff()
            }
        }
    }

    /// Undo pmdr's Focus before quitting, so it doesn't outlive the app.
    public func release() async {
        wantsFocus = false
        await enqueue { await $0.turnOff() }.value
    }

    private func enqueue(_ work: @escaping @MainActor (FocusModeController) async -> Void) -> Task<Void, Never> {
        let previous = chain
        let task = Task { @MainActor [weak self] in
            await previous?.value
            guard let self else { return }
            await work(self)
        }
        chain = task
        return task
    }

    private func turnOn() async {
        // Only act if the latest status still wants Focus: start → stop can
        // queue both before either runs.
        guard wantsFocus, ownedOffShortcut == nil else { return }
        let names = shortcuts()
        guard names.isEnabled else { return }
        if await focusStatus.isFocused() == true {
            os_log("A Focus is already on; leaving it to the user", log: log, type: .info)
            return
        }
        do {
            try await runner.run(named: names.on)
            ownedOffShortcut = names.off
        } catch {
            os_log("Focus on shortcut failed: %{public}@", log: log, type: .error, String(describing: error))
        }
    }

    private func turnOff() async {
        guard !wantsFocus, let off = ownedOffShortcut else { return }
        ownedOffShortcut = nil
        do {
            try await runner.run(named: off)
        } catch {
            os_log("Focus off shortcut failed: %{public}@", log: log, type: .error, String(describing: error))
        }
    }
}

// MARK: - Production implementations

public enum ShortcutRunnerError: Error, Equatable {
    case nonZeroExit(code: Int32, stderr: String)
}

/// Runs Shortcuts through `/usr/bin/shortcuts`, which works headlessly and
/// needs no extra entitlement.
public struct CommandLineShortcutRunner: ShortcutRunning {
    public init() {}

    public func run(named name: String) async throws {
        try await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["run", name]
            let stderr = Pipe()
            process.standardError = stderr
            process.standardOutput = FileHandle.nullDevice
            try process.run()
            let errorData = stderr.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw ShortcutRunnerError.nonZeroExit(
                    code: process.terminationStatus,
                    stderr: String(data: errorData, encoding: .utf8) ?? ""
                )
            }
        }.value
    }

    /// Names of the user's Shortcuts. Empty on failure.
    public static func listShortcuts() async -> [String] {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            let stdout = Pipe()
            process.standardOutput = stdout
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return [] }
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { return [] }
            return (String(data: data, encoding: .utf8) ?? "")
                .split(whereSeparator: \.isNewline)
                .map(String.init)
                .filter { !$0.isEmpty }
                .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }.value
    }
}

/// Reads Focus through `INFocusStatusCenter`. It answers only once the user
/// grants Focus Status access; until then pmdr can't tell and reports `nil`.
public struct SystemFocusStatusReader: FocusStatusReading {
    public init() {}

    public func isFocused() async -> Bool? {
        let center = INFocusStatusCenter.default
        guard center.authorizationStatus == .authorized else { return nil }
        return center.focusStatus.isFocused
    }

    /// Ask once; the system remembers the answer.
    public static func requestAuthorization() async -> Bool {
        await withCheckedContinuation { continuation in
            INFocusStatusCenter.default.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }
}
