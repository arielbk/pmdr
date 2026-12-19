import XCTest
@testable import PmdrMenubarCore

@MainActor
final class InsightsViewModelWeeklyTests: XCTestCase {
    func test_defaults_twelveWeeks_inHours() {
        let model = InsightsViewModel(loadLog: { _ in emptyLog() })
        XCTAssertEqual(model.weekRange, .twelveWeeks)
        XCTAssertEqual(model.valueMode, .hours)
        XCTAssertNil(model.weekly)
        XCTAssertEqual(model.weeklyPhase, .idle)
    }

    func test_loadWeekly_fetchesTheWeekRange_andBuildsWeeksAndRows() async throws {
        let (now, calendar) = try wednesdayClock()
        let recorder = Recorder()
        let model = InsightsViewModel(loadLog: { range in
            await recorder.record(range)
            return sampleLog()
        }, now: { now }, calendar: calendar)

        await model.loadWeekly().value

        let ranges = await recorder.ranges
        XCTAssertEqual(ranges, [InsightsDateRange(from: "2026-05-25", to: "2026-08-12")])
        XCTAssertEqual(model.weeklyPhase, .loaded)
        XCTAssertEqual(model.weekly?.weeks.count, 12)
        XCTAssertEqual(model.weekly?.projectOrder, ["pmdr", "learning"])
        XCTAssertEqual(model.weeklySegments.map(\.value), [3, 1])
        XCTAssertNil(model.weeklyStatusMessage)
    }

    func test_valueMode_switchesSegmentsToShares_withoutRefetching() async throws {
        let (now, calendar) = try wednesdayClock()
        let recorder = Recorder()
        let model = InsightsViewModel(loadLog: { range in
            await recorder.record(range)
            return sampleLog()
        }, now: { now }, calendar: calendar)
        await model.loadWeekly().value

        model.valueMode = .share

        XCTAssertEqual(model.weeklySegments.map(\.value), [0.75, 0.25])
        let count = await recorder.ranges.count
        XCTAssertEqual(count, 1)
    }

    func test_switchingRange_refetchesOnlyWhenTheFetchWindowGrows() async throws {
        let (now, calendar) = try wednesdayClock()
        let recorder = Recorder()
        let model = InsightsViewModel(loadLog: { range in
            await recorder.record(range)
            return sampleLog()
        }, now: { now }, calendar: calendar)
        await model.loadWeekly().value

        model.weekRange = .fourWeeks // same 12-week fetch window
        await model.weeklyLoadTask?.value
        XCTAssertEqual(model.weekly?.weeks.count, 4)
        XCTAssertEqual(model.weekly?.range, .fourWeeks)

        model.weekRange = .sixMonths
        await model.weeklyLoadTask?.value
        XCTAssertEqual(model.weekly?.weeks.count, 26)

        let ranges = await recorder.ranges
        XCTAssertEqual(ranges, [
            InsightsDateRange(from: "2026-05-25", to: "2026-08-12"),
            InsightsDateRange(from: "2026-02-16", to: "2026-08-12"),
        ])
    }

