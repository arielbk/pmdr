import XCTest
@testable import PmdrMenubarCore

/// Records every CLI call; `status()` returns whatever was last set.
actor RecordingCommands: PmdrCommanding {
    enum Call: Equatable {
        case start(String?), pause, resume, stop, setProject(String?)
    }

    private(set) var calls: [Call] = []
    var nextStatus: Status = .idle()
    var projects: [ProjectRecord] = []
    var configValue: PmdrConfig = .defaults

    func set(status: Status) { nextStatus = status }
    func set(projects: [ProjectRecord]) { self.projects = projects }
    func set(config: PmdrConfig) { configValue = config }

    func status() async throws -> Status { nextStatus }
    func start(project: String?, forceUnassigned: Bool) async throws { calls.append(.start(project)) }
    func pause() async throws { calls.append(.pause) }
    func resume() async throws { calls.append(.resume) }
    func stop() async throws { calls.append(.stop) }
    func setProject(_ name: String?) async throws { calls.append(.setProject(name)) }
    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord] { projects }
    func config() async throws -> PmdrConfig { configValue }
    func note(_ text: String) async throws {}
}

private let t0 = Date(timeIntervalSince1970: 1_700_000_000)
private let t0Ms = 1_700_000_000_000

private func active(
    phase: Phase = .focus,
    remainingMs: Int = 600_000,
    today: Int = 2,
    project: String? = "pmdr"
) -> Status.Active {
    .init(
        remainingMs: remainingMs,
        endsAt: t0Ms + remainingMs,
        durationMs: 1_500_000,
        startedAt: t0Ms - 900_000,
        phase: phase,
        completedFocusBlocks: 1,
        todayFocusBlocks: today,
        project: project
    )
}

private func project(_ name: String, archived: Bool = false) -> ProjectRecord {
    ProjectRecord(name: name, archived: archived, createdAt: "2026-01-01T00:00:00Z")
}

@MainActor
final class FloatingTimerStateTests: XCTestCase {
    private var commands: RecordingCommands!
    private var lastProjectOnDisk: String?

    override func setUp() async throws {
        commands = RecordingCommands()
        lastProjectOnDisk = nil
    }

    private func makeState(
        status: Status = .idle(),
        projects: [ProjectRecord] = [],
        config: PmdrConfig = .defaults
    ) async throws -> FloatingTimerState {
        await commands.set(status: status)
        await commands.set(projects: projects)
        await commands.set(config: config)
        let model = AppModel(
            commands: commands,
            now: { t0 },
            scheduleTick: { _, _ in {} },
            lastProjectReader: { [unowned self] in self.lastProjectOnDisk }
        )
        try await model.refresh()
        return FloatingTimerState(model: model)
    }

    // MARK: Presentation

    func test_idle_shows_muted_preview_and_last_project() async throws {
        lastProjectOnDisk = "Writing"
        let state = try await makeState(config: PmdrConfig(focusMinutes: 50))

        XCTAssertEqual(state.phaseLabel, "IDLE")
        XCTAssertEqual(state.time, "50:00")
        XCTAssertEqual(state.projectName, "Writing")
        XCTAssertEqual(state.tint, .muted)
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(state.primaryAction, .start)
        XCTAssertFalse(state.canStop)
    }

    func test_idle_without_project_says_so() async throws {
        let state = try await makeState()
        XCTAssertEqual(state.projectName, "No project")
        XCTAssertFalse(state.hasProject)
    }

    func test_running_focus_shows_countdown_and_active_project() async throws {
        let state = try await makeState(status: .running(active(project: "Deep Work")))

        XCTAssertEqual(state.phaseLabel, "FOCUS")
        XCTAssertEqual(state.time, "10:00")
        XCTAssertEqual(state.projectName, "Deep Work")
        XCTAssertEqual(state.tint, .focus)
        XCTAssertFalse(state.isMuted)
        XCTAssertEqual(state.primaryAction, .pause)
        XCTAssertTrue(state.canStop)
    }

    func test_running_break_offers_skip_in_break_tint() async throws {
        let state = try await makeState(status: .running(active(phase: .break)))
        XCTAssertEqual(state.phaseLabel, "BREAK")
        XCTAssertEqual(state.tint, .break)
        XCTAssertEqual(state.primaryAction, .skip)
    }

    func test_paused_is_muted_and_offers_resume() async throws {
        let state = try await makeState(status: .paused(active(remainingMs: 61_000)))
        XCTAssertEqual(state.phaseLabel, "FOCUS · PAUSED")
        XCTAssertEqual(state.time, "1:01")
        XCTAssertTrue(state.isMuted)
        XCTAssertEqual(state.primaryAction, .resume)
        XCTAssertTrue(state.canStop)
    }

    // MARK: Dots

    func test_dots_follow_daily_goal_and_long_break_cadence() async throws {
        let state = try await makeState(
            status: .running(active(today: 3)),
            config: PmdrConfig(longBreakEvery: 2, dailyGoal: 6)
        )
        XCTAssertEqual(state.dots.map(\.isFilled), [true, true, true, false, false, false])
        XCTAssertEqual(state.dots.map(\.startsGroup), [false, false, true, false, true, false])
        XCTAssertEqual(state.dotsAccessibilityLabel, "3 of 6 focus blocks today")
    }

    func test_dots_show_todays_blocks_while_idle() async throws {
        let state = try await makeState(status: .idle(todayFocusBlocks: 2), config: PmdrConfig(dailyGoal: 4))
        XCTAssertEqual(state.dots.map(\.isFilled), [true, true, false, false])
        XCTAssertEqual(state.dots.map(\.startsGroup), [false, false, false, false])
    }

