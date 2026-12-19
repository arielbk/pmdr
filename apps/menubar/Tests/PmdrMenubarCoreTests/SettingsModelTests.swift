import Carbon
import XCTest
@testable import PmdrMenubarCore

// MARK: - Test doubles

private struct WriteFailure: Error {}

/// Records `pmdr config set` calls; can fail chosen keys.
private final class RecordingWriter: ConfigWriting, @unchecked Sendable {
    private(set) var writes: [ConfigChangeRecord] = []
    var failingKeys: Set<String> = []

    func setConfigValue(key: String, value: String) async throws {
        writes.append(ConfigChangeRecord(key: key, value: value))
        if failingKeys.contains(key) {
            throw PmdrClientError.nonZeroExit(code: 1, stderr: "invalid value for \(key)\n")
        }
    }
}

private struct ConfigChangeRecord: Equatable {
    let key: String
    let value: String
}

private final class LoginCommands: LoginItemCommanding, @unchecked Sendable {
    var state = false
    var failWrites = false
    private(set) var writes: [Bool] = []

    func loginItemEnabled() async throws -> Bool { state }

    func setLoginItemEnabled(_ enabled: Bool) async throws {
        writes.append(enabled)
        if failWrites { throw PmdrClientError.nonZeroExit(code: 1, stderr: "launchctl said no\n") }
        state = enabled
    }
}

/// Manual debounce clock: each `sleep` suspends until `fire()` or until its
/// own task is cancelled.
private final class ManualSleeper: @unchecked Sendable {
    private let lock = NSLock()
    private var waiters: [UUID: CheckedContinuation<Void, Error>] = [:]
    private var _requested: [TimeInterval] = []

    var requested: [TimeInterval] { lock.withLock { _requested } }

    var sleep: @Sendable (TimeInterval) async throws -> Void {
        { [self] seconds in
            let id = UUID()
            lock.withLock { _requested.append(seconds) }
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { continuation in
                    let cancelled = lock.withLock { () -> Bool in
                        if Task.isCancelled { return true }
                        waiters[id] = continuation
                        return false
                    }
                    if cancelled { continuation.resume(throwing: CancellationError()) }
                }
            } onCancel: {
                lock.withLock { waiters.removeValue(forKey: id) }?
                    .resume(throwing: CancellationError())
            }
        }
    }

    /// Ends every pending sleep normally.
    func fire() {
        let pending = lock.withLock { () -> [CheckedContinuation<Void, Error>] in
            defer { waiters.removeAll() }
            return Array(waiters.values)
        }
        pending.forEach { $0.resume() }
    }
}

private let shortcutA = HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: UInt32(cmdKey | optionKey), keyLabel: "A")

// MARK: - Values

final class SettingsValuesTests: XCTestCase {
    func test_number_edits_reject_non_digits_as_a_whole() {
        for field in SettingsNumber.allCases {
            for invalid in ["a", "3a", "1.5", "1,5", "1 2", "+2", "-2", "7 min", "2\n",
                            "1e2", "🙂", String(repeating: "9", count: 100)] {
                XCTAssertEqual(field.editingText(invalid, replacing: "4"), "4")
                XCTAssertEqual(field.editingText(invalid, replacing: ""), "")
            }
        }
    }

    func test_number_edits_allow_temporary_clear_and_clamp_typed_or_pasted_values() {
        for field in SettingsNumber.allCases {
            XCTAssertEqual(field.editingText("", replacing: "4"), "")
            XCTAssertEqual(field.editingText("12", replacing: ""), "12")
            XCTAssertEqual(field.editingText("007", replacing: "4"), "7")
            XCTAssertEqual(field.editingText("0", replacing: "4"), String(field.range.lowerBound))
            XCTAssertEqual(field.editingText("999", replacing: "4"), String(field.range.upperBound))
        }
    }

    func test_numeric_writes_are_clamped_to_each_fields_range() {
        var values = SettingsValues(config: .defaults)
        values[.focusMinutes] = 0
        values[.shortBreakMinutes] = 500
        values[.dailyGoal] = -3
        XCTAssertEqual(values[.focusMinutes], 1)
        XCTAssertEqual(values[.shortBreakMinutes], 60)
        XCTAssertEqual(values[.dailyGoal], 1)
    }

    func test_changes_list_only_keys_that_differ_in_window_order() {
        let baseline = SettingsValues(config: .defaults)
        var values = baseline
        values[.breakEnd] = "Ping"
        values[.focusMinutes] = 50
        XCTAssertEqual(values.changes(from: baseline).map(\.key), ["focusMinutes", "breakEndSound"])
        XCTAssertEqual(values.changes(from: baseline).map(\.value), ["50", "Ping"])
        XCTAssertEqual(baseline.changes(from: baseline), [])
    }