    func test_weekDetail_findsTheWeekContainingADate() async throws {
        let (now, calendar) = try wednesdayClock()
        let model = InsightsViewModel(loadLog: { _ in sampleLog() }, now: { now }, calendar: calendar)
        await model.loadWeekly().value

        let friday = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 7, hour: 9)))
        XCTAssertEqual(model.weekDetail(at: friday)?.startKey, "2026-08-03")
        XCTAssertNil(model.weekDetail(at: now.addingTimeInterval(86_400 * 30)))
    }

    func test_failure_and_emptyStates() async throws {
        let (now, calendar) = try wednesdayClock()
        let failing = InsightsViewModel(loadLog: { _ in throw Failure.boom }, now: { now }, calendar: calendar)
        await failing.loadWeekly().value
        XCTAssertEqual(failing.weeklyPhase, .failed)
        XCTAssertNil(failing.weekly)
        XCTAssertEqual(failing.weeklyStatusMessage, "Couldn’t load insights.")

        let empty = InsightsViewModel(loadLog: { _ in emptyLog() }, now: { now }, calendar: calendar)
        await empty.loadWeekly().value
        XCTAssertEqual(empty.weeklyStatusMessage, "No focus sessions in this range")
    }

    func test_newerRange_isNotOverwrittenByAnOlderSlowResponse() async throws {
        let (now, calendar) = try wednesdayClock()
        let gate = Gate()
        let model = InsightsViewModel(loadLog: { range in
            if range.from == "2026-05-25" { await gate.wait() }
            return range.from == "2026-05-25" ? sampleLog() : emptyLog()
        }, now: { now }, calendar: calendar)

        let slow = model.loadWeekly()
        model.weekRange = .sixMonths
        await model.weeklyLoadTask?.value
        await gate.open()
        await slow.value

        XCTAssertEqual(model.weekly?.range, .sixMonths)
        XCTAssertEqual(model.weekly?.isEmpty, true)
    }

    func test_axisLabels_everyFourthWeek_plusNow_andTheHoveredWeek() async throws {
        let (now, calendar) = try wednesdayClock()
        let model = InsightsViewModel(loadLog: { _ in sampleLog() }, now: { now }, calendar: calendar)
        await model.loadWeekly().value

        let resting = model.weekAxisLabels(hovered: nil)
        XCTAssertEqual(resting.count, 12)
        XCTAssertEqual(resting.compactMap { $0?.text }, ["25 May", "22 Jun", "20 Jul", "Now"])
        XCTAssertEqual(resting[11], InsightsAxisLabel(text: "Now", isEmphasized: false))

        let hovered = model.weekAxisLabels(hovered: 10)
        XCTAssertEqual(hovered[10], InsightsAxisLabel(text: "3 Aug", isEmphasized: true))
        XCTAssertEqual(hovered.compactMap { $0?.text }, ["25 May", "22 Jun", "20 Jul", "3 Aug", "Now"])

        // A regular label next to the hovered week steps aside.
        let crowded = model.weekAxisLabels(hovered: 7)
        XCTAssertNil(crowded[8])
        XCTAssertEqual(crowded[7]?.isEmphasized, true)

        XCTAssertEqual(model.weekAxisLabels(hovered: 11)[11], InsightsAxisLabel(text: "Now", isEmphasized: true))
    }

    func test_axisLabels_fourWeeks_labelsEveryWeek() async throws {
        let (now, calendar) = try wednesdayClock()
        let model = InsightsViewModel(loadLog: { _ in sampleLog() }, now: { now }, calendar: calendar)
        await model.loadWeekly().value
        model.weekRange = .fourWeeks

        XCTAssertEqual(model.weekAxisLabels(hovered: nil).compactMap { $0?.text }, ["20 Jul", "27 Jul", "3 Aug", "Now"])
    }

    func test_weekTooltip_titleTotalAndSharesLargestFirst() async throws {
        let (now, calendar) = try wednesdayClock()
        let model = InsightsViewModel(loadLog: { _ in sampleLog() }, now: { now }, calendar: calendar)
        await model.loadWeekly().value

        let week = try XCTUnwrap(model.weekly?.weeks[10])
        XCTAssertEqual(model.weekTitle(week), "Week of 3 Aug")
        XCTAssertEqual(week.projectsByShare.map(\.project), ["pmdr", "learning"])
        XCTAssertEqual(model.weekly?.maxWeekMs, 14_400_000)
    }

    func test_formatting() {
        XCTAssertEqual(InsightsViewModel.hours(0), "0h")
        XCTAssertEqual(InsightsViewModel.hours(12), "12h")
        XCTAssertEqual(InsightsViewModel.hours(4.46), "4.5h")
        XCTAssertEqual(InsightsViewModel.hoursChange(1.5), "↑ 1.5h")
        XCTAssertEqual(InsightsViewModel.hoursChange(-2), "↓ 2h")
        XCTAssertEqual(InsightsViewModel.hoursChange(0.01), "±0h")
    }
}

private enum Failure: Error { case boom }

private actor Recorder {
    private(set) var ranges: [InsightsDateRange] = []
    func record(_ range: InsightsDateRange) { ranges.append(range) }
}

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

private func wednesdayClock() throws -> (Date, Calendar) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
    let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 12, hour: 12)))
    return (now, calendar)
}

private func emptyLog() -> LogResult {
    LogResult(from: "2026-05-25", to: "2026-08-12", days: [], total: LogTotal(pomodoros: 0, totalMs: 0))
}

/// Last week (Mon 2026-08-03): pmdr 3h, learning 1h.
private func sampleLog() -> LogResult {
    LogResult(
        from: "2026-05-25",
        to: "2026-08-12",
        days: [
            LogDay(
                date: "2026-08-04",
                groups: [
                    LogGroup(project: "learning", pomodoros: 2, totalMs: 3_600_000),
                    LogGroup(project: "pmdr", pomodoros: 6, totalMs: 10_800_000),
                ],
                total: LogTotal(pomodoros: 8, totalMs: 14_400_000)
            ),
        ],
        total: LogTotal(pomodoros: 8, totalMs: 14_400_000)
    )
}