    func test_dots_cap_completions_at_goal() async throws {
        let state = try await makeState(status: .running(active(today: 12)))
        XCTAssertEqual(state.dots.count, 8)
        XCTAssertTrue(state.dots.allSatisfy(\.isFilled))
    }

    // MARK: Hover

    func test_controls_show_on_hover_or_while_adding_a_project() async throws {
        let state = try await makeState()
        XCTAssertFalse(state.showsControls)

        state.isHovered = true
        XCTAssertTrue(state.showsControls)

        state.beginAddingProject()
        state.isHovered = false
        XCTAssertTrue(state.showsControls, "the field must not vanish when the pointer leaves")

        state.cancelAddingProject()
        XCTAssertFalse(state.showsControls)
    }

    func test_reset_clears_hover_and_new_project_field() async throws {
        let state = try await makeState()
        state.isHovered = true
        state.beginAddingProject()
        state.newProjectName = "half-typed"

        state.reset()

        XCTAssertFalse(state.isHovered)
        XCTAssertFalse(state.isAddingProject)
        XCTAssertEqual(state.newProjectName, "")
    }

    // MARK: Countdown animation key

    func test_discontinuity_ignores_the_tick_but_changes_on_jumps() async throws {
        let state = try await makeState(status: .running(active(remainingMs: 600_000)))
        let running = state.discontinuity

        await commands.set(status: .running(active(remainingMs: 599_000)))
        try await state.model.refresh()
        XCTAssertEqual(state.discontinuity, running)

        await commands.set(status: .paused(active(remainingMs: 599_000)))
        try await state.model.refresh()
        XCTAssertNotEqual(state.discontinuity, running)

        await commands.set(status: .running(active(phase: .break)))
        try await state.model.refresh()
        XCTAssertNotEqual(state.discontinuity, running)
    }

    // MARK: Intents

    func test_primary_starts_last_project_when_idle() async throws {
        lastProjectOnDisk = "Writing"
        let state = try await makeState()
        state.performPrimary()
        await state.model.pendingMutations?.value
        let calls = await commands.calls
        XCTAssertEqual(calls, [.start("Writing")])
    }

    func test_primary_pauses_running_focus_and_resumes_paused() async throws {
        let state = try await makeState(status: .running(active()))
        state.performPrimary()
        await state.model.pendingMutations?.value

        await commands.set(status: .paused(active()))
        try await state.model.refresh()
        state.performPrimary()
        await state.model.pendingMutations?.value

        let calls = await commands.calls
        XCTAssertEqual(calls, [.pause, .resume])
    }

    func test_stop_is_a_no_op_when_idle() async throws {
        let state = try await makeState()
        state.stop()
        await state.model.pendingMutations?.value
        let calls = await commands.calls
        XCTAssertEqual(calls, [])
    }

    func test_stop_stops_an_active_block() async throws {
        let state = try await makeState(status: .running(active()))
        state.stop()
        await state.model.pendingMutations?.value
        let calls = await commands.calls
        XCTAssertEqual(calls, [.stop])
    }

    func test_projects_hide_archived_and_mark_selection() async throws {
        let state = try await makeState(
            status: .running(active(project: "B")),
            projects: [project("A"), project("old", archived: true), project("B")]
        )
        XCTAssertEqual(state.projects, ["A", "B"])
        XCTAssertEqual(state.selectedProject, "B")
    }

    func test_idle_selection_is_the_project_start_would_use() async throws {
        lastProjectOnDisk = "A"
        let state = try await makeState(projects: [project("A")])
        XCTAssertEqual(state.selectedProject, "A")
    }

    func test_choose_selects_when_idle_and_switches_when_active() async throws {
        let state = try await makeState()
        state.choose("A")
        XCTAssertEqual(state.selectedProject, "A")
        await state.model.pendingMutations?.value

        await commands.set(status: .running(active(project: "A")))
        try await state.model.refresh()
        state.choose("B")
        await state.model.pendingMutations?.value
        state.choose(nil)
        await state.model.pendingMutations?.value

        let calls = await commands.calls
        XCTAssertEqual(calls, [.setProject("A"), .setProject("B"), .setProject(nil)])
    }

    func test_new_project_selects_when_idle_and_closes_the_field() async throws {
        let state = try await makeState()
        state.beginAddingProject()
        XCTAssertEqual(state.commitTitle, "Add")
        state.newProjectName = "  Fresh  "
        XCTAssertTrue(state.canCommitNewProject)

        state.commitNewProject()
        await state.model.pendingMutations?.value

        let calls = await commands.calls
        XCTAssertEqual(calls, [.setProject("Fresh")])
        XCTAssertFalse(state.isAddingProject)
        XCTAssertEqual(state.newProjectName, "")
    }

    func test_new_project_switches_when_active() async throws {
        let state = try await makeState(status: .running(active()))
        state.beginAddingProject()
        XCTAssertEqual(state.commitTitle, "Switch")
        state.newProjectName = "Fresh"

        state.commitNewProject()
        await state.model.pendingMutations?.value

        let calls = await commands.calls
        XCTAssertEqual(calls, [.setProject("Fresh")])
    }

    func test_blank_new_project_keeps_the_field_open() async throws {
        let state = try await makeState()
        state.beginAddingProject()
        state.newProjectName = "   "
        XCTAssertFalse(state.canCommitNewProject)

        state.commitNewProject()
        await state.model.pendingMutations?.value

        let calls = await commands.calls
        XCTAssertEqual(calls, [])
        XCTAssertTrue(state.isAddingProject)
    }
}
