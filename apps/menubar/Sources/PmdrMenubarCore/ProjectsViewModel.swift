import Foundation
import Observation

/// The slice of the `pmdr` CLI the Manage projects window drives.
public protocol ProjectManaging: Sendable {
    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord]
    func addProject(_ name: String) async throws
    func renameProject(_ oldName: String, to newName: String) async throws
    func archiveProject(_ name: String) async throws
    func unarchiveProject(_ name: String) async throws
    func setProjectColor(_ name: String, to color: String?) async throws
}

extension PmdrClient: ProjectManaging {}

/// UI-free state for the Manage projects window.
///
/// Every mutation goes through the CLI, then re-lists projects; the fresh list
/// is handed to `onProjectsChanged` (production: `AppModel.replaceProjects`)
/// so the popover and floating timer pick up edits immediately. Rename and
/// archive apply optimistically so the row doesn't flicker back while the CLI
/// runs; a failure surfaces in `errorMessage` and the refresh restores truth.
@MainActor
@Observable
public final class ProjectsViewModel {
    public static let maxNameLength = 100

    /// Every project the CLI knows, archived included, in CLI order.
    public private(set) var projects: [ProjectRecord] = []
    public var showArchived = true
    public private(set) var hasLoaded = false
    public private(set) var isLoading = false
    /// Inline error banner text; nil when there's nothing to report.
    public private(set) var errorMessage: String?
    /// Projects with a CLI mutation in flight (their row controls disable).
    public private(set) var busyProjects: Set<String> = []

    /// The project whose name is being edited inline, if any.
    public private(set) var renamingProject: String?
    public var renameDraft = ""

    /// The project shown in the detail pane (Projects v2).
    public private(set) var selectedProjectName: String?

    public var newProjectName = ""
    public private(set) var isAdding = false

    /// This calendar month's focus per project name, for the detail pane's
    /// "Xh this month" line. Empty until loaded (or when no loader is given).
    public private(set) var monthFocusMs: [String: Int] = [:]

    @ObservationIgnored private let client: ProjectManaging
    @ObservationIgnored private let onProjectsChanged: @MainActor ([ProjectRecord]) -> Void
    @ObservationIgnored private let loadLog: InsightsViewModel.LogLoader?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var refreshGeneration: UInt64 = 0

    /// - Parameter loadLog: `pmdr log --json` for a range (production:
    ///   `PmdrClient.log(from:to:)`); nil skips the month totals.
    public init(
        client: ProjectManaging,
        loadLog: InsightsViewModel.LogLoader? = nil,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        onProjectsChanged: @escaping @MainActor ([ProjectRecord]) -> Void = { _ in }
    ) {
        self.client = client
        self.loadLog = loadLog
        self.now = now
        self.calendar = calendar
        self.onProjectsChanged = onProjectsChanged
    }

    // MARK: - Derived

    public var visibleProjects: [ProjectRecord] {
        showArchived ? projects : projects.filter { !$0.archived }
    }

    public var archivedCount: Int { projects.filter(\.archived).count }

    /// Sidebar "Active" section, in CLI order.
    public var activeProjects: [ProjectRecord] { projects.filter { !$0.archived } }
    /// Sidebar "Archived" section, in CLI order.
    public var archivedProjects: [ProjectRecord] { projects.filter(\.archived) }

    public var selectedProject: ProjectRecord? {
        projects.first { $0.name == selectedProjectName }
    }

    /// What the detail pane's name field shows for `project`: the draft while
    /// it's being edited, otherwise the stored name.
    public func nameDraft(for project: String) -> String {
        renamingProject == project ? renameDraft : project
    }

    /// Placeholder shown instead of the list; nil when rows are visible.
    public var emptyMessage: String? {
        guard hasLoaded, visibleProjects.isEmpty else { return nil }
        if projects.isEmpty { return "No projects yet. Add one below." }
        return "All projects are archived."
    }

