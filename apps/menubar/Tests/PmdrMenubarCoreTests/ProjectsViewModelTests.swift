import XCTest
@testable import PmdrMenubarCore

@MainActor
final class ProjectsViewModelTests: XCTestCase {
    func test_refresh_listsArchivedToo_andPublishesToTheAppModel() async {
        let client = StubProjects([project("Alpha"), project("Old", archived: true)])
        var published: [[ProjectRecord]] = []
        let model = ProjectsViewModel(client: client) { published.append($0) }

        await model.refresh()

        XCTAssertEqual(model.visibleProjects.map(\.name), ["Alpha", "Old"])
        XCTAssertEqual(published.last?.map(\.name), ["Alpha", "Old"])
        let calls = await client.calls
        XCTAssertEqual(calls, [.list(includeArchived: true)])
    }

    func test_hidingArchived_filtersLocally() async {
        let client = StubProjects([project("Alpha"), project("Old", archived: true)])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.showArchived = false

        XCTAssertEqual(model.visibleProjects.map(\.name), ["Alpha"])
        XCTAssertEqual(model.archivedCount, 1)
    }

    func test_emptyMessages() async {
        let model = ProjectsViewModel(client: StubProjects([]))
        XCTAssertNil(model.emptyMessage, "no placeholder before the first load")

        await model.refresh()
        XCTAssertEqual(model.emptyMessage, "No projects yet. Add one below.")

        let archivedOnly = ProjectsViewModel(client: StubProjects([project("Old", archived: true)]))
        await archivedOnly.refresh()
        archivedOnly.showArchived = false
        XCTAssertEqual(archivedOnly.emptyMessage, "All projects are archived.")
    }

