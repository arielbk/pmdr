import XCTest
@testable import PmdrMenubarCore

// MARK: - Test doubles

/// One-shot latch: `wait()` suspends until `open()` is called.
private actor Gate {
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        if isOpen { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters.removeAll()
    }
}

/// Scripted `PmdrCommanding`. Every call is recorded in order; `status()`
/// returns `nextStatus` unless a one-off is queued, and any call can be held
/// behind a gate to simulate a slow CLI.
private actor StubCommands: PmdrCommanding {
    enum Call: Equatable {
        case status
        case start(project: String?, forceUnassigned: Bool)
        case pause, resume, stop
        case setProject(String?)
        case listProjects
        case config
        case note(String)
    }

    private(set) var calls: [Call] = []
    var nextStatus: Status = .idle()
    var queuedStatuses: [Status] = []
    var projects: [ProjectRecord] = []
    var configValue: PmdrConfig = .defaults
    var statusGates: [Gate] = []
    var mutationGate: Gate?
    var mutationError: Error?
    var statusError: Error?

    func set(status: Status) { nextStatus = status }
    func queue(status: Status) { queuedStatuses.append(status) }
    func set(projects: [ProjectRecord]) { self.projects = projects }
    func set(config: PmdrConfig) { configValue = config }
    func holdNextStatus(_ gate: Gate) { statusGates.append(gate) }
    func holdMutations(_ gate: Gate?) { mutationGate = gate }
    func failMutations(_ error: Error?) { mutationError = error }
    func failStatus(_ error: Error?) { statusError = error }
    func count(_ call: Call) -> Int { calls.filter { $0 == call }.count }

    func status() async throws -> Status {
        calls.append(.status)
        let result = queuedStatuses.isEmpty ? nextStatus : queuedStatuses.removeFirst()
        if !statusGates.isEmpty {
            let gate = statusGates.removeFirst()
            await gate.wait()
        }
        if let statusError { throw statusError }
        return result
    }

    func start(project: String?, forceUnassigned: Bool) async throws {
        try await mutate(.start(project: project, forceUnassigned: forceUnassigned))
    }
    func pause() async throws { try await mutate(.pause) }
    func resume() async throws { try await mutate(.resume) }
    func stop() async throws { try await mutate(.stop) }
    func setProject(_ name: String?) async throws { try await mutate(.setProject(name)) }

    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord] {
        calls.append(.listProjects)
        return includeArchived ? projects : projects.filter { !$0.archived }
    }

    func config() async throws -> PmdrConfig {
        calls.append(.config)
        return configValue
    }

    func note(_ text: String) async throws { try await mutate(.note(text)) }

    private func mutate(_ call: Call) async throws {
        calls.append(call)
        if let mutationGate { await mutationGate.wait() }
        if let mutationError { throw mutationError }
    }
}

private struct StubAuthorizer: NotificationAuthorizing {
    let granted: Bool
    func requestAuthorization() async throws -> Bool { granted }
}

private final class TickHarness {
    var pending: (() -> Void)?
    var delays: [TimeInterval] = []

    lazy var schedule: CountdownTickScheduler.Schedule = { [unowned self] delay, action in
        self.delays.append(delay)
        self.pending = action
        return { [weak self] in self?.pending = nil }
    }

    func fire() {
        let action = pending
        pending = nil
        action?()
    }
}

// MARK: - Fixtures

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
private let t0Ms = 1_700_000_000_000

private func active(
    phase: Phase = .focus,
    remainingMs: Int = 600_000,
    endsAt: Int? = t0Ms + 600_000,
    durationMs: Int = 1_500_000,
    today: Int = 2,
    project: String? = "pmdr",
    projectColor: String? = nil
) -> Status.Active {
    .init(
        remainingMs: remainingMs,
        endsAt: endsAt,
        durationMs: durationMs,
        startedAt: t0Ms - 900_000,
        phase: phase,
        completedFocusBlocks: 1,
        todayFocusBlocks: today,
        project: project,
        projectColor: projectColor
    )
}