    func test_round_trips_through_pmdr_config() {
        let config = PmdrConfig(focusMinutes: 40, shortBreakMinutes: 7, longBreakMinutes: 20,
                                longBreakEvery: 3, dailyGoal: 6, focusEndSound: "Hero", breakEndSound: "Tink")
        XCTAssertEqual(SettingsValues(config: config).config, config)
    }

    func test_sound_options_include_a_custom_sound_from_the_cli() {
        var values = SettingsValues(config: .defaults)
        XCTAssertEqual(values.soundOptions(for: .focusEnd), SettingsSound.builtInNames)
        values[.focusEnd] = "MyChime"
        XCTAssertEqual(values.soundOptions(for: .focusEnd).last, "MyChime")
        XCTAssertEqual(values.soundOptions(for: .breakEnd), SettingsSound.builtInNames)
    }
}

// MARK: - Model

@MainActor
final class SettingsModelTests: XCTestCase {
    private var writer: RecordingWriter!
    private var login: LoginCommands!
    private var sleeper: ManualSleeper!
    private var previewed: [String] = []
    private var committedConfigs: [PmdrConfig] = []
    private var appliedShortcuts: [HotkeySettings] = []
    private var registrationSucceeds = true
    private var recordingChanges: [Bool] = []

    override func setUp() {
        super.setUp()
        writer = RecordingWriter()
        login = LoginCommands()
        sleeper = ManualSleeper()
        previewed = []
        committedConfigs = []
        appliedShortcuts = []
        registrationSucceeds = true
        recordingChanges = []
    }

    private func makeModel(loginItem: LoginItemToggle? = nil) -> SettingsModel {
        let model = SettingsModel(
            writer: writer,
            loginItem: loginItem ?? LoginItemToggle(commands: login),
            debounce: 0.5,
            sleep: sleeper.sleep,
            previewSound: { [unowned self] in previewed.append($0) },
            onConfigCommitted: { [unowned self] in committedConfigs.append($0) },
            applyShortcuts: { [unowned self] in
                appliedShortcuts.append($0)
                return registrationSucceeds
            },
            onRecordingChanged: { [unowned self] in recordingChanges.append($0) }
        )
        model.load(config: .defaults, launchAtLogin: false, shortcuts: .defaults)
        return model
    }

