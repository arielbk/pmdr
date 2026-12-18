import Foundation
import Observation

/// UI-free state for the Insights window. SwiftUI observes it; tests drive it
/// directly.
///
/// Loading rules:
/// - Changing the range (preset, or the custom dates while `custom` is
///   selected) schedules exactly one reload; changes that leave the requested
///   range unchanged don't. `loadTask` is the in-flight load, for callers that
///   need to await it.
/// - `load()` is what the window calls on every open. Nothing else loads on
///   appearance, so the first open fetches once.
/// - Every load bumps a generation; a slower, older response is discarded.
@MainActor
@Observable
public final class InsightsViewModel {
    public typealias LogLoader = @Sendable (InsightsDateRange) async throws -> LogResult

    public enum RangePreset: String, CaseIterable, Identifiable, Sendable {
        case week = "7 days"
        case month = "30 days"
        case quarter = "90 days"
        case custom = "Custom"

        public var id: String { rawValue }

        var dayCount: Int? {
            switch self {
            case .week: return 7
            case .month: return 30
            case .quarter: return 90
            case .custom: return nil
            }
        }
    }

    public enum Phase: Equatable, Sendable {
        case idle
        case loading
        case loaded
        case failed
    }

    public var preset: RangePreset = .month {
        didSet { rangeInputsChanged() }
    }
    public var customFrom: Date {
        didSet { rangeInputsChanged() }
    }
    public var customTo: Date {
        didSet { rangeInputsChanged() }
    }
    /// `nil` = all projects. Filtering never refetches.
    public var selectedProject: String? {
        didSet { rebuildFilteredReport() }
    }

    public private(set) var phase: Phase = .idle
    /// Range-wide report: drives the project mix and the color order.
    public private(set) var allProjectsReport: InsightsReport?
    /// Report filtered by `selectedProject`: drives the summary cards and bars.
    public private(set) var report: InsightsReport?
    public private(set) var lastRequestedRange: InsightsDateRange?
    /// The most recent scheduled load, if any.
    public private(set) var loadTask: Task<Void, Never>?

    @ObservationIgnored private let loadLog: LogLoader
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar
    @ObservationIgnored private var lastLog: LogResult?
    @ObservationIgnored private var loadGeneration: UInt64 = 0

    public init(
        loadLog: @escaping LogLoader,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.loadLog = loadLog
        self.now = now
        self.calendar = calendar
        let today = calendar.startOfDay(for: now())
        customTo = today
        customFrom = calendar.date(byAdding: .day, value: -6, to: today) ?? today
    }

    // MARK: - Derived presentation values

    public static let summaryCaptions = ["Focus time", "Sessions", "Active days"]

    /// Range-wide project order (largest first). Colors are indexed by it, so
    /// filtering to one project never recolors anything.
    public var projectOrder: [String] { allProjectsReport?.projects.map(\.project) ?? [] }

    public func colorIndex(for project: String) -> Int {
        projectOrder.firstIndex(of: project) ?? 0
    }

    public var summaryValues: [String] {
        if phase == .failed, report == nil { return ["Unable to load", "—", "—"] }
        guard let report else { return ["—", "—", "—"] }
        return [
            Self.duration(report.totalFocusMs),
            "\(report.sessionCount)",
            "\(report.activeDayCount)",
        ]
    }

    /// Replaces the chart when set. A reload over existing data keeps the old
    /// chart on screen (see `isRefreshing`) instead of flashing "Loading…".
    public var statusMessage: String? {
        switch phase {
        case .idle, .loading:
            return report == nil ? "Loading…" : nil
        case .failed:
            return "Couldn’t load insights."
        case .loaded:
            return (report?.sessionCount ?? 0) == 0 ? "No focus sessions in this range" : nil
        }
    }

    /// A reload is in flight while older data is still shown.
    public var isRefreshing: Bool { phase == .loading && report != nil }

    public var canRetry: Bool { phase == .failed }

    public var projectMixAccessibilityValue: String {
        let projects = allProjectsReport?.projects ?? []
        guard !projects.isEmpty else { return "No project data" }
        return projects.map { "\($0.project) \(Self.percent($0.share))" }.joined(separator: ", ")
    }

    public var projectMixTotal: String {
        Self.duration(allProjectsReport?.totalFocusMs ?? 0)
    }

    public var hasProjectMix: Bool { !(allProjectsReport?.projects.isEmpty ?? true) }

    /// One stacked-bar segment: a project's focus on one day.
    public struct BarSegment: Identifiable, Equatable, Sendable {
        public let id: String
        public let day: Date
        public let project: String
        public let minutes: Double
        public let colorIndex: Int
    }