    /// Why the add field's current text can't be added; nil when it can (or
    /// when it's blank, which just disables the button without nagging).
    public var addValidationMessage: String? {
        validationMessage(for: newProjectName, excluding: nil)
    }

    public var canAdd: Bool {
        !isAdding && !trimmed(newProjectName).isEmpty && addValidationMessage == nil
    }

    public func isBusy(_ project: String) -> Bool { busyProjects.contains(project) }

    public func archiveActionTitle(for project: ProjectRecord) -> String {
        project.archived ? "Unarchive" : "Archive"
    }

    public func monthHours(for project: String) -> Double {
        Double(monthFocusMs[project] ?? 0) / 3_600_000
    }

    /// "4h this month", "31h 15m this month".
    public func monthSummary(for project: String) -> String {
        "\(InsightsViewModel.duration(monthFocusMs[project] ?? 0)) this month"
    }

    // MARK: - Loading

    public func refresh() async {
        refreshGeneration &+= 1
        let generation = refreshGeneration
        isLoading = true
        do {
            let fetched = try await client.listProjects(includeArchived: true)
            guard generation == refreshGeneration else { return }
            projects = fetched
            if selectedProject == nil { selectDefault() }
            hasLoaded = true
            isLoading = false
            onProjectsChanged(fetched)
            await refreshMonthFocus(generation: generation)
        } catch {
            guard generation == refreshGeneration else { return }
            isLoading = false
            hasLoaded = true
            errorMessage = "Couldn’t load projects: \(ClientFailure(error).message)"
        }
    }

    /// Best effort: a failure leaves the previous totals and shows no banner,
    /// since the line is secondary to managing projects.
    private func refreshMonthFocus(generation: UInt64) async {
        guard let loadLog else { return }
        let today = now()
        guard let monthStart = calendar.dateInterval(of: .month, for: today)?.start else { return }
        let formatter = WeeklyInsights.dayFormatter(calendar)
        let range = InsightsDateRange(from: formatter.string(from: monthStart), to: formatter.string(from: today))
        guard let log = try? await loadLog(range), generation == refreshGeneration else { return }
        var totals: [String: Int] = [:]
        for group in log.days.flatMap(\.groups) {
            totals[group.project, default: 0] += group.totalMs
        }
        monthFocusMs = totals
    }

    public func dismissError() {
        errorMessage = nil
    }

    // MARK: - Rename

    public func beginRename(_ project: String) {
        guard !isBusy(project) else { return }
        renamingProject = project
        renameDraft = project
    }

    /// Escape: drop the draft, keep the old name.
    public func cancelRename() {
        renamingProject = nil
        renameDraft = ""
    }

    /// Return (or focus leaving the field). Blank or unchanged names just end
    /// editing; a name that collides with another project shows an error and
    /// keeps the old name.
    public func commitRename() async {
        guard let original = renamingProject else { return }
        let draft = renameDraft
        cancelRename()
        await rename(original, to: draft)
    }

    // MARK: - Selection (sidebar + detail pane)

    /// Shows `name` in the detail pane, its name field ready to edit. A rename
    /// still pending on the previous project is committed first.
    public func select(_ name: String?) async {
        let pending = renamingProject.map { ($0, renameDraft) }
        selectedProjectName = name
        if let name { beginRename(name) } else { cancelRename() }
        if let (original, draft) = pending, original != name {
            await rename(original, to: draft)
        }
    }

    /// Return in the detail pane's name field: renames the selected project
    /// and keeps it selected under its new name (or its old one on failure).
    public func commitSelectedName() async {
        await commitRename()
        if let name = selectedProjectName { beginRename(name) }
    }

    private func selectDefault() {
        let name = activeProjects.first?.name ?? projects.first?.name
        selectedProjectName = name
        if let name { beginRename(name) } else { cancelRename() }
    }

