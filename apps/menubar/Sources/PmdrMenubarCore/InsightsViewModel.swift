import Foundation
import Observation

/// UI-free state for the Insights window. SwiftUI observes it; tests drive it
/// directly.
///
/// Loading rules:
/// - `loadWeekly()` is what the window calls on every open. Nothing else loads
///   on appearance, so the first open fetches once.
/// - Changing `weekRange` refetches only when the fetch window changes;
///   otherwise it re-slices the cached log.
/// - Every load bumps a generation; a slower, older response is discarded.
@MainActor
@Observable
public final class InsightsViewModel {
    public typealias LogLoader = @Sendable (InsightsDateRange) async throws -> LogResult

    public enum Phase: Equatable, Sendable {
        case idle
        case loading
        case loaded
        case failed
    }

    /// Changing it refetches only when the fetch window grows (6 months);
    /// 4 ↔ 12 weeks re-slices the already-fetched 12 weeks.
    public var weekRange: InsightsWeekRange = .twelveWeeks {
        didSet { weekRangeChanged() }
    }
    /// Hours / Share toggle. Never refetches.
    public var valueMode: InsightsValueMode = .hours
    public private(set) var weekly: WeeklyInsights?
    public private(set) var weeklyPhase: Phase = .idle
    public private(set) var weeklyRequestedRange: InsightsDateRange?
    /// The most recent weekly load, if any.
    public private(set) var weeklyLoadTask: Task<Void, Never>?

    @ObservationIgnored private var weeklyLog: (range: InsightsDateRange, log: LogResult)?
    @ObservationIgnored private var weeklyGeneration: UInt64 = 0

    @ObservationIgnored private let loadLog: LogLoader
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let calendar: Calendar

    public init(
        loadLog: @escaping LogLoader,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current
    ) {
        self.loadLog = loadLog
        self.now = now
        self.calendar = calendar
    }

    // MARK: - Presentation

    /// "Focus by week" segments for the current `valueMode`, in stacking order.
    public var weeklySegments: [InsightsWeekSegment] {
        weekly?.segments(valueMode) ?? []
    }

    /// Replaces the weekly chart when set; nil once there's data to draw.
    public var weeklyStatusMessage: String? {
        switch weeklyPhase {
        case .idle, .loading:
            return weekly == nil ? "Loading…" : nil
        case .failed:
            return "Couldn’t load insights."
        case .loaded:
            return (weekly?.isEmpty ?? true) ? "No focus sessions in this range" : nil
        }
    }

    public var isRefreshingWeekly: Bool { weeklyPhase == .loading && weekly != nil }

    /// The displayed week containing `date` (chart hover → tooltip with each
    /// project's `share`).
    public func weekDetail(at date: Date) -> InsightsWeek? {
        weekly?.weeks.first { week in
            guard let end = Self.weekCalendar(calendar).date(byAdding: .weekOfYear, value: 1, to: week.start) else {
                return false
            }
            return week.start <= date && date < end
        }
    }

    /// "Focus by week" axis, one slot per displayed week (nil = no label).
    /// 4 weeks labels every week. Longer ranges label every fourth week from
    /// the oldest, plus "Now" under the current week and the hovered week's
    /// date (emphasized); a regular label beside either steps aside.
    public func weekAxisLabels(hovered: Int?) -> [InsightsAxisLabel?] {
        guard let weeks = weekly?.weeks, !weeks.isEmpty else { return [] }
        let last = weeks.count - 1
        let everyWeek = weeks.count <= 4
        let formatter = Self.axisFormatter(calendar)
        return weeks.indices.map { index -> InsightsAxisLabel? in
            let emphasized = index == hovered
            if index == last { return InsightsAxisLabel(text: "Now", isEmphasized: emphasized) }
            let text = formatter.string(from: weeks[index].start)
            if emphasized || everyWeek { return InsightsAxisLabel(text: text, isEmphasized: emphasized) }
            guard index.isMultiple(of: 4) else { return nil }
            let crowded = index == last - 1 || hovered.map { abs($0 - index) == 1 } == true
            return crowded ? nil : InsightsAxisLabel(text: text, isEmphasized: false)
        }
    }

    /// Hover tooltip heading: "Week of 8 Dec".
    public func weekTitle(_ week: InsightsWeek) -> String {
        "Week of \(Self.axisFormatter(calendar).string(from: week.start))"
    }

    private static func axisFormatter(_ calendar: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMM"
        return formatter
    }

    /// Fetch the weekly range. The window calls this on every open.
    @discardableResult
    public func loadWeekly() -> Task<Void, Never> {
        weeklyGeneration &+= 1
        let generation = weeklyGeneration
        let range = WeeklyInsights.fetchRange(for: weekRange, now: now(), calendar: calendar)
        weeklyRequestedRange = range
        weeklyPhase = .loading
        let task = Task { await self.fetchWeekly(range, generation: generation) }
        weeklyLoadTask = task
        return task
    }

    private func fetchWeekly(_ range: InsightsDateRange, generation: UInt64) async {
        do {
            let log = try await loadLog(range)
            guard generation == weeklyGeneration else { return }
            weeklyLog = (range, log)
            rebuildWeekly()
            weeklyPhase = .loaded
        } catch is CancellationError {
            guard generation == weeklyGeneration else { return }
            weeklyPhase = weekly == nil ? .idle : .loaded
        } catch {
            guard generation == weeklyGeneration else { return }
            weeklyLog = nil
            weekly = nil
            weeklyPhase = .failed
        }
    }

    private func weekRangeChanged() {
        // Nothing requested yet: the window's first `loadWeekly()` covers it.
        guard let weeklyRequestedRange else { return }
        let needed = WeeklyInsights.fetchRange(for: weekRange, now: now(), calendar: calendar)
        if needed == weeklyRequestedRange {
            // Same window: re-slice what's cached (or let the in-flight load
            // build with the new range when it lands).
            if weeklyLog?.range == needed { rebuildWeekly() }
        } else {
            loadWeekly()
        }
    }

    private func rebuildWeekly() {
        guard let weeklyLog else { return }
        weekly = WeeklyInsights(log: weeklyLog.log, range: weekRange, now: now(), calendar: calendar)
    }

    private static func weekCalendar(_ calendar: Calendar) -> Calendar {
        WeeklyInsights.mondayCalendar(calendar)
    }

    // MARK: - Formatting

    /// "0h", "12h", "4.5h".
    public static func hours(_ value: Double) -> String {
        let rounded = (value * 10).rounded() / 10
        if rounded == rounded.rounded() { return "\(Int(rounded))h" }
        return String(format: "%.1fh", rounded)
    }

    /// Week-over-week change: "↑ 1.5h", "↓ 2h", "±0h".
    public static func hoursChange(_ delta: Double) -> String {
        let rounded = (delta * 10).rounded() / 10
        if rounded == 0 { return "±0h" }
        return (rounded > 0 ? "↑ " : "↓ ") + hours(abs(rounded))
    }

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

/// One "Focus by week" axis label.
public struct InsightsAxisLabel: Equatable, Sendable {
    public let text: String
    /// The hovered week's label, drawn brighter.
    public let isEmphasized: Bool

    public init(text: String, isEmphasized: Bool) {
        self.text = text
        self.isEmphasized = isEmphasized
    }
}
