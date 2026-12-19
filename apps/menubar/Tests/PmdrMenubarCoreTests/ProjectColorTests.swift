import XCTest
@testable import PmdrMenubarCore

final class ProjectColorTests: XCTestCase {
    func test_ids_match_the_cli_palette_in_order() {
        XCTAssertEqual(
            ProjectColorID.allCases.map(\.rawValue),
            ["amber", "moon", "sage", "rose", "violet", "clay", "teal", "slate"]
        )
    }

    func test_resolved_prefers_a_valid_stored_id() {
        XCTAssertEqual(ProjectColorID.resolved(stored: "teal", projectName: "pmdr"), .teal)
        XCTAssertEqual(ProjectColorID.resolved(stored: "TEAL", projectName: "pmdr"), .teal)
    }

    func test_resolved_falls_back_to_a_stable_pick_per_name() {
        let fallback = ProjectColorID.resolved(stored: nil, projectName: "pmdr")
        XCTAssertEqual(ProjectColorID.resolved(stored: "neon", projectName: "pmdr"), fallback)
        XCTAssertEqual(ProjectColorID.resolved(stored: nil, projectName: "pmdr"), fallback, "deterministic")
        XCTAssertEqual(ProjectColorID.resolved(stored: nil, projectName: "PMDR"), fallback, "case-insensitive")
    }

    func test_record_exposes_its_resolved_colour() {
        let record = ProjectRecord(name: "pmdr", archived: false, createdAt: "x", color: "rose")
        XCTAssertEqual(record.colorID, .rose)
    }
}
