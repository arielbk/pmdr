import XCTest
@testable import PmdrMenubarCore

/// Fixtures: "now" is Wednesday 2026-08-12, so the current (incomplete) week
/// starts Monday 2026-08-10, last week 2026-08-03, the week before 2026-07-27.
final class WeeklyInsightsTests: XCTestCase {
    private let hour = 3_600_000

    func test_ranges_and_week_counts() {
        XCTAssertEqual(InsightsWeekRange.allCases.map(\.rawValue), ["4 weeks", "12 weeks", "6 months"])
        XCTAssertEqual(InsightsWeekRange.allCases.map(\.weekCount), [4, 12, 26])
    }

    func test_fetchRange_coversTheDisplayedWeeksAndTheTwelveWeekSparkline() throws {
        let (now, calendar) = try clock()
        XCTAssertEqual(
            WeeklyInsights.fetchRange(for: .fourWeeks, now: now, calendar: calendar),
            InsightsDateRange(from: "2026-05-25", to: "2026-08-12"),
            "4 weeks still fetches 12 for the sparklines"
        )
        XCTAssertEqual(
            WeeklyInsights.fetchRange(for: .twelveWeeks, now: now, calendar: calendar),
            InsightsDateRange(from: "2026-05-25", to: "2026-08-12")
        )
        XCTAssertEqual(
            WeeklyInsights.fetchRange(for: .sixMonths, now: now, calendar: calendar),
            InsightsDateRange(from: "2026-02-16", to: "2026-08-12")
        )
    }

    func test_weeksStartMondayEvenWhenTheLocaleStartsSunday() throws {
        var (now, calendar) = try clock()
        calendar.firstWeekday = 1
        // Sunday 2026-08-09 belongs to the week of Monday 2026-08-03.
        let insights = WeeklyInsights(
            log: log(["2026-08-09": ["pmdr": 2 * hour], "2026-08-10": ["pmdr": 1 * hour]]),
            range: .fourWeeks, now: now, calendar: calendar
        )
        XCTAssertEqual(insights.weeks.map(\.startKey), ["2026-07-20", "2026-07-27", "2026-08-03", "2026-08-10"])
        XCTAssertEqual(insights.weeks.map(\.totalHours), [0, 0, 2, 1])
    }

