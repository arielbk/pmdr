import Foundation
import Observation
import os.log

/// The slice of the `pmdr` CLI the app model drives. `PmdrClient` is the
/// production conformer; tests inject a scripted stub.
public protocol PmdrCommanding: StatusFetching {
    func start(project: String?, forceUnassigned: Bool) async throws
    func pause() async throws
    func resume() async throws
    func stop() async throws
    func setProject(_ name: String?) async throws
    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord]
    func config() async throws -> PmdrConfig
    func note(_ text: String) async throws
}

extension PmdrClient: PmdrCommanding {}

/// Visual phase of the timer, independent of any UI framework. `muted` covers
/// idle and paused — states where nothing is counting down.
public enum PhaseTint: Equatable, Sendable {
    case focus
    case `break`
    case muted
}

/// A CLI failure worth showing to the user.
public struct ClientFailure: Equatable, Sendable {
    public let message: String
    /// `pmdr` could not be found at all — the app is unusable until installed.
    public let isBinaryMissing: Bool

    public init(_ error: Error) {
        switch error {
        case PmdrClientError.binaryNotFound:
            message = "pmdr not found. Install the CLI and make sure it is on your login shell PATH."
            isBinaryMissing = true
        case PmdrClientError.nonZeroExit(_, let stderr):
            let trimmed = stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            message = trimmed.isEmpty ? "pmdr failed." : trimmed
            isBinaryMissing = false
        case PmdrClientError.decodingFailed:
            message = "Couldn't read pmdr's output."
            isBinaryMissing = false
        default:
            message = String(describing: error)
            isBinaryMissing = false
        }
    }
}

/// Where an update started from the popover has got to. There is no "done": the
/// app is replaced and reopened, or the update is no longer available.
public enum UpdateProgress: Equatable, Sendable {
    case idle
    case updating
    case failed(String)
}

/// Single source of truth for the menubar app: timer status, projects, config
/// and notification permission.
///
/// Every surface (status item, popover, panels, windows) observes this model and
/// calls its intent methods; nobody pushes state into a surface imperatively.
///
/// Behaviour carried over from the original `AppDelegate`:
/// - **Optimistic updates.** Timer intents apply the expected status
///   immediately, then run the CLI command and reconcile with a full refresh.
/// - **Serialized mutations.** CLI commands run one at a time, in call order.
/// - **Stale-poll guard.** Every applied optimistic/refresh state bumps a
///   generation; a poll or refresh that started under an older generation is
///   discarded so a slow `pmdr status` can't undo a click.
/// - **Per-second tick.** While running, `now` advances on each visible second
///   boundary (via `CountdownTickScheduler`) so `title`/`displayTime` re-render.
@MainActor
@Observable
public final class AppModel {
    // MARK: State

    public private(set) var status: Status = .idle()
    /// Advances once per visible second while running. Derived countdowns read
    /// it so they re-render on the tick.
    public private(set) var now: Date
    /// Projects as last listed by the CLI (archived ones included if present).
    public private(set) var projects: [ProjectRecord] = []
    public private(set) var config: PmdrConfig = .defaults
    /// The project `pmdr start` would resume, or nil if none / unassigned / archived.
    public private(set) var lastUsedProject: String?
    public private(set) var notificationAuthorization: NotificationAuthorization = .granted
    /// The most recent CLI failure. Cleared by the next successful poll/refresh.
    public private(set) var lastError: ClientFailure?
    /// A newer pmdr to mention in the popover, or nil.
    public private(set) var availableUpdate: AvailableUpdate?
    public private(set) var updateProgress: UpdateProgress = .idle

    // MARK: Dependencies

    @ObservationIgnored private let commands: any PmdrCommanding
    @ObservationIgnored private let poller: StatusPoller
    @ObservationIgnored private var notifier: PhaseNotifier?
    @ObservationIgnored private let autoStartBreaks: () -> Bool
    @ObservationIgnored private let clock: () -> Date
    @ObservationIgnored private let sleep: @Sendable (TimeInterval) async -> Void
    @ObservationIgnored private let lastProjectReader: () -> String?
    @ObservationIgnored private let updateReader: (@Sendable () async throws -> AvailableUpdate?)?
    @ObservationIgnored private let updateRunner: (@Sendable () async throws -> Void)?
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    @ObservationIgnored private var tickScheduler: CountdownTickScheduler?
    @ObservationIgnored private var pollTask: Task<Void, Never>?
    @ObservationIgnored private var stateGeneration: UInt64 = 0
    @ObservationIgnored private var mutationChain: Task<Void, Never>?
    @ObservationIgnored private let log = OSLog(subsystem: "dev.pmdr.menubar", category: "polling")

