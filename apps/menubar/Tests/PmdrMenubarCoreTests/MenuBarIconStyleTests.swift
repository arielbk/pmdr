import AppKit
import XCTest
@testable import PmdrMenubarCore

final class MenuBarIconStyleTests: XCTestCase {
    private func active(phase: Phase) -> Status.Active {
        Status.Active(
            remainingMs: 300_000,
            durationMs: 300_000,
            startedAt: 0,
            phase: phase,
            completedFocusBlocks: 0
        )
    }

    func test_idle_has_no_phase() {
        XCTAssertNil(MenuBarIconStyle(status: .idle()).phase)
    }

    func test_pausing_preserves_the_phase() {
        for phase in [Phase.focus, .break] {
            XCTAssertEqual(MenuBarIconStyle(status: .running(active(phase: phase))).phase, phase)
            XCTAssertEqual(MenuBarIconStyle(status: .paused(active(phase: phase))).phase, phase)
        }
    }

    func test_menu_icons_are_monochrome_templates_at_menu_bar_size() {
        for status in [Status.idle(), .running(active(phase: .focus)),
                       .running(active(phase: .break)), .paused(active(phase: .focus))] {
            let image = BrandIcon.templateImage(MenuBarIconStyle(status: status), remaining: 0.75)
            XCTAssertTrue(image.isTemplate)
            XCTAssertEqual(image.size, NSSize(width: 16, height: 16))
            XCTAssertNotNil(image.tiffRepresentation)
        }
    }

    // MARK: - isDimmed

    func test_paused_is_dimmed_in_either_phase() {
        XCTAssertTrue(MenuBarIconStyle(status: .paused(active(phase: .focus))).isDimmed)
        XCTAssertTrue(MenuBarIconStyle(status: .paused(active(phase: .break))).isDimmed)
    }

    func test_running_is_not_dimmed() {
        XCTAssertFalse(MenuBarIconStyle(status: .running(active(phase: .focus))).isDimmed)
        XCTAssertFalse(MenuBarIconStyle(status: .running(active(phase: .break))).isDimmed)
    }

    func test_idle_is_not_dimmed() {
        // Idle already reads as inactive by showing no countdown at all, so the
        // mark stays at full strength and remains a crisp click target.
        XCTAssertFalse(MenuBarIconStyle(status: .idle()).isDimmed)
    }

    // MARK: - accessibilityLabel

    func test_accessibility_label_names_the_phase() {
        XCTAssertEqual(
            MenuBarIconStyle(status: .running(active(phase: .focus))).accessibilityLabel,
            "pmdr — focus"
        )
        XCTAssertEqual(
            MenuBarIconStyle(status: .running(active(phase: .break))).accessibilityLabel,
            "pmdr — break"
        )
    }

    func test_accessibility_label_says_paused() {
        XCTAssertEqual(
            MenuBarIconStyle(status: .paused(active(phase: .focus))).accessibilityLabel,
            "pmdr — focus, paused"
        )
    }

    func test_accessibility_label_idle() {
        XCTAssertEqual(MenuBarIconStyle(status: .idle()).accessibilityLabel, "pmdr — idle")
    }

    // MARK: - all four active states are distinguishable

    func test_the_four_active_states_are_pairwise_distinct() {
        let styles = [
            MenuBarIconStyle(status: .running(active(phase: .focus))),
            MenuBarIconStyle(status: .running(active(phase: .break))),
            MenuBarIconStyle(status: .paused(active(phase: .focus))),
            MenuBarIconStyle(status: .paused(active(phase: .break))),
        ]
        XCTAssertEqual(Set(styles).count, 4)
    }
}