    /// Lets queued main-actor tasks (debounce timers) start and suspend.
    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }

    // MARK: Numbers + debounce

    func test_set_clamps_out_of_range_values() {
        let model = makeModel()
        model.set(.focusMinutes, to: 999)
        XCTAssertEqual(model.values[.focusMinutes], 240)
        model.set(.longBreakEvery, to: 0)
        XCTAssertEqual(model.values[.longBreakEvery], 1)
    }

    func test_rapid_stepper_changes_write_once_with_the_final_value() async {
        let model = makeModel()
        model.set(.focusMinutes, to: 26)
        await settle()
        model.set(.focusMinutes, to: 27)
        await settle()
        model.set(.focusMinutes, to: 28)
        await settle()
        XCTAssertEqual(writer.writes, [], "nothing written before the debounce elapses")

        sleeper.fire()
        await settle()
        await model.pendingWrites?.value

        XCTAssertEqual(writer.writes, [ConfigChangeRecord(key: "focusMinutes", value: "28")])
        XCTAssertEqual(sleeper.requested.last, 0.5)
        XCTAssertEqual(model.committed[.focusMinutes], 28)
        XCTAssertEqual(committedConfigs.last?.focusMinutes, 28)
    }

    func test_only_changed_keys_are_written() async {
        let model = makeModel()
        model.set(.dailyGoal, to: 10)
        model.set(.shortBreakMinutes, to: 5) // unchanged from default
        await model.flush().value
        XCTAssertEqual(writer.writes, [ConfigChangeRecord(key: "dailyGoal", value: "10")])
    }

    func test_setting_the_current_value_writes_nothing() async {
        let model = makeModel()
        model.set(.focusMinutes, to: 25)
        await model.flush().value
        XCTAssertEqual(writer.writes, [])
        XCTAssertEqual(committedConfigs, [])
    }

    func test_flush_writes_a_debounced_change_immediately() async {
        let model = makeModel()
        model.set(.longBreakMinutes, to: 30)
        await model.flush().value
        XCTAssertEqual(writer.writes, [ConfigChangeRecord(key: "longBreakMinutes", value: "30")])
        // The cancelled debounce must not write again.
        sleeper.fire()
        await settle()
        await model.pendingWrites?.value
        XCTAssertEqual(writer.writes.count, 1)
    }

    func test_load_drops_a_pending_debounced_change() async {
        let model = makeModel()
        model.set(.focusMinutes, to: 30)
        await settle()
        model.load(config: .defaults, launchAtLogin: false, shortcuts: .defaults)
        sleeper.fire()
        await settle()
        await model.pendingWrites?.value
        XCTAssertEqual(writer.writes, [])
        XCTAssertEqual(model.values[.focusMinutes], 25)
    }

    // MARK: Failure

    func test_failed_write_shows_an_error_and_reverts_to_the_last_accepted_value() async {
        let model = makeModel()
        writer.failingKeys = ["focusMinutes"]
        model.set(.focusMinutes, to: 50)
        model.set(.dailyGoal, to: 12)
        await model.flush().value

        XCTAssertEqual(model.values[.focusMinutes], 25, "control snaps back to what the CLI has")
        XCTAssertEqual(model.values[.dailyGoal], 12, "other keys still apply")
        XCTAssertEqual(model.errorMessage, "Couldn't save Focus: invalid value for focusMinutes")
        XCTAssertEqual(committedConfigs.last?.dailyGoal, 12)
        XCTAssertEqual(committedConfigs.last?.focusMinutes, 25)
    }

    func test_next_successful_write_clears_the_error() async {
        let model = makeModel()
        writer.failingKeys = ["focusMinutes"]
        model.set(.focusMinutes, to: 50)
        await model.flush().value
        XCTAssertNotNil(model.errorMessage)

        writer.failingKeys = []
        model.set(.dailyGoal, to: 3)
        await model.flush().value
        XCTAssertNil(model.errorMessage)
    }

    func test_a_newer_value_typed_during_a_failing_write_is_not_reverted() async {
        let model = makeModel()
        writer.failingKeys = ["focusMinutes"]
        model.set(.focusMinutes, to: 50)
        let write = model.flush()
        model.set(.focusMinutes, to: 45) // before the write task runs
        await write.value
        // The batch wrote 45 (it reads values when it runs) and failed; the
        // control returns to the accepted value.
        XCTAssertEqual(writer.writes.map(\.value), ["45"])
        XCTAssertEqual(model.values[.focusMinutes], 25)
    }

    // MARK: Sounds

    func test_choosing_a_sound_previews_it_and_writes_immediately() async {
        let model = makeModel()
        model.chooseSound("Hero", for: .focusEnd)
        XCTAssertEqual(previewed, ["Hero"])
        await model.pendingWrites?.value
        XCTAssertEqual(writer.writes, [ConfigChangeRecord(key: "focusEndSound", value: "Hero")])
        XCTAssertEqual(sleeper.requested, [], "pickers don't debounce")
    }

    func test_previewing_a_sound_plays_the_current_choice_without_writing() async {
        let model = makeModel()
        model.load(config: PmdrConfig(breakEndSound: "Submarine"), launchAtLogin: false, shortcuts: .defaults)
        model.previewSound(for: .breakEnd)
        XCTAssertEqual(previewed, ["Submarine"])
        await model.pendingWrites?.value
        XCTAssertEqual(writer.writes, [])
    }

    func test_load_and_restore_defaults_never_preview_sounds() async {
        let model = makeModel()
        model.load(config: PmdrConfig(focusEndSound: "Hero"), launchAtLogin: false, shortcuts: .defaults)
        model.restoreDefaults()
        await model.pendingWrites?.value
        XCTAssertEqual(previewed, [])
    }

    // MARK: Launch at login

    func test_launch_at_login_writes_through_the_cli() async {
        let model = makeModel()
        model.setLaunchAtLogin(true)
        XCTAssertTrue(model.launchAtLogin)
        await model.pendingWrites?.value
        XCTAssertEqual(login.writes, [true])
        XCTAssertTrue(model.launchAtLogin)
    }

    func test_failed_launch_at_login_reverts_the_switch_and_shows_the_error() async {
        let model = makeModel()
        login.failWrites = true
        model.setLaunchAtLogin(true)
        await model.pendingWrites?.value
        XCTAssertFalse(model.launchAtLogin)
        XCTAssertEqual(model.errorMessage, "Couldn't change Launch at login: launchctl said no")
    }

    // MARK: Shortcuts

    func test_recording_a_unique_shortcut_registers_it() {
        let model = makeModel()
        model.record(shortcutA, for: .timer)
        XCTAssertEqual(model.shortcuts.timer, shortcutA)
        XCTAssertEqual(appliedShortcuts.last?.timer, shortcutA)
        XCTAssertNil(model.shortcutConflict)
    }

    func test_recording_a_duplicate_shortcut_warns_and_is_not_applied() {
        let model = makeModel()
        let duplicate = HotkeyShortcut(
            keyCode: HotkeySettings.defaults.captureNote.keyCode,
            modifiers: HotkeySettings.defaults.captureNote.modifiers,
            keyLabel: "n" // different label, same combination
        )
        model.record(duplicate, for: .timer)
        XCTAssertEqual(model.shortcuts, .defaults)
        XCTAssertEqual(appliedShortcuts, [])
        XCTAssertEqual(model.shortcutConflict?.takenBy, .captureNote)
        XCTAssertEqual(model.shortcutConflict?.message, "⌃⌥⌘n is already used by Capture note.")
    }

    func test_re_recording_a_slots_own_shortcut_is_not_a_conflict() {
        let model = makeModel()
        model.record(HotkeySettings.defaults.timer, for: .timer)
        XCTAssertNil(model.shortcutConflict)
        XCTAssertEqual(appliedShortcuts, [], "unchanged shortcut isn't re-registered")
    }

    func test_conflict_clears_when_a_new_recording_starts() {
        let model = makeModel()
        model.record(HotkeySettings.defaults.floatingTimer, for: .timer)
        XCTAssertNotNil(model.shortcutConflict)
        model.setRecordingShortcut(true)
        XCTAssertNil(model.shortcutConflict)
    }

    func test_failed_registration_keeps_the_previous_shortcut_and_shows_an_error() {
        registrationSucceeds = false
        let model = makeModel()
        model.record(shortcutA, for: .timer)
        XCTAssertEqual(model.shortcuts, .defaults)
        XCTAssertNotNil(model.errorMessage)
    }

    func test_recording_state_is_forwarded_once_per_change() {
        let model = makeModel()
        model.setRecordingShortcut(true)
        model.setRecordingShortcut(true)
        model.setRecordingShortcut(false)
        XCTAssertEqual(recordingChanges, [true, false])
    }

    // MARK: Restore defaults

    func test_restore_defaults_applies_live_and_keeps_launch_at_login() async {
        let custom = PmdrConfig(focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 15,
                                longBreakEvery: 4, dailyGoal: 8, focusEndSound: "Hero", breakEndSound: "Submarine")
        login.state = true
        let toggle = LoginItemToggle(commands: login)
        await toggle.refresh()
        let model = makeModel(loginItem: toggle)
        var shortcuts = HotkeySettings.defaults
        shortcuts.timer = shortcutA
        model.load(config: custom, launchAtLogin: true, shortcuts: shortcuts)
        XCTAssertFalse(model.isAtDefaults)

        model.restoreDefaults()
        await model.pendingWrites?.value

        XCTAssertEqual(writer.writes.map(\.key), ["focusMinutes", "shortBreakMinutes", "focusEndSound"])
        XCTAssertEqual(model.values, SettingsValues(config: .defaults))
        XCTAssertEqual(appliedShortcuts.last, .defaults)
        XCTAssertEqual(login.writes, [], "restore leaves launch at login alone")
        XCTAssertTrue(model.launchAtLogin)
        XCTAssertTrue(model.isAtDefaults, "launch at login isn't a default-able preference")
        XCTAssertEqual(sleeper.requested, [], "restore doesn't wait on the debounce")
    }
}

// MARK: - AppModel config sync

private actor ConfigStub: PmdrCommanding {
    func status() async throws -> Status { .idle() }
    func start(project: String?, forceUnassigned: Bool) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async throws {}
    func setProject(_ name: String?) async throws {}
    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord] { [] }
    func config() async throws -> PmdrConfig { .defaults }
    func note(_ text: String) async throws {}
}

@MainActor
final class AppModelApplyConfigTests: XCTestCase {
    func test_apply_config_updates_the_shared_config() {
        let model = AppModel(commands: ConfigStub(), scheduleTick: { _, _ in {} }, lastProjectReader: { nil })
        model.applyConfig(PmdrConfig(focusMinutes: 50, dailyGoal: 3))
        XCTAssertEqual(model.config.focusMinutes, 50)
        XCTAssertEqual(model.displayTime, "50:00")
        XCTAssertEqual(model.todayLabel, "0 / 3 today")
    }
}