    /// - Parameters:
    ///   - commands: the CLI (`PmdrClient` in production).
    ///   - notifier: posts phase-end banners; gets the latest config on refresh.
    ///   - now: wall clock.
    ///   - scheduleTick: one-shot timer used for the per-second countdown tick.
    ///   - sleep: waits between polls.
    ///   - lastProjectReader: raw name of the CLI's last-used project.
    ///   - updateReader: asks the CLI for a newer version; nil never asks.
    ///   - updateRunner: updates the CLI and this app.
    public init(
        commands: any PmdrCommanding,
        notifier: PhaseNotifier? = nil,
        now: @escaping () -> Date = Date.init,
        autoStartBreaks: @escaping () -> Bool = { false },
        scheduleTick: @escaping CountdownTickScheduler.Schedule = AppModel.runLoopSchedule,
        sleep: @escaping @Sendable (TimeInterval) async -> Void = { seconds in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
        },
        lastProjectReader: @escaping () -> String?,
        updateReader: (@Sendable () async throws -> AvailableUpdate?)? = nil,
        updateRunner: (@Sendable () async throws -> Void)? = nil
    ) {
        self.commands = commands
        self.poller = StatusPoller(fetcher: commands)
        self.notifier = notifier
        self.autoStartBreaks = autoStartBreaks
        self.clock = now
        self.now = now()
        self.sleep = sleep
        self.lastProjectReader = lastProjectReader
        self.updateReader = updateReader
        self.updateRunner = updateRunner
        self.tickScheduler = CountdownTickScheduler(
            now: now,
            schedule: scheduleTick,
            redraw: { [weak self] in
                MainActor.assumeIsolated { self?.tick() }
            }
        )
    }

    // MARK: Derived

    /// Menu-bar title: `M:SS` while active, empty when idle.
    public var title: String { TitleFormatter.title(for: status, at: now) }
    public var iconStyle: MenuBarIconStyle { MenuBarIconStyle(status: status) }
    public var visibleProjects: [ProjectRecord] { projects.filter { !$0.archived } }

    public var activeSession: Status.Active? {
        switch status {
        case .idle: return nil
        case .running(let active), .paused(let active): return active
        }
    }

    public var isIdle: Bool { activeSession == nil }
    public var isPaused: Bool {
        if case .paused = status { return true }
        return false
    }

    public var isBreakReady: Bool {
        guard case .paused(let active) = status else { return false }
        return active.phase == .break && active.remainingMs == active.durationMs
    }

    public var currentProject: String? { activeSession?.project }

    /// What the popover shows as the block's project: the active one, or the
    /// one Start would use.
    public var displayProject: String? { activeSession?.project ?? (isIdle ? lastUsedProject : nil) }

    /// Colour of any project by name (case-insensitive), falling back to the
    /// stable per-name pick for projects without a stored colour.
    public func colorID(for project: String) -> ProjectColorID {
        let stored = projects.first { $0.name.lowercased() == project.lowercased() }?.color
        return ProjectColorID.resolved(stored: stored, projectName: project)
    }

    /// Colour of the running/paused block's project; nil when unassigned.
    /// The status payload's colour wins (it's fresher than the project list).
    public var currentProjectColor: ProjectColorID? {
        guard let session = activeSession, let project = session.project else { return nil }
        if let stored = session.projectColor, let id = ProjectColorID(rawValue: stored) { return id }
        return colorID(for: project)
    }

    /// Colour for `displayProject`; nil when there's no project to show.
    public var displayProjectColor: ProjectColorID? {
        if activeSession != nil { return currentProjectColor }
        return displayProject.map(colorID(for:))
    }

    public var todayFocusBlocks: Int {
        switch status {
        case .idle(let today): return today
        case .running(let active), .paused(let active): return active.todayFocusBlocks
        }
    }

    public var todayLabel: String { "\(todayFocusBlocks) / \(config.dailyGoal) today" }