private func project(_ name: String, archived: Bool = false, color: String? = nil) -> ProjectRecord {
    ProjectRecord(name: name, archived: archived, createdAt: "2026-01-01T00:00:00Z", color: color)
}

@MainActor
final class AppModelTests: XCTestCase {
    private var commands: StubCommands!
    private var ticks: TickHarness!
    private var clock: Date = t0
    private var lastProjectOnDisk: String?

    override func setUp() async throws {
        commands = StubCommands()
        ticks = TickHarness()
        clock = t0
        lastProjectOnDisk = nil
    }

    private func makeModel(autoStart: Bool = false) -> AppModel {
        AppModel(
            commands: commands,
            now: { [unowned self] in self.clock },
            autoStartBreaks: { autoStart },
            scheduleTick: ticks.schedule,
            lastProjectReader: { [unowned self] in self.lastProjectOnDisk }
        )
    }

    func test_dialProgressInterpolatesWithoutChangingTitle() async {
        let model = makeModel()
        await commands.set(status: .running(active(remainingMs: 60_000, endsAt: t0Ms + 60_000, durationMs: 60_000)))
        await model.poll()
        clock = t0.addingTimeInterval(0.5)
        XCTAssertEqual(model.continuousProgress, 0.5 / 60, accuracy: 0.00001)
        XCTAssertEqual(model.title, "1:00")
        await commands.set(status: .paused(active(remainingMs: 30_000, endsAt: nil, durationMs: 60_000)))
        await model.poll()
        clock = t0.addingTimeInterval(3)
        XCTAssertEqual(model.continuousProgress, 0.5)
    }

    private var readyBreak: Status {
        .paused(.init(remainingMs: 300_000, durationMs: 300_000, startedAt: t0Ms,
                      phase: .break, completedFocusBlocks: 1))
    }

    func test_autoStartOnlyResumesAnObservedFreshTransitionOnce() async {
        let model = makeModel(autoStart: true)
        await commands.set(status: .running(active(endsAt: t0Ms)))
        await model.poll()
        await commands.set(status: readyBreak)
        await model.poll()
        await model.pendingMutations?.value
        await model.poll()
        let resumes = await commands.count(.resume)
        XCTAssertEqual(resumes, 1)
    }

    func test_pendingBreakWaitsByDefault() async {
        let model = makeModel()
        await commands.set(status: .running(active(endsAt: t0Ms)))
        await model.poll()
        await commands.set(status: readyBreak)
        await model.poll()
        XCTAssertTrue(model.isBreakReady)
        XCTAssertNil(model.pendingMutations)
    }

    func test_autoStartDoesNotResumeOnLaunchOrAfterSleep() async {
        let model = makeModel(autoStart: true)
        await commands.set(status: readyBreak)
        await model.poll()
        XCTAssertNil(model.pendingMutations)
        await commands.set(status: .running(active(endsAt: t0Ms)))
        await model.poll()
        clock = t0.addingTimeInterval(120)
        await commands.set(status: readyBreak)
        await model.poll()
        XCTAssertTrue(model.isBreakReady)
        XCTAssertNil(model.pendingMutations)
    }

    // MARK: Initial state

    func test_starts_idle_with_defaults_and_empty_title() {
        let model = makeModel()
        XCTAssertEqual(model.status, .idle())
        XCTAssertEqual(model.config, .defaults)
        XCTAssertEqual(model.title, "")
        XCTAssertNil(model.lastError)
        XCTAssertEqual(model.notificationAuthorization, .granted)
    }

    // MARK: Refresh / poll

    func test_refresh_applies_status_projects_config_and_last_project() async throws {
        let model = makeModel()
        await commands.set(status: .running(active()))
        await commands.set(projects: [project("pmdr"), project("old", archived: true)])
        await commands.set(config: PmdrConfig(focusMinutes: 50, dailyGoal: 6))
        lastProjectOnDisk = "pmdr"

        try await model.refresh()

        XCTAssertEqual(model.status, .running(active()))
        XCTAssertEqual(model.projects.map(\.name), ["pmdr", "old"])
        XCTAssertEqual(model.visibleProjects.map(\.name), ["pmdr"])
        XCTAssertEqual(model.config.focusMinutes, 50)
        XCTAssertEqual(model.lastUsedProject, "pmdr")
        XCTAssertEqual(model.title, "10:00")
    }

