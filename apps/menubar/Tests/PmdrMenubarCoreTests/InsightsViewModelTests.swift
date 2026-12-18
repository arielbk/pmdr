import XCTest
@testable import PmdrMenubarCore

@MainActor
final class InsightsViewModelTests: XCTestCase {
    func test_defaultsToThirtyDayPreset_withFourPresets() {
        let model = InsightsViewModel(loadLog: { _ in makeEmptyLog() })

        XCTAssertEqual(
            InsightsViewModel.RangePreset.allCases.map(\.rawValue),
            ["7 days", "30 days", "90 days", "Custom"]
        )
        XCTAssertEqual(model.preset, .month)
    }

    func test_reload_requestsLatestSevenDays_andRendersSummaryAndProjects() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 8,
            day: 8,
            hour: 12
        )))
        let log = LogResult(
            from: "2026-08-02",
            to: "2026-08-08",
            days: [
                LogDay(
                    date: "2026-08-07",
                    groups: [
                        LogGroup(project: "Deep Work", pomodoros: 2, totalMs: 3_000_000),
                        LogGroup(project: "Admin", pomodoros: 1, totalMs: 1_500_000),
                    ],
                    total: LogTotal(pomodoros: 3, totalMs: 4_500_000)
                ),
                LogDay(
                    date: "2026-08-08",
                    groups: [LogGroup(project: "Deep Work", pomodoros: 1, totalMs: 1_500_000)],
                    total: LogTotal(pomodoros: 1, totalMs: 1_500_000)
                ),
            ],
            total: LogTotal(pomodoros: 4, totalMs: 6_000_000)
        )
        let model = InsightsViewModel(loadLog: { _ in log }, now: { now }, calendar: calendar)

        model.preset = .week
        await model.reload()

        XCTAssertEqual(
            model.lastRequestedRange,
            InsightsDateRange(from: "2026-08-02", to: "2026-08-08")
        )
        XCTAssertEqual(model.summaryValues, ["1h 40m", "4", "2"])
        XCTAssertEqual(model.projectOrder, ["Deep Work", "Admin"])
        XCTAssertEqual(model.report?.days.map { $0.groups.map(\.project) }, [
            [], [], [], [], [], ["Deep Work", "Admin"], ["Deep Work"],
        ])
        XCTAssertEqual(allocationRows(model), [
            "Deep Work|1h 15m|75%",
            "Admin|25m|25%",
        ])

        model.selectedProject = "Deep Work"

        XCTAssertEqual(model.summaryValues, ["1h 15m", "3", "2"])
        XCTAssertEqual(model.projectOrder, ["Deep Work", "Admin"])
        XCTAssertEqual(model.report?.days.map { $0.groups.map(\.project) }, [
            [], [], [], [], [], ["Deep Work"], ["Deep Work"],
        ])
        XCTAssertEqual(allocationRows(model), [
            "Deep Work|1h 15m|75%",
            "Admin|25m|25%",
        ])

        model.selectedProject = "Admin"

        // Color index comes from the range-wide order, not the filtered report.
        XCTAssertEqual(model.colorIndex(for: "Admin"), 1)
        XCTAssertEqual(model.colorIndex(for: "Deep Work"), 0)
    }

    func test_switchingPreset_requestsThirtyDayRange() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 8,
            day: 8,
            hour: 12
        )))
        let log = makeEmptyLog()
        let model = InsightsViewModel(loadLog: { _ in log }, now: { now }, calendar: calendar)

        model.preset = .month
        await model.reload()

        XCTAssertEqual(
            model.lastRequestedRange,
            InsightsDateRange(from: "2026-07-10", to: "2026-08-08")
        )
    }

    func test_defaultReload_requestsThirtyDayRange() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 8,
            day: 8,
            hour: 12
        )))
        let model = InsightsViewModel(
            loadLog: { _ in makeEmptyLog() },
            now: { now },
            calendar: calendar
        )

        await model.reload()

        XCTAssertEqual(
            model.lastRequestedRange,
            InsightsDateRange(from: "2026-07-10", to: "2026-08-08")
        )
    }

    func test_projectMix_exposesTheWholeCompositionAsOneAccessibleGraphic() async {
        let log = LogResult(
            from: "2026-08-02",
            to: "2026-08-08",
            days: [
                LogDay(
                    date: "2026-08-08",
                    groups: [
                        LogGroup(project: "Deep Work", pomodoros: 3, totalMs: 4_500_000),
                        LogGroup(project: "Admin", pomodoros: 1, totalMs: 1_500_000),
                    ],
                    total: LogTotal(pomodoros: 4, totalMs: 6_000_000)
                ),
            ],
            total: LogTotal(pomodoros: 4, totalMs: 6_000_000)
        )
        let model = InsightsViewModel(loadLog: { _ in log })

        await model.reload()

        XCTAssertEqual(
            model.projectMixAccessibilityValue,
            "Deep Work 75%, Admin 25%"
        )
    }

    func test_summaryCards_pairConciseValuesWithDescriptiveLabels() async {
        let range = InsightsDateRange(from: "2026-08-02", to: "2026-08-08")
        let model = InsightsViewModel(loadLog: { _ in
            makeLog(range: range, pomodoros: 2)
        })

        await model.reload()

        XCTAssertEqual(model.summaryValues, ["50m", "2", "1"])
        XCTAssertEqual(
            InsightsViewModel.summaryCaptions,
            ["Focus time", "Sessions", "Active days"]
        )
    }

    func test_customRange_requestsTheSelectedInclusiveDates() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let from = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 1)))
        let to = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 15)))
        let log = makeEmptyLog()
        let model = InsightsViewModel(loadLog: { _ in log }, calendar: calendar)

        model.preset = .custom
        model.customFrom = from
        model.customTo = to
        await model.reload()

        XCTAssertEqual(
            model.lastRequestedRange,
            InsightsDateRange(from: "2026-07-01", to: "2026-07-15")
        )
    }

    func test_emptyRange_surfacesAnEmptyState() async {
        let log = makeEmptyLog()
        let model = InsightsViewModel(loadLog: { _ in log })

        await model.reload()

        XCTAssertEqual(model.statusMessage, "No focus sessions in this range")
        XCTAssertEqual(model.summaryValues, ["0m", "0", "0"])
    }

    func test_loaderFailure_surfacesAnErrorState() async {
        enum LoadFailure: Error { case unavailable }
        let model = InsightsViewModel(loadLog: { _ in throw LoadFailure.unavailable })

        await model.reload()

        XCTAssertEqual(model.statusMessage, "Couldn’t load insights.")
        XCTAssertEqual(model.summaryValues, ["Unable to load", "—", "—"])
    }

    func test_reload_surfacesLoadingStateWhileTheCLIRequestIsInFlight() async {
        let log = makeEmptyLog()
        let model = InsightsViewModel(loadLog: { _ in
            try await Task.sleep(nanoseconds: 100_000_000)
            return log
        })

        let reload = Task { await model.reload() }
        await Task.yield()

        XCTAssertEqual(model.statusMessage, "Loading…")
        await reload.value
    }

    func test_newerRangeSelection_cannotBeOverwrittenByAnOlderSlowResponse() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(
            year: 2026,
            month: 8,
            day: 8,
            hour: 12
        )))
        let thirtyDays = InsightsDateRange(from: "2026-07-10", to: "2026-08-08")
        let slowLog = makeLog(range: thirtyDays, pomodoros: 1)
        let fastLog = makeLog(
            range: InsightsDateRange(from: "2026-08-02", to: "2026-08-08"),
            pomodoros: 2
        )
        let model = InsightsViewModel(loadLog: { range in
            if range == thirtyDays {
                try await Task.sleep(nanoseconds: 100_000_000)
                return slowLog
            }
            return fastLog
        }, now: { now }, calendar: calendar)

        let initialReload = model.load()
        while model.lastRequestedRange == nil { await Task.yield() }
        model.preset = .week
        await model.loadTask?.value
        await initialReload.value

        XCTAssertEqual(model.summaryValues, ["50m", "2", "1"])
    }

    func test_changingPreset_schedulesOneReloadForTheNewRange() async throws {
        let (now, calendar) = try fixedClock()
        let recorder = RangeRecorder()
        let model = InsightsViewModel(loadLog: { range in
            await recorder.record(range)
            return makeEmptyLog()
        }, now: { now }, calendar: calendar)

        await model.load().value
        model.preset = .week
        await model.loadTask?.value

        let ranges = await recorder.ranges
        XCTAssertEqual(ranges, [
            InsightsDateRange(from: "2026-07-10", to: "2026-08-08"),
            InsightsDateRange(from: "2026-08-02", to: "2026-08-08"),
        ])
    }

    func test_firstOpen_loadsExactlyOnce() async throws {
        let (now, calendar) = try fixedClock()
        let recorder = RangeRecorder()
        let model = InsightsViewModel(loadLog: { range in
            await recorder.record(range)
            return makeEmptyLog()
        }, now: { now }, calendar: calendar)

        await model.load().value

        let count = await recorder.ranges.count
        XCTAssertEqual(count, 1)
    }

    func test_editingCustomDates_doesNotReloadUnlessCustomIsSelected() async throws {
        let (now, calendar) = try fixedClock()
        let recorder = RangeRecorder()
        let model = InsightsViewModel(loadLog: { range in
            await recorder.record(range)
            return makeEmptyLog()
        }, now: { now }, calendar: calendar)
        await model.load().value

        model.customFrom = try XCTUnwrap(calendar.date(byAdding: .day, value: -20, to: now))
        await model.loadTask?.value

        let count = await recorder.ranges.count
        XCTAssertEqual(count, 1)
    }

    func test_customRange_withCrossedDates_requestsAnOrderedRange() async throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let model = InsightsViewModel(loadLog: { _ in makeEmptyLog() }, calendar: calendar)

        model.preset = .custom
        model.customFrom = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 15)))
        model.customTo = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 7, day: 1)))

        XCTAssertEqual(model.currentRange(), InsightsDateRange(from: "2026-07-01", to: "2026-07-15"))
    }

    func test_reloadOverExistingData_keepsTheChartAndFlagsRefreshing() async {
        let range = InsightsDateRange(from: "2026-08-02", to: "2026-08-08")
        let gate = AsyncGate()
        let calls = RangeRecorder()
        let model = InsightsViewModel(loadLog: { requested in
            await calls.record(requested)
            if await calls.ranges.count > 1 { await gate.wait() }
            return makeLog(range: range, pomodoros: 2)
        })
        await model.load().value

        let second = model.load()
        while await calls.ranges.count < 2 { await Task.yield() }

        XCTAssertNil(model.statusMessage)
        XCTAssertTrue(model.isRefreshing)
        XCTAssertEqual(model.summaryValues, ["50m", "2", "1"])

        await gate.open()
        await second.value
        XCTAssertFalse(model.isRefreshing)
    }

    func test_failureAfterSuccess_clearsStaleDataAndOffersRetry() async {
        enum LoadFailure: Error { case unavailable }
        let range = InsightsDateRange(from: "2026-08-02", to: "2026-08-08")
        let calls = RangeRecorder()
        let model = InsightsViewModel(loadLog: { requested in
            await calls.record(requested)
            if await calls.ranges.count > 1 { throw LoadFailure.unavailable }
            return makeLog(range: range, pomodoros: 2)
        })
        await model.load().value
        XCTAssertFalse(model.canRetry)

        await model.load().value

        XCTAssertTrue(model.canRetry)
        XCTAssertNil(model.report)
        XCTAssertFalse(model.hasProjectMix)
        XCTAssertEqual(model.statusMessage, "Couldn’t load insights.")
    }

    func test_selectedProjectMissingFromNewRange_resetsToAllProjects() async {
        let range = InsightsDateRange(from: "2026-08-02", to: "2026-08-08")
        let calls = RangeRecorder()
        let model = InsightsViewModel(loadLog: { requested in
            await calls.record(requested)
            if await calls.ranges.count > 1 { return makeEmptyLog() }
            return makeLog(range: range, pomodoros: 2)
        })
        await model.load().value
        model.selectedProject = "Deep Work"

        await model.load().value

        XCTAssertNil(model.selectedProject)
    }

    func test_filteringByProject_doesNotRefetch() async {
        let range = InsightsDateRange(from: "2026-08-02", to: "2026-08-08")
        let calls = RangeRecorder()
        let model = InsightsViewModel(loadLog: { requested in
            await calls.record(requested)
            return makeLog(range: range, pomodoros: 2)
        })
        await model.load().value

        model.selectedProject = "Deep Work"
        model.selectedProject = nil

        let count = await calls.ranges.count
        XCTAssertEqual(count, 1)
    }

    func test_barSegments_stackInRangeWideOrder_andDayDetailSummarisesADay() async throws {
        let (now, calendar) = try fixedClock()
        let log = LogResult(
            from: "2026-08-07",
            to: "2026-08-08",
            days: [
                LogDay(
                    date: "2026-08-07",
                    groups: [
                        LogGroup(project: "Admin", pomodoros: 1, totalMs: 1_500_000),
                        LogGroup(project: "Deep Work", pomodoros: 2, totalMs: 3_000_000),
                    ],
                    total: LogTotal(pomodoros: 3, totalMs: 4_500_000)
                ),
            ],
            total: LogTotal(pomodoros: 3, totalMs: 4_500_000)
        )
        let model = InsightsViewModel(loadLog: { _ in log }, now: { now }, calendar: calendar)
        await model.load().value

        XCTAssertEqual(model.barSegments.map(\.project), ["Deep Work", "Admin"])
        XCTAssertEqual(model.barSegments.map(\.colorIndex), [0, 1])
        XCTAssertEqual(model.barSegments.map(\.minutes), [50, 25])

        let day = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 7, hour: 15)))
        let detail = try XCTUnwrap(model.dayDetail(at: day))
        XCTAssertEqual(detail.total, "1h 15m")
        XCTAssertEqual(detail.sessions, "3 sessions")

        let emptyDay = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 8, hour: 9)))
        XCTAssertEqual(model.dayDetail(at: emptyDay)?.total, "0m")
        XCTAssertNil(model.dayDetail(at: now.addingTimeInterval(86_400 * 3)))

        model.selectedProject = "Admin"
        XCTAssertEqual(model.barSegments.map(\.colorIndex), [1], "filtering keeps Admin's color")
        XCTAssertNotNil(model.dayDomain)
    }

}