    public var phaseLabel: String {
        guard let active = activeSession else { return "Idle" }
        let phase = active.phase == .focus ? "Focus" : "Break"
        if isBreakReady { return "Break ready" }
        return isPaused ? "\(phase) · paused" : phase
    }

    public var phaseTint: PhaseTint {
        guard case .running(let active) = status else { return .muted }
        return active.phase == .focus ? .focus : .break
    }

    /// Large countdown text. When idle it previews the next focus block.
    public var displayTime: String {
        isIdle ? "\(config.focusMinutes):00" : title
    }

    /// 0...1 progress through the current block.
    public var progress: Double { progress(at: now) }

    /// The dial samples the same clock between the title's whole-second ticks.
    public var continuousProgress: Double { progress(at: clock()) }

    private func progress(at date: Date) -> Double {
        switch status {
        case .idle:
            return 0
        case .paused(let active):
            guard active.durationMs > 0 else { return 0 }
            return min(1, max(0, 1 - Double(active.remainingMs) / Double(active.durationMs)))
        case .running(let active):
            guard active.durationMs > 0, let endsAt = active.endsAt else { return 0 }
            let remaining = Double(endsAt) - date.timeIntervalSince1970 * 1_000
            return min(1, max(0, 1 - remaining / Double(active.durationMs)))
        }
    }

    /// The one main button's job. A running break can't be paused (the CLI
    /// ends it), so it's offered as Skip.
    public enum PrimaryAction: Equatable, Sendable {
        case start, pause, resume, skip

        public var title: String {
            switch self {
            case .start: return "Start focus"
            case .pause: return "Pause"
            case .resume: return "Resume"
            case .skip: return "Skip break"
            }
        }

        public var systemImage: String {
            switch self {
            case .start, .resume: return "play.fill"
            case .pause: return "pause.fill"
            case .skip: return "forward.end.fill"
            }
        }
    }

    public var primaryAction: PrimaryAction {
        switch status {
        case .idle: return .start
        case .paused: return .resume
        case .running(let active): return active.phase == .break ? .skip : .pause
        }
    }

    public var canStop: Bool { !isIdle }

    /// Poll interval currently in effect (faster while the popover is open).
    public var pollCadence: TimeInterval {
        get async { await poller.cadence }
    }

    /// The serialized CLI mutation chain's tail, if any.
    public var pendingMutations: Task<Void, Never>? { mutationChain }

    // MARK: Lifecycle