    func test_project_colours_come_from_the_project_list() async throws {
        let model = makeModel()
        await commands.set(projects: [project("pmdr", color: "sage"), project("blog")])
        await commands.set(status: .running(active(project: "pmdr")))

        try await model.refresh()

        XCTAssertEqual(model.colorID(for: "pmdr"), .sage)
        XCTAssertEqual(model.colorID(for: "PMDR"), .sage)
        XCTAssertEqual(model.colorID(for: "blog"), ProjectColorID.resolved(stored: nil, projectName: "blog"))
        XCTAssertEqual(model.currentProjectColor, .sage)
        XCTAssertEqual(model.displayProjectColor, .sage)
    }

    func test_archived_projects_keep_their_colour_but_stay_out_of_pickers() async throws {
        let model = makeModel()
        await commands.set(projects: [
            project("pmdr"),
            ProjectRecord(name: "thesis", archived: true, createdAt: "2026-01-01", color: "rose"),
        ])

        try await model.refresh()

        XCTAssertEqual(model.visibleProjects.map(\.name), ["pmdr"])
        XCTAssertEqual(model.colorID(for: "thesis"), .rose, "Insights still draws archived projects")
    }

    func test_current_project_colour_prefers_the_status_payload() async throws {
        let model = makeModel()
        await commands.set(projects: [project("pmdr", color: "sage")])
        await commands.set(status: .running(active(project: "pmdr", projectColor: "teal")))

        try await model.refresh()

        XCTAssertEqual(model.currentProjectColor, .teal)
    }

    func test_no_project_means_no_colour() async throws {
        let model = makeModel()
        await commands.set(status: .running(active(project: nil)))

        try await model.refresh()

        XCTAssertNil(model.currentProjectColor)
        XCTAssertNil(model.displayProjectColor)
    }

    func test_replaceProjects_updates_colours() {
        let model = makeModel()
        model.replaceProjects([project("pmdr", color: "clay")])
        XCTAssertEqual(model.colorID(for: "pmdr"), .clay)
    }

    func test_poll_applies_status_without_touching_projects_or_config() async {
        let model = makeModel()
        await commands.set(status: .paused(active()))

        await model.poll()

        XCTAssertEqual(model.status, .paused(active()))
        let calls = await commands.calls
        XCTAssertEqual(calls, [.status])
    }

    func test_poll_failure_surfaces_error_and_keeps_last_status() async {
        let model = makeModel()
        await commands.set(status: .running(active()))
        await model.poll()
        await commands.failStatus(PmdrClientError.binaryNotFound)

        await model.poll()

        XCTAssertEqual(model.status, .running(active()))
        XCTAssertEqual(model.lastError?.isBinaryMissing, true)
    }

    func test_successful_poll_clears_a_previous_error() async {
        let model = makeModel()
        await commands.failStatus(PmdrClientError.nonZeroExit(code: 1, stderr: "nope\n"))
        await model.poll()
        XCTAssertEqual(model.lastError?.message, "nope")

        await commands.failStatus(nil)
        await model.poll()

        XCTAssertNil(model.lastError)
    }

    func test_stale_poll_is_discarded_when_an_optimistic_update_lands_mid_flight() async {
        let model = makeModel()
        await commands.set(status: .running(active()))
        try? await model.refresh()

        // A poll starts, but the CLI is slow to answer.
        let gate = Gate()
        await commands.holdNextStatus(gate)
        let poll = Task { await model.poll() }
        while await commands.count(.status) < 2 { await Task.yield() }

        // Meanwhile the user pauses: optimistic paused + CLI pause + refresh.
        let cliPaused = Status.paused(active(remainingMs: 599_000, endsAt: nil))
        await commands.set(status: cliPaused)
        await model.pause().value
        XCTAssertEqual(model.status, cliPaused)

        // The slow poll finally returns the pre-pause world; it must not win.
        await gate.open()
        await poll.value
        XCTAssertEqual(model.status, cliPaused)
    }