    func test_weeks_totalsPerProject_andMarksTheCurrentWeek() throws {
        let (now, calendar) = try clock()
        let insights = WeeklyInsights(
            log: log([
                "2026-07-28": ["pmdr": 3 * hour, "learning": 1 * hour],
                "2026-08-04": ["pmdr": 2 * hour],
                "2026-08-06": ["learning": 2 * hour],
                "2026-08-11": ["pmdr": hour / 2],
            ]),
            range: .fourWeeks, now: now, calendar: calendar
        )

        XCTAssertEqual(insights.weeks.count, 4)
        XCTAssertEqual(insights.weeks.map(\.isCurrent), [false, false, false, true])
        XCTAssertEqual(insights.currentWeek?.startKey, "2026-08-10")
        let lastWeek = insights.weeks[2]
        XCTAssertEqual(lastWeek.totalHours, 4)
        XCTAssertEqual(lastWeek.hours(for: "pmdr"), 2)
        XCTAssertEqual(lastWeek.hours(for: "learning"), 2)
        XCTAssertEqual(lastWeek.hours(for: "nope"), 0)
        XCTAssertEqual(insights.weeks[0].projects, [], "empty weeks are kept, with no segments")
        let start = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 3)))
        XCTAssertEqual(lastWeek.start, start)
    }

    func test_projectOrder_isLargestFirstAcrossTheDisplayedRange() throws {
        let (now, calendar) = try clock()
        let insights = WeeklyInsights(
            log: log([
                "2026-06-01": ["old": 9 * hour],
                "2026-08-04": ["pmdr": 2 * hour, "learning": 3 * hour, "admin": 3 * hour],
            ]),
            range: .fourWeeks, now: now, calendar: calendar
        )
        // "old" only appears in the sparkline window, so it sorts last.
        XCTAssertEqual(insights.projectOrder, ["admin", "learning", "pmdr", "old"])
        XCTAssertEqual(insights.weeks[2].projects.map(\.project), ["admin", "learning", "pmdr"])
    }

    func test_shares_sumToOnePerNonEmptyWeek() throws {
        let (now, calendar) = try clock()
        let insights = WeeklyInsights(
            log: log(["2026-08-04": ["pmdr": 3 * hour, "learning": 1 * hour]]),
            range: .fourWeeks, now: now, calendar: calendar
        )
        let week = insights.weeks[2]
        XCTAssertEqual(week.share(for: "pmdr"), 0.75, accuracy: 1e-9)
        XCTAssertEqual(week.projects.map(\.share).reduce(0, +), 1, accuracy: 1e-9)
        XCTAssertEqual(insights.weeks[0].share(for: "pmdr"), 0)

        let hours = insights.segments(.hours)
        XCTAssertEqual(hours.map(\.value), [3, 1])
        let shares = insights.segments(.share)
        XCTAssertEqual(shares.map(\.value), [0.75, 0.25])
        XCTAssertEqual(shares.map(\.project), ["pmdr", "learning"])
        XCTAssertEqual(shares.first?.weekStartKey, "2026-08-03")
        XCTAssertEqual(shares.first?.isCurrentWeek, false)
    }

    func test_projectTrends_lastWeek_weekBefore_change_andTwelveWeekSparkline() throws {
        let (now, calendar) = try clock()
        let insights = WeeklyInsights(
            log: log([
                "2026-05-25": ["pmdr": 1 * hour],   // 11 weeks before the current week
                "2026-07-28": ["pmdr": 2 * hour],   // week before last
                "2026-08-04": ["pmdr": 5 * hour, "learning": 1 * hour], // last week
                "2026-08-11": ["pmdr": 1 * hour],   // current week
            ]),
            range: .fourWeeks, now: now, calendar: calendar
        )

        let pmdr = try XCTUnwrap(insights.projects.first { $0.project == "pmdr" })
        XCTAssertEqual(pmdr.lastWeekHours, 5)
        XCTAssertEqual(pmdr.previousWeekHours, 2)
        XCTAssertEqual(pmdr.changeHours, 3)
        XCTAssertEqual(try XCTUnwrap(pmdr.changeFraction), 1.5, accuracy: 1e-9)
        XCTAssertEqual(pmdr.sparkline.count, 12)
        XCTAssertEqual(pmdr.sparkline, [1, 0, 0, 0, 0, 0, 0, 0, 0, 2, 5, 1], "oldest first, current week last")
        XCTAssertEqual(pmdr.rangeHours, 8, "hours inside the displayed range")

        let learning = try XCTUnwrap(insights.projects.first { $0.project == "learning" })
        XCTAssertEqual(learning.previousWeekHours, 0)
        XCTAssertNil(learning.changeFraction, "no baseline to compare against")
        XCTAssertEqual(learning.changeHours, 1)
    }

    func test_emptyLog_hasWeeksButNoProjects() throws {
        let (now, calendar) = try clock()
        let insights = WeeklyInsights(log: log([:]), range: .twelveWeeks, now: now, calendar: calendar)
        XCTAssertEqual(insights.weeks.count, 12)
        XCTAssertTrue(insights.projects.isEmpty)
        XCTAssertTrue(insights.isEmpty)
        XCTAssertEqual(insights.totalHours, 0)
    }

    // MARK: - Fixtures

    private func clock() throws -> (Date, Calendar) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 12)))
        return (now, calendar)
    }

    private func log(_ days: [String: [String: Int]]) -> LogResult {
        let logDays = days.keys.sorted().map { date -> LogDay in
            let groups = days[date]!.sorted { $0.key < $1.key }.map {
                LogGroup(project: $0.key, pomodoros: 1, totalMs: $0.value)
            }
            let total = groups.reduce(0) { $0 + $1.totalMs }
            return LogDay(date: date, groups: groups, total: LogTotal(pomodoros: groups.count, totalMs: total))
        }
        let total = logDays.reduce(0) { $0 + $1.total.totalMs }
        return LogResult(from: "2026-01-01", to: "2026-08-12", days: logDays, total: LogTotal(pomodoros: 0, totalMs: total))
    }
}