    /// Begin the poll loop and take an initial full refresh.
    public func startPolling() {
        guard pollTask == nil else { return }
        let poller = self.poller
        let sleep = self.sleep
        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                // Don't hold the model across the sleep.
                guard await self?.poll() != nil else { return }
                let cadence = await poller.cadence
                await sleep(cadence)
            }
        }
        guard updateReader != nil else { return }
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                guard await self?.refreshAvailableUpdate() != nil else { return }
                await sleep(Self.updateInterval)
            }
        }
    }

    /// Hourly, so a check missed while offline or asleep is caught up on. The
    /// CLI only contacts the server once a day.
    static let updateInterval: TimeInterval = 3_600

    /// Failures are only logged: not knowing about an update isn't a problem
    /// worth showing.
    public func refreshAvailableUpdate() async {
        guard let updateReader else { return }
        do {
            let update = try await updateReader()
            availableUpdate = config.updateCheck ? update : nil
        } catch {
            os_log("Update check failed: %{public}@", log: log, type: .info, String(describing: error))
        }
    }

    /// Runs the available update. Not part of the mutation chain: it can take a
    /// minute, and the timer has to keep working meanwhile.
    @discardableResult
    public func installUpdate() -> Task<Void, Never> {
        guard let updateRunner, availableUpdate?.isAutomatic == true, updateProgress != .updating else {
            return Task {}
        }
        updateProgress = .updating
        return Task {
            do {
                try await updateRunner()
                await refreshAvailableUpdate()
                updateProgress = .idle
            } catch {
                os_log("Update failed: %{public}@", log: log, type: .error, String(describing: error))
                updateProgress = .failed(ClientFailure(error).message)
            }
        }
    }

    public func shutdown() {
        pollTask?.cancel()
        pollTask = nil
        updateTask?.cancel()
        updateTask = nil
        tickScheduler?.stop()
    }

    /// Popover visibility drives poll cadence; opening it also refreshes.
    public func setPopoverOpen(_ open: Bool) async {
        await poller.setMenuOpen(open)
        if open { try? await refresh() }
    }

    public func requestNotificationAuthorization(_ authorizer: NotificationAuthorizing) async {
        let outcome = await NotificationAuthorization.request(authorizer)
        notificationAuthorization = outcome
        if let message = outcome.problemMessage {
            os_log("Notification authorization: %{public}@", log: log, type: .error, message)
        }
    }

    // MARK: Reads

    /// One status poll. Discarded if an optimistic update or refresh landed
    /// while it was in flight.
    public func poll() async {
        let generation = stateGeneration
        do {
            let events = try await poller.pollOnce()
            let fetched = await poller.currentStatus() ?? .idle()
            if generation == stateGeneration {
                apply(fetched)
                lastError = nil
            }
            await notifier?.handle(events)
        } catch {
            fail(error, context: "poll pmdr status")
        }
    }

    /// Full reload: status, projects and config.
    public func refresh() async throws {
        let generation = stateGeneration
        let events = try await poller.pollOnce()
        let fetched = await poller.currentStatus() ?? .idle()
        // Archived too: Insights still draws them in their colour.
        let projects = try await commands.listProjects(includeArchived: true)
        let config = try await commands.config()
        guard generation == stateGeneration else { return }
        stateGeneration &+= 1
        self.projects = projects
        self.config = config
        notifier = notifier?.withConfig(config)
        apply(fetched)
        lastError = nil
        await notifier?.handle(events)
    }

    // MARK: Intents

    @discardableResult
    public func start(project: String?) -> Task<Void, Never> {
        let optimistic = OptimisticTimerStatus.starting(
            durationMs: config.focusMinutes * 60_000,
            nowMs: nowMs(),
            project: project,
            todayFocusBlocks: todayFocusBlocks
        )
        return perform(optimistic: optimistic) {
            try await $0.start(project: project, forceUnassigned: project == nil)
        }
    }

    @discardableResult
    public func pause() -> Task<Void, Never> {
        perform(optimistic: OptimisticTimerStatus.pausing(status, nowMs: nowMs())) {
            try await $0.pause()
        }
    }

    @discardableResult
    public func resume() -> Task<Void, Never> {
        perform(optimistic: OptimisticTimerStatus.resuming(status, nowMs: nowMs())) {
            try await $0.resume()
        }
    }

    @discardableResult
    public func stop() -> Task<Void, Never> {
        perform(optimistic: OptimisticTimerStatus.stopping(status)) { try await $0.stop() }
    }

    /// Ends a running break. No-op otherwise.
    @discardableResult
    public func skip() -> Task<Void, Never> {
        guard case .running(let active) = status, active.phase == .break else {
            return Task {}
        }
        return pause()
    }

    /// Runs `primaryAction`. When idle, starts the last-used project (or
    /// unassigned).
    @discardableResult
    public func performPrimary() -> Task<Void, Never> {
        switch primaryAction {
        case .start: return start(project: lastUsedProject)
        case .pause: return pause()
        case .resume: return resume()
        case .skip: return skip()
        }
    }

    /// Timer-hotkey behaviour. Returns false when idle with no project to
    /// resume — the caller should show the popover so the user can pick one.
    @discardableResult
    public func togglePrimary() -> Bool {
        switch status {
        case .idle:
            refreshLastUsedProject()
            guard let project = lastUsedProject else { return false }
            start(project: project)
        case .running:
            pause()
        case .paused:
            resume()
        }
        return true
    }

    /// Switches the active block to `project`, or, when idle, only selects
    /// it for the next start. Picking a project never starts the timer.
    @discardableResult
    public func setProject(_ project: String?) -> Task<Void, Never> {
        if isIdle { lastUsedProject = project }
        return perform { try await $0.setProject(project) }
    }

    /// Creates-and-uses a project with `setProject` semantics: selects it when
    /// idle, switches to it when a block is active. Returns nil for a blank name.
    @discardableResult
    public func addProject(_ name: String) -> Task<Void, Never>? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return setProject(trimmed)
    }

    /// Accepts a project list another surface already fetched (Manage projects).
    public func replaceProjects(_ projects: [ProjectRecord]) {
        self.projects = projects
        refreshLastUsedProject()
    }

    /// Accepts a config another surface already wrote through the CLI
    /// (Settings live-apply). Discards any refresh still in flight so it
    /// can't put the old config back.
    public func applyConfig(_ config: PmdrConfig) {
        stateGeneration &+= 1
        self.config = config
        notifier = notifier?.withConfig(config)
        if !config.updateCheck { availableUpdate = nil }
    }

    @discardableResult
    public func writeNote(_ text: String) -> Task<Void, Never> {
        let commands = self.commands
        return Task { [weak self] in
            do {
                try await commands.note(text)
            } catch {
                self?.fail(error, context: "write pmdr note")
            }
        }
    }

    public func clearError() {
        lastError = nil
    }

    // MARK: Last-used project

    /// Normalizes the CLI's remembered project: trimmed, never empty or
    /// `(unassigned)`, and never a project known to be archived.
    nonisolated public static func resolveLastUsedProject(
        _ raw: String?,
        projects: [ProjectRecord]
    ) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty,
              trimmed != "(unassigned)"
        else { return nil }
        if let match = projects.first(where: { $0.name == trimmed }), match.archived {
            return nil
        }
        return trimmed
    }

    /// Reads `~/.local/state/pmdr/last-project.json`, which the CLI writes.
    nonisolated public static func lastProjectFileReader(home: String) -> () -> String? {
        let url = URL(fileURLWithPath: home)
            .appendingPathComponent(".local/state/pmdr/last-project.json")
        return {
            guard
                let data = try? Data(contentsOf: url),
                let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            else { return nil }
            return object["name"] as? String
        }
    }

    // MARK: Defaults

    /// Production tick timer: a one-shot `Timer` in `.common` mode so it keeps
    /// firing while menus/popovers track events.
    nonisolated public static let runLoopSchedule: CountdownTickScheduler.Schedule = { delay, action in
        let timer = Timer(timeInterval: delay, repeats: false) { _ in action() }
        RunLoop.main.add(timer, forMode: .common)
        return { timer.invalidate() }
    }

    // MARK: Private

    private func nowMs() -> Int { Int(clock().timeIntervalSince1970 * 1_000) }

    private func tick() {
        now = clock()
        // Ask the CLI to advance the phase at zero instead of waiting up to
        // five seconds for the next background poll.
        if case .running(let active) = status, let end = active.endsAt, end <= nowMs() {
            Task { [weak self] in await self?.poll() }
        }
    }

    /// The one place a status lands.
    private func apply(_ newStatus: Status) {
        let previous = status
        if status != newStatus { status = newStatus }
        now = clock()
        refreshLastUsedProject()
        tickScheduler?.reschedule(for: newStatus)

        // Only resume a fresh break following the exact focus we watched.
        // Never pick up an old pending break on launch or after sleep.
        if case .running(let focus) = previous, focus.phase == .focus,
           case .paused(let rest) = newStatus, isBreakReady,
           focus.endsAt == rest.startedAt,
           (0...10_000).contains(nowMs() - rest.startedAt), autoStartBreaks() {
            resume()
        }
    }

    private func refreshLastUsedProject() {
        let resolved = Self.resolveLastUsedProject(lastProjectReader(), projects: projects)
        if resolved != lastUsedProject { lastUsedProject = resolved }
    }

    private func fail(_ error: Error, context: String) {
        os_log("Failed to %{public}@: %{public}@", log: log, type: .error, context, String(describing: error))
        lastError = ClientFailure(error)
    }

    @discardableResult
    private func perform(
        optimistic: Status? = nil,
        _ action: @escaping @Sendable (any PmdrCommanding) async throws -> Void
    ) -> Task<Void, Never> {
        if let optimistic {
            stateGeneration &+= 1
            apply(optimistic)
        }
        let hadOptimistic = optimistic != nil
        let previous = mutationChain
        let commands = self.commands
        let task = Task { [weak self] in
            await previous?.value
            do {
                try await action(commands)
                try await self?.refresh()
            } catch {
                if hadOptimistic { try? await self?.refresh() }
                self?.fail(error, context: "mutate pmdr state")
            }
        }
        mutationChain = task
        return task
    }
}
