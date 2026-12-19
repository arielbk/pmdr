import Foundation

/// Range options for Insights v2. Weeks start on Monday.
public enum InsightsWeekRange: String, CaseIterable, Identifiable, Sendable {
    case fourWeeks = "4 weeks"
    case twelveWeeks = "12 weeks"
    case sixMonths = "6 months"

    public var id: String { rawValue }

    /// Weeks shown in "Focus by week", the current (incomplete) week included.
    public var weekCount: Int {
        switch self {
        case .fourWeeks: return 4
        case .twelveWeeks: return 12
        case .sixMonths: return 26
        }
    }
}

/// Hours / Share toggle: absolute hours, or 100% stacked fractions.
public enum InsightsValueMode: String, CaseIterable, Identifiable, Sendable {
    case hours = "Hours"
    case share = "Share"

    public var id: String { rawValue }
}

/// One project's focus inside one week.
public struct InsightsWeekProject: Equatable, Sendable {
    public let project: String
    public let totalMs: Int
    /// Fraction of the week's focus, 0...1. A week's shares sum to 1.
    public let share: Double

    public var hours: Double { Double(totalMs) / 3_600_000 }
}

/// One Monday-start week.
public struct InsightsWeek: Equatable, Sendable, Identifiable {
    /// Monday 00:00 in the calendar's time zone.
    public let start: Date
    /// `start` as `yyyy-MM-dd`.
    public let startKey: String
    public let totalMs: Int
    /// Projects with focus this week, in `WeeklyInsights.projectOrder`.
    public let projects: [InsightsWeekProject]
    /// The week containing "now": incomplete, drawn faded.
    public let isCurrent: Bool

    public var id: String { startKey }
    public var totalHours: Double { Double(totalMs) / 3_600_000 }

    public func hours(for project: String) -> Double {
        projects.first { $0.project == project }?.hours ?? 0
    }

    public func share(for project: String) -> Double {
        projects.first { $0.project == project }?.share ?? 0
    }

    /// The week's projects largest share first (hover tooltip order).
    public var projectsByShare: [InsightsWeekProject] {
        projects.enumerated()
            .sorted { $0.element.totalMs != $1.element.totalMs ? $0.element.totalMs > $1.element.totalMs : $0.offset < $1.offset }
            .map(\.element)
    }
}

/// A project row: last week vs the week before, plus a 12-week sparkline.
public struct InsightsProjectTrend: Equatable, Sendable, Identifiable {
    public static let sparklineWeekCount = 12

    public let project: String
    /// Last complete week.
    public let lastWeekHours: Double
    /// The week before last.
    public let previousWeekHours: Double
    /// Hours across the displayed range (current week included).
    public let rangeHours: Double
    /// Weekly hours, oldest first; the last point is the current (incomplete) week.
    public let sparkline: [Double]

    public var id: String { project }
    public var changeHours: Double { lastWeekHours - previousWeekHours }
    /// Relative change; nil when the week before had no focus to compare against.
    public var changeFraction: Double? {
        previousWeekHours > 0 ? changeHours / previousWeekHours : nil
    }
}

/// A stacked-bar segment for Swift Charts, valued in hours or share.
public struct InsightsWeekSegment: Equatable, Sendable, Identifiable {
    public let weekStart: Date
    public let weekStartKey: String
    public let project: String
    public let value: Double
    public let isCurrentWeek: Bool

    public var id: String { "\(weekStartKey)|\(project)" }
}

/// Weekly per-project aggregation of `pmdr log --json` for Insights v2.
/// Pure: everything derives from the log, "now" and the calendar.
public struct WeeklyInsights: Equatable, Sendable {
    public let range: InsightsWeekRange
    /// Oldest first; the last week is the current one.
    public let weeks: [InsightsWeek]
    /// Largest-first across the displayed range; projects seen only in the
    /// sparkline window follow. Stacking and row order use it.
    public let projectOrder: [String]
    /// One row per project in `projectOrder`.
    public let projects: [InsightsProjectTrend]

    public var currentWeek: InsightsWeek? { weeks.last { $0.isCurrent } }
    public var totalMs: Int { weeks.reduce(0) { $0 + $1.totalMs } }
    public var totalHours: Double { Double(totalMs) / 3_600_000 }
    public var isEmpty: Bool { totalMs == 0 }
    /// The busiest displayed week: the Hours chart's full height.
    public var maxWeekMs: Int { weeks.map(\.totalMs).max() ?? 0 }

    /// Every week's segments in stacking order, valued by `mode`.
    public func segments(_ mode: InsightsValueMode) -> [InsightsWeekSegment] {
        weeks.flatMap { week in
            week.projects.map {
                InsightsWeekSegment(
                    weekStart: week.start,
                    weekStartKey: week.startKey,
                    project: $0.project,
                    value: mode == .hours ? $0.hours : $0.share,
                    isCurrentWeek: week.isCurrent
                )
            }
        }
    }