    func test_commitRename_callsCLIWithTrimmedName_andRefreshes() async {
        let client = StubProjects([project("Alpha")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.beginRename("Alpha")
        XCTAssertEqual(model.renamingProject, "Alpha")
        XCTAssertEqual(model.renameDraft, "Alpha")
        model.renameDraft = "  Beta  "
        await model.commitRename()

        XCTAssertNil(model.renamingProject)
        XCTAssertEqual(model.projects.map(\.name), ["Beta"])
        let calls = await client.calls
        XCTAssertEqual(calls, [
            .list(includeArchived: true),
            .rename("Alpha", "Beta"),
            .list(includeArchived: true),
        ])
    }

    func test_cancelRename_revertsWithoutCallingCLI() async {
        let client = StubProjects([project("Alpha")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.beginRename("Alpha")
        model.renameDraft = "Something else"
        model.cancelRename()
        // Focus leaving the field after Escape must not commit the draft.
        await model.commitRename()

        XCTAssertNil(model.renamingProject)
        XCTAssertEqual(model.projects.map(\.name), ["Alpha"])
        let calls = await client.calls
        XCTAssertEqual(calls, [.list(includeArchived: true)])
    }

    func test_commitRename_blankOrUnchanged_isANoOp() async {
        let client = StubProjects([project("Alpha")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.beginRename("Alpha")
        model.renameDraft = "   "
        await model.commitRename()
        model.beginRename("Alpha")
        model.renameDraft = "Alpha "
        await model.commitRename()

        let calls = await client.calls
        XCTAssertEqual(calls, [.list(includeArchived: true)])
        XCTAssertNil(model.errorMessage)
    }

    func test_commitRename_toAnExistingName_showsErrorWithoutCallingCLI() async {
        let client = StubProjects([project("Alpha"), project("Beta", archived: true)])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.beginRename("Alpha")
        model.renameDraft = "beta"
        await model.commitRename()

        XCTAssertEqual(model.errorMessage, "“Beta” already exists (archived).")
        XCTAssertEqual(model.projects.map(\.name), ["Alpha", "Beta"])
        let calls = await client.calls
        XCTAssertEqual(calls, [.list(includeArchived: true)])
    }

    func test_commitRename_caseOnlyChange_isAllowed() async {
        let client = StubProjects([project("alpha")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.beginRename("alpha")
        model.renameDraft = "Alpha"
        await model.commitRename()

        XCTAssertNil(model.errorMessage)
        let calls = await client.calls
        XCTAssertTrue(calls.contains(.rename("alpha", "Alpha")))
    }

    func test_renameFailure_surfacesCLIErrorAndRestoresFromRefresh() async {
        let client = StubProjects([project("Alpha")])
        await client.fail(.nonZeroExit(code: 1, stderr: "Project \"Alpha\" not found\n"))
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.beginRename("Alpha")
        model.renameDraft = "Beta"
        await model.commitRename()

        XCTAssertEqual(model.errorMessage, "Project \"Alpha\" not found")
        XCTAssertEqual(model.projects.map(\.name), ["Alpha"])
        model.dismissError()
        XCTAssertNil(model.errorMessage)
    }

    func test_toggleArchived_archivesAndUnarchives() async {
        let client = StubProjects([project("Alpha"), project("Old", archived: true)])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        XCTAssertEqual(model.archiveActionTitle(for: model.projects[0]), "Archive")
        XCTAssertEqual(model.archiveActionTitle(for: model.projects[1]), "Unarchive")
        await model.toggleArchived(model.projects[0])
        await model.toggleArchived(model.projects[1])

        XCTAssertEqual(model.projects.map(\.archived), [true, false])
        let calls = await client.calls
        XCTAssertEqual(calls.filter { $0 != .list(includeArchived: true) }, [.archive("Alpha"), .unarchive("Old")])
    }

    func test_toggleArchived_marksRowBusyAndOptimisticWhileInFlight() async {
        let client = StubProjects([project("Alpha")])
        let gate = ProjectsGate()
        await client.hold(gate)
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        let task = Task { await model.toggleArchived(model.projects[0]) }
        while !model.isBusy("Alpha") { await Task.yield() }

        XCTAssertTrue(model.projects[0].archived, "applied before the CLI returns")
        await model.toggleArchived(model.projects[0]) // ignored while busy
        await gate.open()
        await task.value

        XCTAssertFalse(model.isBusy("Alpha"))
        let calls = await client.calls
        XCTAssertEqual(calls.filter { $0 == .archive("Alpha") || $0 == .unarchive("Alpha") }, [.archive("Alpha")])
    }

    func test_setColor_appliesOptimistically_callsCLI_andRefreshes() async {
        let client = StubProjects([project("Alpha")])
        let gate = ProjectsGate()
        await client.hold(gate)
        var published: [[ProjectRecord]] = []
        let model = ProjectsViewModel(client: client) { published.append($0) }
        await model.refresh()

        let task = Task { await model.setColor(.sage, for: "Alpha") }
        while !model.isBusy("Alpha") { await Task.yield() }
        XCTAssertEqual(model.projects[0].color, "sage", "applied before the CLI returns")
        await gate.open()
        await task.value

        XCTAssertEqual(model.projects[0].color, "sage")
        XCTAssertEqual(published.last?.first?.color, "sage")
        let calls = await client.calls
        XCTAssertEqual(calls, [.list(includeArchived: true), .color("Alpha", "sage"), .list(includeArchived: true)])
    }

    func test_setColor_nil_clears() async {
        let client = StubProjects([project("Alpha", color: "rose")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        await model.setColor(nil, for: "Alpha")

        XCTAssertNil(model.projects[0].color)
        let calls = await client.calls
        XCTAssertTrue(calls.contains(.color("Alpha", nil)))
    }

    func test_setColor_failure_surfacesError_andRestoresTruth() async {
        let client = StubProjects([project("Alpha", color: "rose")])
        await client.fail(.nonZeroExit(code: 1, stderr: "nope"))
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        await model.setColor(.teal, for: "Alpha")

        XCTAssertEqual(model.errorMessage, "nope")
        XCTAssertEqual(model.projects[0].color, "rose")
        XCTAssertFalse(model.isBusy("Alpha"))
    }

    func test_rename_and_archive_keep_the_colour_optimistically() async {
        let client = StubProjects([project("Alpha", color: "violet")])
        let gate = ProjectsGate()
        await client.hold(gate)
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        let task = Task { await model.toggleArchived(model.projects[0]) }
        while !model.isBusy("Alpha") { await Task.yield() }
        XCTAssertEqual(model.projects[0].color, "violet")
        await gate.open()
        await task.value
    }

    func test_refresh_loadsThisMonthsFocusPerProject() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 12)))
        let ranges = MonthRanges()
        let model = ProjectsViewModel(
            client: StubProjects([project("Alpha"), project("Beta")]),
            loadLog: { range in
                await ranges.record(range)
                return LogResult(
                    from: range.from,
                    to: range.to,
                    days: [
                        LogDay(date: "2026-08-03", groups: [LogGroup(project: "Alpha", pomodoros: 4, totalMs: 5_400_000)], total: LogTotal(pomodoros: 4, totalMs: 5_400_000)),
                        LogDay(date: "2026-08-04", groups: [LogGroup(project: "Alpha", pomodoros: 4, totalMs: 9_000_000)], total: LogTotal(pomodoros: 4, totalMs: 9_000_000)),
                    ],
                    total: LogTotal(pomodoros: 8, totalMs: 14_400_000)
                )
            },
            now: { now },
            calendar: calendar
        )

        await model.refresh()

        let requested = await ranges.ranges
        XCTAssertEqual(requested, [InsightsDateRange(from: "2026-08-01", to: "2026-08-12")])
        XCTAssertEqual(model.monthHours(for: "Alpha"), 4)
        XCTAssertEqual(model.monthHours(for: "Beta"), 0)
        XCTAssertEqual(model.monthSummary(for: "Alpha"), "4h this month")
    }

    func test_monthFocusFailure_isQuiet() async {
        let model = ProjectsViewModel(
            client: StubProjects([project("Alpha")]),
            loadLog: { _ in throw PmdrClientError.binaryNotFound }
        )
        await model.refresh()
        XCTAssertNil(model.errorMessage)
        XCTAssertEqual(model.monthHours(for: "Alpha"), 0)
    }

    func test_addProject_createsOnly_clearsField_andRefreshes() async {
        let client = StubProjects([project("Alpha")])
        var published: [[ProjectRecord]] = []
        let model = ProjectsViewModel(client: client) { published.append($0) }
        await model.refresh()

        model.newProjectName = "  Gamma "
        XCTAssertTrue(model.canAdd)
        await model.addProject()

        XCTAssertEqual(model.newProjectName, "")
        XCTAssertEqual(model.projects.map(\.name), ["Alpha", "Gamma"])
        XCTAssertEqual(published.last?.map(\.name), ["Alpha", "Gamma"])
        let calls = await client.calls
        XCTAssertEqual(calls, [.list(includeArchived: true), .add("Gamma"), .list(includeArchived: true)])
    }

    func test_addProject_validation() async {
        let model = ProjectsViewModel(client: StubProjects([project("Alpha")]))
        await model.refresh()

        model.newProjectName = "   "
        XCTAssertFalse(model.canAdd)
        XCTAssertNil(model.addValidationMessage, "blank just disables, no nagging")

        model.newProjectName = "ALPHA"
        XCTAssertFalse(model.canAdd)
        XCTAssertEqual(model.addValidationMessage, "“Alpha” already exists.")

        model.newProjectName = "(Unassigned)"
        XCTAssertEqual(model.addValidationMessage, "“(unassigned)” is reserved.")

        model.newProjectName = String(repeating: "x", count: 101)
        XCTAssertEqual(model.addValidationMessage, "Names can be at most 100 characters.")

        model.newProjectName = "Beta"
        XCTAssertTrue(model.canAdd)
    }

    func test_addProject_failure_keepsTheTypedName() async {
        let client = StubProjects([])
        await client.fail(.nonZeroExit(code: 1, stderr: "boom"))
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.newProjectName = "Gamma"
        await model.addProject()

        XCTAssertEqual(model.newProjectName, "Gamma")
        XCTAssertEqual(model.errorMessage, "boom")
        XCTAssertFalse(model.isAdding)
    }

    // MARK: Selection (Projects v2 sidebar + detail)

    func test_refresh_selectsTheFirstActiveProject_andSplitsSections() async {
        let client = StubProjects([project("Old", archived: true), project("Alpha"), project("Beta")])
        let model = ProjectsViewModel(client: client)

        await model.refresh()

        XCTAssertEqual(model.selectedProjectName, "Alpha")
        XCTAssertEqual(model.selectedProject?.name, "Alpha")
        XCTAssertEqual(model.activeProjects.map(\.name), ["Alpha", "Beta"])
        XCTAssertEqual(model.archivedProjects.map(\.name), ["Old"])
        XCTAssertEqual(model.nameDraft(for: "Alpha"), "Alpha")
    }

    func test_refresh_keepsAnExistingSelection() async {
        let client = StubProjects([project("Alpha"), project("Beta")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        await model.select("Beta")
        await model.refresh()

        XCTAssertEqual(model.selectedProjectName, "Beta")
    }

    func test_select_commitsAPendingRename_ofThePreviousProject() async {
        let client = StubProjects([project("Alpha"), project("Beta")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.renameDraft = "Gamma"
        await model.select("Beta")

        XCTAssertEqual(model.selectedProjectName, "Beta")
        XCTAssertEqual(model.nameDraft(for: "Beta"), "Beta")
        XCTAssertEqual(model.projects.map(\.name), ["Gamma", "Beta"])
        let calls = await client.calls
        XCTAssertTrue(calls.contains(.rename("Alpha", "Gamma")))
    }

    func test_commitSelectedName_followsTheRenamedProject() async {
        let client = StubProjects([project("Alpha"), project("Beta")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.renameDraft = "  Alpha 2 "
        await model.commitSelectedName()

        XCTAssertEqual(model.selectedProjectName, "Alpha 2")
        XCTAssertEqual(model.nameDraft(for: "Alpha 2"), "Alpha 2")
        XCTAssertEqual(model.projects.map(\.name), ["Alpha 2", "Beta"])
    }

    func test_commitSelectedName_failure_keepsTheOriginalSelected() async {
        let client = StubProjects([project("Alpha"), project("Beta")])
        await client.fail(.nonZeroExit(code: 1, stderr: "nope"))
        let model = ProjectsViewModel(client: client)
        await model.refresh()
        await model.select("Beta")

        model.renameDraft = "Gamma"
        await model.commitSelectedName()

        XCTAssertEqual(model.errorMessage, "nope")
        XCTAssertEqual(model.selectedProjectName, "Beta")
        XCTAssertEqual(model.nameDraft(for: "Beta"), "Beta")
    }

    func test_addProject_selectsTheNewProject() async {
        let client = StubProjects([project("Alpha")])
        let model = ProjectsViewModel(client: client)
        await model.refresh()

        model.newProjectName = "Gamma"
        await model.addProject()

        XCTAssertEqual(model.selectedProjectName, "Gamma")
    }

    func test_monthSummary_usesHoursAndMinutes() async throws {
        let model = ProjectsViewModel(
            client: StubProjects([project("pmdr")]),
            loadLog: { range in
                LogResult(
                    from: range.from, to: range.to,
                    days: [LogDay(date: range.from, groups: [LogGroup(project: "pmdr", pomodoros: 75, totalMs: 112_500_000)], total: LogTotal(pomodoros: 75, totalMs: 112_500_000))],
                    total: LogTotal(pomodoros: 75, totalMs: 112_500_000)
                )
            }
        )
        await model.refresh()
        XCTAssertEqual(model.monthSummary(for: "pmdr"), "31h 15m this month")
        XCTAssertEqual(model.monthSummary(for: "other"), "0m this month")
    }

    func test_refreshFailure_surfacesAnError() async {
        let client = StubProjects([])
        await client.failList(.binaryNotFound)
        let model = ProjectsViewModel(client: client)

        await model.refresh()

        XCTAssertEqual(
            model.errorMessage,
            "Couldn’t load projects: pmdr not found. Install the CLI and make sure it is on your login shell PATH."
        )
        XCTAssertFalse(model.isLoading)
    }
}

// MARK: - Test doubles

private func project(_ name: String, archived: Bool = false, color: String? = nil) -> ProjectRecord {
    ProjectRecord(name: name, archived: archived, createdAt: "2026-01-01T00:00:00.000Z", color: color)
}

private actor MonthRanges {
    private(set) var ranges: [InsightsDateRange] = []
    func record(_ range: InsightsDateRange) { ranges.append(range) }
}

private actor ProjectsGate {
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

/// In-memory `ProjectManaging` that applies mutations like the CLI would.
private actor StubProjects: ProjectManaging {
    enum Call: Equatable {
        case list(includeArchived: Bool)
        case add(String)
        case rename(String, String)
        case archive(String)
        case unarchive(String)
        case color(String, String?)
    }

    private(set) var calls: [Call] = []
    private var store: [ProjectRecord]
    private var mutationError: PmdrClientError?
    private var listError: PmdrClientError?
    private var gate: ProjectsGate?

    init(_ projects: [ProjectRecord]) { store = projects }

    func fail(_ error: PmdrClientError) { mutationError = error }
    func failList(_ error: PmdrClientError) { listError = error }
    func hold(_ gate: ProjectsGate) { self.gate = gate }

    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord] {
        calls.append(.list(includeArchived: includeArchived))
        if let listError { throw listError }
        return includeArchived ? store : store.filter { !$0.archived }
    }

    func addProject(_ name: String) async throws {
        calls.append(.add(name))
        try await mutation()
        store.append(project(name))
    }

    func renameProject(_ oldName: String, to newName: String) async throws {
        calls.append(.rename(oldName, newName))
        try await mutation()
        update(oldName) { ProjectRecord(name: newName, archived: $0.archived, createdAt: $0.createdAt, color: $0.color) }
    }

    func archiveProject(_ name: String) async throws {
        calls.append(.archive(name))
        try await mutation()
        update(name) { ProjectRecord(name: $0.name, archived: true, createdAt: $0.createdAt, color: $0.color) }
    }

    func unarchiveProject(_ name: String) async throws {
        calls.append(.unarchive(name))
        try await mutation()
        update(name) { ProjectRecord(name: $0.name, archived: false, createdAt: $0.createdAt, color: $0.color) }
    }

    func setProjectColor(_ name: String, to color: String?) async throws {
        calls.append(.color(name, color))
        try await mutation()
        update(name) { ProjectRecord(name: $0.name, archived: $0.archived, createdAt: $0.createdAt, color: color) }
    }

    private func mutation() async throws {
        if let gate { await gate.wait() }
        if let mutationError { throw mutationError }
    }

    private func update(_ name: String, _ transform: (ProjectRecord) -> ProjectRecord) {
        guard let index = store.firstIndex(where: { $0.name == name }) else { return }
        store[index] = transform(store[index])
    }
}