    // MARK: Intents — optimistic + CLI

    func test_start_applies_optimistic_running_block_then_reconciles_with_cli() async {
        let model = makeModel()
        await commands.set(config: PmdrConfig(focusMinutes: 30))
        try? await model.refresh()
        let gate = Gate()
        await commands.holdMutations(gate)

        let task = model.start(project: "pmdr")

        guard case .running(let optimistic) = model.status else {
            return XCTFail("expected optimistic running, got \(model.status)")
        }
        XCTAssertEqual(optimistic.durationMs, 30 * 60_000)
        XCTAssertEqual(optimistic.endsAt, t0Ms + 30 * 60_000)
        XCTAssertEqual(optimistic.project, "pmdr")
        XCTAssertEqual(model.title, "30:00")

        let cli = Status.running(active(project: "pmdr"))
        await commands.set(status: cli)
        await gate.open()
        await task.value

        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.start(project: "pmdr", forceUnassigned: false)))
        XCTAssertEqual(model.status, cli)
    }

    func test_focus_mode_follows_start_and_stop() async {
        let runner = RecordingShortcutRunner()
        let focusMode = FocusModeController(
            runner: runner,
            focusStatus: StubFocusStatus(focused: false),
            shortcuts: { FocusModeShortcuts(on: "On", off: "Off") }
        )
        let model = AppModel(
            commands: commands,
            focusMode: focusMode,
            now: { [unowned self] in self.clock },
            scheduleTick: ticks.schedule,
            lastProjectReader: { nil }
        )

        await commands.set(status: .running(active()))
        await model.start(project: nil).value
        await focusMode.update(for: model.status).value
        XCTAssertEqual(runner.runs, ["On"])

        await commands.set(status: .idle())
        await model.poll()
        await focusMode.update(for: model.status).value
        XCTAssertEqual(runner.runs, ["On", "Off"])
    }

    func test_start_without_project_forces_unassigned() async {
        let model = makeModel()
        await model.start(project: nil).value
        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.start(project: nil, forceUnassigned: true)))
    }

    func test_pause_freezes_remaining_time_from_the_clock() async {
        let model = makeModel()
        await commands.set(status: .running(active(endsAt: t0Ms + 90_000)))
        try? await model.refresh()
        clock = t0.addingTimeInterval(30)
        await commands.holdMutations(Gate())

        model.pause()

        guard case .paused(let paused) = model.status else {
            return XCTFail("expected optimistic paused, got \(model.status)")
        }
        XCTAssertEqual(paused.remainingMs, 60_000)
        XCTAssertEqual(model.title, "1:00")
    }

    func test_resume_restarts_countdown_from_now() async {
        let model = makeModel()
        await commands.set(status: .paused(active(remainingMs: 120_000, endsAt: nil)))
        try? await model.refresh()
        await commands.holdMutations(Gate())

        model.resume()

        guard case .running(let running) = model.status else {
            return XCTFail("expected optimistic running, got \(model.status)")
        }
        XCTAssertEqual(running.endsAt, t0Ms + 120_000)
    }

    func test_stop_goes_idle_and_keeps_today_count() async {
        let model = makeModel()
        await commands.set(status: .running(active(today: 3)))
        try? await model.refresh()
        await commands.holdMutations(Gate())

        model.stop()

        XCTAssertEqual(model.status, .idle(todayFocusBlocks: 3))
    }

    func test_skip_ends_a_running_break_via_pause() async {
        let model = makeModel()
        await commands.set(status: .running(active(phase: .break, today: 4)))
        try? await model.refresh()

        await commands.set(status: .idle(todayFocusBlocks: 4))
        await model.skip().value

        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.pause))
        XCTAssertEqual(model.status, .idle(todayFocusBlocks: 4))
    }

    func test_skip_is_a_no_op_outside_a_running_break() async {
        let model = makeModel()
        await commands.set(status: .running(active(phase: .focus)))
        try? await model.refresh()

        await model.skip().value

        let calls = await commands.calls
        XCTAssertFalse(calls.contains(.pause))
    }

    func test_set_project_has_no_optimistic_status_but_refreshes() async {
        let model = makeModel()
        await commands.set(status: .running(active(project: "a")))
        try? await model.refresh()

        await commands.set(status: .running(active(project: "b")))
        await model.setProject("b").value

        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.setProject("b")))
        XCTAssertEqual(model.currentProject, "b")
    }

    func test_mutations_run_serially_in_call_order() async {
        let model = makeModel()
        await commands.set(status: .running(active()))
        try? await model.refresh()
        let gate = Gate()
        await commands.holdMutations(gate)

        model.pause()
        let second = model.stop()
        while await commands.count(.pause) < 1 { await Task.yield() }
        for _ in 0..<20 { await Task.yield() }
        let stopBeforeRelease = await commands.count(.stop)
        XCTAssertEqual(stopBeforeRelease, 0, "stop must wait for pause to finish")

        await gate.open()
        await second.value

        let mutations = await commands.calls.filter { $0 == .pause || $0 == .stop }
        XCTAssertEqual(mutations, [.pause, .stop])
    }

    func test_failed_mutation_reconciles_with_cli_and_surfaces_error() async {
        let model = makeModel()
        await commands.set(status: .running(active()))
        try? await model.refresh()
        await commands.failMutations(PmdrClientError.nonZeroExit(code: 1, stderr: "already paused"))

        await model.pause().value

        XCTAssertEqual(model.status, .running(active()), "optimistic pause rolled back")
        XCTAssertEqual(model.lastError?.message, "already paused")
        XCTAssertEqual(model.lastError?.isBinaryMissing, false)
    }

    func test_clear_error_dismisses_it() async {
        let model = makeModel()
        await commands.failStatus(PmdrClientError.binaryNotFound)
        await model.poll()
        model.clearError()
        XCTAssertNil(model.lastError)
    }

    // MARK: Primary toggle (timer hotkey)

    func test_toggle_primary_when_idle_without_last_project_does_nothing() async {
        let model = makeModel()
        XCTAssertFalse(model.togglePrimary())
        let calls = await commands.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func test_toggle_primary_when_idle_starts_the_last_project_read_fresh() async {
        let model = makeModel()
        lastProjectOnDisk = "pmdr"
        XCTAssertTrue(model.togglePrimary())
        await model.pendingMutations?.value
        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.start(project: "pmdr", forceUnassigned: false)))
    }

    func test_toggle_primary_pauses_running_and_resumes_paused() async {
        let model = makeModel()
        await commands.set(status: .running(active()))
        try? await model.refresh()
        XCTAssertTrue(model.togglePrimary())
        await model.pendingMutations?.value

        await commands.set(status: .paused(active(endsAt: nil)))
        try? await model.refresh()
        XCTAssertTrue(model.togglePrimary())
        await model.pendingMutations?.value

        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.pause))
        XCTAssertTrue(calls.contains(.resume))
    }

    // MARK: Projects

    func test_add_project_selects_it_without_starting_when_idle() async {
        let model = makeModel()
        let task = model.addProject("  New thing ")
        XCTAssertEqual(model.displayProject, "New thing")
        await task?.value
        let calls = await commands.calls
        XCTAssertEqual(calls.first, .setProject("New thing"))
        XCTAssertFalse(calls.contains { if case .start = $0 { return true } else { return false } })
    }

    func test_set_project_when_idle_selects_the_next_start_without_starting() async {
        let model = makeModel()
        model.setProject("pmdr")
        XCTAssertEqual(model.displayProject, "pmdr")
        XCTAssertTrue(model.isIdle)
        await model.pendingMutations?.value
        let calls = await commands.calls
        XCTAssertFalse(calls.contains { if case .start = $0 { return true } else { return false } })
    }

    func test_add_project_switches_to_it_when_active() async {
        let model = makeModel()
        await commands.set(status: .running(active()))
        try? await model.refresh()
        await model.addProject("New thing")?.value
        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.setProject("New thing")))
    }

    func test_add_project_ignores_blank_names() async {
        let model = makeModel()
        XCTAssertNil(model.addProject("   "))
        let calls = await commands.calls
        XCTAssertTrue(calls.isEmpty)
    }

    func test_replace_projects_reresolves_last_used_project() async throws {
        let model = makeModel()
        lastProjectOnDisk = "pmdr"
        await commands.set(projects: [project("pmdr")])
        try await model.refresh()
        XCTAssertEqual(model.lastUsedProject, "pmdr")

        model.replaceProjects([project("pmdr", archived: true)])

        XCTAssertNil(model.lastUsedProject)
    }

    // MARK: Last-used project resolution

    func test_last_project_resolution_trims_and_rejects_unassigned_empty_and_archived() {
        let projects = [project("live"), project("gone", archived: true)]
        XCTAssertEqual(AppModel.resolveLastUsedProject(" live \n", projects: projects), "live")
        XCTAssertEqual(AppModel.resolveLastUsedProject("unknown", projects: projects), "unknown")
        XCTAssertNil(AppModel.resolveLastUsedProject("(unassigned)", projects: projects))
        XCTAssertNil(AppModel.resolveLastUsedProject("   ", projects: projects))
        XCTAssertNil(AppModel.resolveLastUsedProject(nil, projects: projects))
        XCTAssertNil(AppModel.resolveLastUsedProject("gone", projects: projects))
    }

    func test_last_project_file_reader_reads_the_cli_state_file() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: home) }
        let reader = AppModel.lastProjectFileReader(home: home.path)
        XCTAssertNil(reader())

        let dir = home.appendingPathComponent(".local/state/pmdr")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(#"{"name":"pmdr"}"#.utf8).write(to: dir.appendingPathComponent("last-project.json"))

        XCTAssertEqual(reader(), "pmdr")
    }

    // MARK: Countdown tick

    func test_tick_advances_now_and_title_each_second() async throws {
        let model = makeModel()
        await commands.set(status: .running(active(endsAt: t0Ms + 10_000)))
        try await model.refresh()
        XCTAssertEqual(model.title, "0:10")
        XCTAssertNotNil(ticks.pending, "a tick is scheduled while running")

        clock = t0.addingTimeInterval(1)
        ticks.fire()

        XCTAssertEqual(model.now, clock)
        XCTAssertEqual(model.title, "0:09")
    }

    func test_no_tick_is_scheduled_while_paused() async throws {
        let model = makeModel()
        await commands.set(status: .paused(active(endsAt: nil)))
        try await model.refresh()
        XCTAssertNil(ticks.pending)
    }

    // MARK: Popover cadence

    func test_opening_the_popover_speeds_up_polling_and_refreshes() async {
        let model = makeModel()
        await model.setPopoverOpen(true)
        var cadence = await model.pollCadence
        XCTAssertEqual(cadence, StatusPoller.openCadence)
        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.listProjects))

        await model.setPopoverOpen(false)
        cadence = await model.pollCadence
        XCTAssertEqual(cadence, StatusPoller.closedCadence)
    }

    // MARK: Polling loop

    func test_polling_loop_polls_repeatedly_until_shutdown() async {
        let slept = SleepRecorder()
        let model = AppModel(
            commands: commands,
            now: { t0 },
            scheduleTick: ticks.schedule,
            sleep: { await slept.record($0) },
            lastProjectReader: { nil }
        )
        model.startPolling()
        while await commands.count(.status) < 3 { await Task.yield() }
        model.shutdown()

        let cadences = await slept.cadences
        XCTAssertTrue(cadences.allSatisfy { $0 == StatusPoller.closedCadence })
    }

    // MARK: Notes

    func test_write_note_forwards_to_cli_and_surfaces_failure() async {
        let model = makeModel()
        await model.writeNote("hello").value
        var calls = await commands.calls
        XCTAssertTrue(calls.contains(.note("hello")))

        await commands.failMutations(PmdrClientError.binaryNotFound)
        await model.writeNote("again").value
        calls = await commands.calls
        XCTAssertEqual(model.lastError?.isBinaryMissing, true)
    }

    // MARK: Notifications

    func test_notification_authorization_is_recorded() async {
        let model = makeModel()
        await model.requestNotificationAuthorization(StubAuthorizer(granted: false))
        XCTAssertEqual(model.notificationAuthorization, .denied)
    }

    // MARK: Derived presentation

    func test_presentation_while_idle() async throws {
        let model = makeModel()
        await commands.set(status: .idle(todayFocusBlocks: 3))
        await commands.set(config: PmdrConfig(focusMinutes: 45, dailyGoal: 6))
        try await model.refresh()

        XCTAssertEqual(model.phaseLabel, "Idle")
        XCTAssertEqual(model.phaseTint, .muted)
        XCTAssertEqual(model.primaryAction, .start)
        XCTAssertFalse(model.canStop)
        XCTAssertEqual(model.todayFocusBlocks, 3)
        XCTAssertEqual(model.todayLabel, "3 / 6 today")
        XCTAssertEqual(model.displayTime, "45:00")
        XCTAssertEqual(model.progress, 0)
    }

    func test_presentation_while_running_focus() async throws {
        let model = makeModel()
        await commands.set(status: .running(active(endsAt: t0Ms + 375_000, durationMs: 1_500_000)))
        try await model.refresh()

        XCTAssertEqual(model.phaseLabel, "Focus")
        XCTAssertEqual(model.phaseTint, .focus)
        XCTAssertEqual(model.primaryAction, .pause)
        XCTAssertTrue(model.canStop)
        XCTAssertEqual(model.displayTime, "6:15")
        XCTAssertEqual(model.progress, 0.75, accuracy: 0.0001)
        XCTAssertEqual(model.currentProject, "pmdr")
    }

    func test_presentation_while_on_a_break_offers_skip() async throws {
        let model = makeModel()
        await commands.set(status: .running(active(phase: .break)))
        try await model.refresh()

        XCTAssertEqual(model.phaseLabel, "Break")
        XCTAssertEqual(model.phaseTint, .break)
        XCTAssertEqual(model.primaryAction, .skip)
    }

    func test_presentation_while_paused_is_muted() async throws {
        let model = makeModel()
        await commands.set(status: .paused(active(remainingMs: 300_000, endsAt: nil, durationMs: 1_200_000)))
        try await model.refresh()

        XCTAssertEqual(model.phaseLabel, "Focus · paused")
        XCTAssertEqual(model.phaseTint, .muted)
        XCTAssertEqual(model.primaryAction, .resume)
        XCTAssertEqual(model.progress, 0.75, accuracy: 0.0001)
        XCTAssertTrue(model.iconStyle.isDimmed)
    }

    func test_primary_action_labels_and_symbols() {
        XCTAssertEqual(AppModel.PrimaryAction.start.title, "Start focus")
        XCTAssertEqual(AppModel.PrimaryAction.pause.systemImage, "pause.fill")
        XCTAssertEqual(AppModel.PrimaryAction.resume.title, "Resume")
        XCTAssertEqual(AppModel.PrimaryAction.skip.title, "Skip break")
    }

    func test_perform_primary_dispatches_the_matching_intent() async throws {
        let model = makeModel()
        await commands.set(status: .running(active(phase: .break)))
        try await model.refresh()

        await model.performPrimary().value

        let calls = await commands.calls
        XCTAssertTrue(calls.contains(.pause))
    }
}

private actor SleepRecorder {
    private(set) var cadences: [TimeInterval] = []
    func record(_ cadence: TimeInterval) async {
        cadences.append(cadence)
        await Task.yield()
    }
}