    /// The days to fetch: enough weeks for both the chart and the sparklines,
    /// through today.
    public static func fetchRange(
        for range: InsightsWeekRange,
        now: Date,
        calendar: Calendar
    ) -> InsightsDateRange {
        let cal = mondayCalendar(calendar)
        let weeksBack = max(range.weekCount, InsightsProjectTrend.sparklineWeekCount) - 1
        let current = weekStart(of: now, cal)
        let first = cal.date(byAdding: .weekOfYear, value: -weeksBack, to: current) ?? current
        let formatter = dayFormatter(cal)
        return InsightsDateRange(from: formatter.string(from: first), to: formatter.string(from: now))
    }

    public init(log: LogResult, range: InsightsWeekRange, now: Date, calendar: Calendar) {
        let cal = Self.mondayCalendar(calendar)
        let formatter = Self.dayFormatter(cal)
        let currentStart = Self.weekStart(of: now, cal)

        // week start key -> project -> ms
        var byWeek: [String: [String: Int]] = [:]
        for day in log.days {
            guard let date = formatter.date(from: day.date) else { continue }
            let key = formatter.string(from: Self.weekStart(of: date, cal))
            for group in day.groups where group.totalMs > 0 {
                byWeek[key, default: [:]][group.project, default: 0] += group.totalMs
            }
        }

        func weekStarts(_ count: Int) -> [Date] {
            (0..<count).reversed().compactMap {
                cal.date(byAdding: .weekOfYear, value: -$0, to: currentStart)
            }
        }
        let displayed = weekStarts(range.weekCount)
        let sparklineStarts = weekStarts(InsightsProjectTrend.sparklineWeekCount)
        let displayedKeys = displayed.map(formatter.string(from:))
        let sparklineKeys = sparklineStarts.map(formatter.string(from:))

        func totals(_ keys: [String]) -> [String: Int] {
            keys.reduce(into: [:]) { result, key in
                for (project, ms) in byWeek[key] ?? [:] { result[project, default: 0] += ms }
            }
        }
        let rangeTotals = totals(displayedKeys)
        let sparklineTotals = totals(sparklineKeys)
        let largestFirst: (String, String, [String: Int]) -> Bool = { lhs, rhs, totals in
            let l = totals[lhs] ?? 0, r = totals[rhs] ?? 0
            if l != r { return l > r }
            return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
        }
        let inRange = rangeTotals.keys.sorted { largestFirst($0, $1, rangeTotals) }
        let sparklineOnly = sparklineTotals.keys
            .filter { rangeTotals[$0] == nil }
            .sorted { largestFirst($0, $1, sparklineTotals) }
        let order = inRange + sparklineOnly
        let rank = Dictionary(uniqueKeysWithValues: order.enumerated().map { ($1, $0) })

        self.range = range
        self.projectOrder = order
        self.weeks = zip(displayed, displayedKeys).map { start, key in
            let values = byWeek[key] ?? [:]
            let total = values.values.reduce(0, +)
            let projects = values
                .sorted { (rank[$0.key] ?? .max) < (rank[$1.key] ?? .max) }
                .map {
                    InsightsWeekProject(
                        project: $0.key,
                        totalMs: $0.value,
                        share: total == 0 ? 0 : Double($0.value) / Double(total)
                    )
                }
            return InsightsWeek(
                start: start,
                startKey: key,
                totalMs: total,
                projects: projects,
                isCurrent: start == currentStart
            )
        }

        let hours: (String, String) -> Double = { key, project in
            Double(byWeek[key]?[project] ?? 0) / 3_600_000
        }
        let lastKey = sparklineKeys[sparklineKeys.count - 2]
        let previousKey = sparklineKeys[sparklineKeys.count - 3]
        self.projects = order.map { project in
            InsightsProjectTrend(
                project: project,
                lastWeekHours: hours(lastKey, project),
                previousWeekHours: hours(previousKey, project),
                rangeHours: Double(rangeTotals[project] ?? 0) / 3_600_000,
                sparkline: sparklineKeys.map { hours($0, project) }
            )
        }
    }

    // MARK: - Calendar helpers

    /// The user's calendar (time zone, locale), with weeks forced to start Monday.
    static func mondayCalendar(_ calendar: Calendar) -> Calendar {
        var cal = calendar
        cal.firstWeekday = 2
        return cal
    }

    static func weekStart(of date: Date, _ cal: Calendar) -> Date {
        cal.dateInterval(of: .weekOfYear, for: date)?.start ?? cal.startOfDay(for: date)
    }

    static func dayFormatter(_ cal: Calendar) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = cal
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = cal.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }
}