    private func rename(_ original: String, to draft: String) async {
        let newName = trimmed(draft)
        guard !newName.isEmpty, newName != original else { return }
        if let message = validationMessage(for: newName, excluding: original) {
            errorMessage = message
            return
        }
        errorMessage = nil
        let wasSelected = selectedProjectName == original
        replaceLocally(original) { ProjectRecord(name: newName, archived: $0.archived, createdAt: $0.createdAt, color: $0.color) }
        if wasSelected { selectedProjectName = newName }
        await mutate(newName) { try await $0.renameProject(original, to: newName) }
        // The refresh may have fallen back to the default selection while
        // the new name was missing; settle on whichever name now exists.
        if wasSelected {
            if projects.contains(where: { $0.name == newName }) {
                selectedProjectName = newName
            } else if projects.contains(where: { $0.name == original }) {
                selectedProjectName = original
            }
        }
    }

    // MARK: - Archive

    public func toggleArchived(_ project: ProjectRecord) async {
        guard !isBusy(project.name) else { return }
        errorMessage = nil
        let archive = !project.archived
        replaceLocally(project.name) { ProjectRecord(name: $0.name, archived: archive, createdAt: $0.createdAt, color: $0.color) }
        await mutate(project.name) { client in
            if archive {
                try await client.archiveProject(project.name)
            } else {
                try await client.unarchiveProject(project.name)
            }
        }
    }

    // MARK: - Colour

    /// Picks a swatch; nil clears the stored colour (the project then draws in
    /// its fallback colour). Applies optimistically like rename/archive.
    public func setColor(_ color: ProjectColorID?, for project: String) async {
        guard !isBusy(project) else { return }
        guard let current = projects.first(where: { $0.name == project }) else { return }
        guard current.color != color?.rawValue else { return }
        errorMessage = nil
        replaceLocally(project) {
            ProjectRecord(name: $0.name, archived: $0.archived, createdAt: $0.createdAt, color: color?.rawValue)
        }
        await mutate(project) { try await $0.setProjectColor(project, to: color?.rawValue) }
    }

    // MARK: - Add

    /// Creates the project only — it doesn't start or switch the timer.
    public func addProject() async {
        guard canAdd else { return }
        let name = trimmed(newProjectName)
        errorMessage = nil
        isAdding = true
        defer { isAdding = false }

        var added = false
        do {
            try await client.addProject(name)
            newProjectName = ""
            added = true
        } catch {
            errorMessage = ClientFailure(error).message
        }
        await refresh()
        if added, projects.contains(where: { $0.name == name }) { await select(name) }
    }

    // MARK: - Helpers

    private func mutate(_ busyName: String, _ body: (ProjectManaging) async throws -> Void) async {
        busyProjects.insert(busyName)
        do {
            try await body(client)
        } catch {
            errorMessage = ClientFailure(error).message
        }
        busyProjects.remove(busyName)
        await refresh()
    }

    private func replaceLocally(_ name: String, _ transform: (ProjectRecord) -> ProjectRecord) {
        guard let index = projects.firstIndex(where: { $0.name == name }) else { return }
        projects[index] = transform(projects[index])
    }

    /// Mirrors the CLI's rules (case-insensitive uniqueness, reserved
    /// sentinel, length) so the user sees the reason before a round-trip.
    private func validationMessage(for raw: String, excluding original: String?) -> String? {
        let name = trimmed(raw)
        guard !name.isEmpty else { return nil }
        if name.lowercased() == "(unassigned)" {
            return "“(unassigned)” is reserved."
        }
        if name.count > Self.maxNameLength {
            return "Names can be at most \(Self.maxNameLength) characters."
        }
        let collision = projects.first {
            $0.name != original && $0.name.lowercased() == name.lowercased()
        }
        if let collision {
            return collision.archived
                ? "“\(collision.name)” already exists (archived)."
                : "“\(collision.name)” already exists."
        }
        return nil
    }

    private func trimmed(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