@MainActor
private func allocationRows(_ model: InsightsViewModel) -> [String] {
    (model.allProjectsReport?.projects ?? []).map {
        "\($0.project)|\(InsightsViewModel.duration($0.totalMs))|\(InsightsViewModel.percent($0.share))"
    }
}

private func makeEmptyLog() -> LogResult {
    LogResult(
        from: "2026-08-02",
        to: "2026-08-08",
        days: [],
        total: LogTotal(pomodoros: 0, totalMs: 0)
    )
}

private func makeLog(range: InsightsDateRange, pomodoros: Int) -> LogResult {
    let totalMs = pomodoros * 1_500_000
    return LogResult(
        from: range.from,
        to: range.to,
        days: [
            LogDay(
                date: range.to,
                groups: [LogGroup(project: "Deep Work", pomodoros: pomodoros, totalMs: totalMs)],
                total: LogTotal(pomodoros: pomodoros, totalMs: totalMs)
            ),
        ],
        total: LogTotal(pomodoros: pomodoros, totalMs: totalMs)
    )
}

private func fixedClock() throws -> (Date, Calendar) {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
    let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 8, day: 8, hour: 12)))
    return (now, calendar)
}

private actor RangeRecorder {
    private(set) var ranges: [InsightsDateRange] = []
    func record(_ range: InsightsDateRange) { ranges.append(range) }
}

private actor AsyncGate {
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
