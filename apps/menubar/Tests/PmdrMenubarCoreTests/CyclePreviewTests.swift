import XCTest
@testable import PmdrMenubarCore

final class CyclePreviewTests: XCTestCase {
    private let defaults = CyclePreview(focusMinutes: 25, shortBreakMinutes: 5,
                                        longBreakMinutes: 15, longBreakEvery: 4)

    func test_a_cycle_alternates_focus_and_short_breaks_then_ends_on_the_long_break() {
        XCTAssertEqual(defaults.segments, [
            .init(kind: .focus, minutes: 25), .init(kind: .shortBreak, minutes: 5),
            .init(kind: .focus, minutes: 25), .init(kind: .shortBreak, minutes: 5),
            .init(kind: .focus, minutes: 25), .init(kind: .shortBreak, minutes: 5),
            .init(kind: .focus, minutes: 25), .init(kind: .longBreak, minutes: 15),
        ])
    }

    func test_a_long_break_after_every_block_has_no_short_breaks() {
        let cycle = CyclePreview(focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 20, longBreakEvery: 1)
        XCTAssertEqual(cycle.segments, [.init(kind: .focus, minutes: 50), .init(kind: .longBreak, minutes: 20)])
    }

    func test_total_and_summary_describe_the_whole_cycle() {
        XCTAssertEqual(defaults.totalMinutes, 130)
        XCTAssertEqual(defaults.totalText, "2h 10m")
        XCTAssertEqual(defaults.summary, "One cycle: 4 focus blocks, then a long break")

        let single = CyclePreview(focusMinutes: 30, shortBreakMinutes: 5, longBreakMinutes: 15, longBreakEvery: 1)
        XCTAssertEqual(single.totalText, "45m")
        XCTAssertEqual(single.summary, "One cycle: 1 focus block, then a long break")

        let even = CyclePreview(focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 10, longBreakEvery: 2)
        XCTAssertEqual(even.totalText, "2h")
    }

    func test_widths_are_proportional_to_minutes_and_fill_the_strip_less_gaps() {
        let widths = defaults.widths(in: 400, gap: 2)
        XCTAssertEqual(widths.count, 8)
        XCTAssertEqual(widths.reduce(0, +), 400 - 7 * 2, accuracy: 0.001)
        XCTAssertEqual(widths[0] / widths[1], 5, accuracy: 0.001)
        XCTAssertEqual(widths[7] / widths[1], 3, accuracy: 0.001)
    }

    func test_widths_never_go_negative_in_a_strip_narrower_than_its_gaps() {
        XCTAssertEqual(defaults.widths(in: 4, gap: 2), Array(repeating: 0, count: 8))
    }

    func test_reads_the_settings_values() {
        var values = SettingsValues(config: .defaults)
        values[.longBreakEvery] = 2
        values[.focusMinutes] = 40
        let cycle = CyclePreview(values: values)
        XCTAssertEqual(cycle.segments.map(\.minutes),
                       [40, values[.shortBreakMinutes], 40, values[.longBreakMinutes]])
    }
}