    /// Stacked daily bars for the (filtered) report, in range-wide project
    /// order so stacks don't reshuffle when filtering.
    public var barSegments: [BarSegment] {
        guard let report else { return [] }
        return report.days.flatMap { day -> [BarSegment] in
            guard let date = dayDate(day.date) else { return [] }
            return day.groups
                .sorted { colorIndex(for: $0.project) < colorIndex(for: $1.project) }
                .map { group in
                    BarSegment(
                        id: "\(day.date)|\(group.project)",
                        day: date,
                        project: group.project,
                        minutes: Double(group.totalMs) / 60_000,
                        colorIndex: colorIndex(for: group.project)
                    )
                }
        }
    }

    /// X domain covering every day in the range (empty days included), padded
    /// half a day each side so edge bars aren't clipped.
    public var dayDomain: ClosedRange<Date>? {
        guard
            let report,
            let first = report.days.first.flatMap({ dayDate($0.date) }),
            let last = report.days.last.flatMap({ dayDate($0.date) })
        else { return nil }
        return first.addingTimeInterval(-43_200)...last.addingTimeInterval(43_200)
    }

    /// Hover/selection readout for the day containing `date`.
    public struct DayDetail: Equatable, Sendable {
        public let day: Date
        public let title: String
        public let total: String
        public let sessions: String
    }

    public func dayDetail(at date: Date) -> DayDetail? {
        guard let report else { return nil }
        let key = Self.dayKeyFormatter(calendar: calendar).string(from: date)
        guard let day = report.days.first(where: { $0.date == key }), let dayStart = dayDate(key) else {
            return nil
        }
        let sessions = day.groups.reduce(0) { $0 + $1.pomodoros }
        let title = dayStart.formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
        return DayDetail(
            day: dayStart,
            title: title,
            total: Self.duration(day.totalMs),
            sessions: sessions == 1 ? "1 session" : "\(sessions) sessions"
        )
    }

    public var dailyChartAccessibilityValue: String {
        guard let report else { return "" }
        return "\(report.days.count) days, \(report.sessionCount) sessions, \(Self.duration(report.totalFocusMs)) total"
    }

    private func dayDate(_ key: String) -> Date? {
        Self.dayKeyFormatter(calendar: calendar).date(from: key)
    }

    private static func dayKeyFormatter(calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }

    // MARK: - Loading

    /// Fetch the current range. The window calls this on every open.
    @discardableResult
    public func load() -> Task<Void, Never> {
        let task = Task { await self.reload() }
        loadTask = task
        return task
    }

    public func reload() async {
        loadGeneration &+= 1
        let generation = loadGeneration
        let range = currentRange()
        lastRequestedRange = range
        phase = .loading
        do {
            let log = try await loadLog(range)
            guard generation == loadGeneration else { return }
            lastLog = log
            allProjectsReport = InsightsReport(log: log, selectedProject: nil)
            if let selectedProject, !projectOrder.contains(selectedProject) {
                self.selectedProject = nil
            }
            rebuildFilteredReport()
            phase = .loaded
        } catch is CancellationError {
            guard generation == loadGeneration else { return }
            phase = report == nil ? .idle : .loaded
        } catch {
            guard generation == loadGeneration else { return }
            lastLog = nil
            allProjectsReport = nil
            report = nil
            phase = .failed
        }
    }

    public func currentRange() -> InsightsDateRange {
        if let days = preset.dayCount {
            return .last(days: days, endingAt: now(), calendar: calendar)
        }
        let formatter = Self.dayKeyFormatter(calendar: calendar)
        // Tolerate the pickers crossing over: always request from <= to.
        let lower = min(customFrom, customTo)
        let upper = max(customFrom, customTo)
        return InsightsDateRange(
            from: formatter.string(from: lower),
            to: formatter.string(from: upper)
        )
    }

    private func rangeInputsChanged() {
        // Nothing requested yet: the window's first `load()` covers it.
        guard let lastRequestedRange, currentRange() != lastRequestedRange else { return }
        load()
    }

    private func rebuildFilteredReport() {
        guard let lastLog else { return }
        report = InsightsReport(log: lastLog, selectedProject: selectedProject)
    }

    // MARK: - Formatting

    public static func duration(_ milliseconds: Int) -> String {
        let minutes = milliseconds / 60_000
        let hours = minutes / 60
        let remainder = minutes % 60
        if hours == 0 { return "\(minutes)m" }
        if remainder == 0 { return "\(hours)h" }
        return "\(hours)h \(remainder)m"
    }

    public static func percent(_ share: Double) -> String {
        "\(Int((share * 100).rounded()))%"
    }
}
