import Observation
import XCTest
@testable import PmdrMenubarCore

@MainActor
@Observable
private final class Box {
    var value = 0
    var other = 0
}

@MainActor
final class ObservationLoopTests: XCTestCase {
    private func settle() async {
        for _ in 0..<5 { await Task.yield() }
    }

    func test_runs_immediately_and_again_after_a_read_property_changes() async {
        let box = Box()
        var seen: [Int] = []
        let loop = ObservationLoop { seen.append(box.value) }
        XCTAssertEqual(seen, [0])

        box.value = 1
        await settle()
        box.value = 2
        await settle()

        XCTAssertEqual(seen, [0, 1, 2])
        withExtendedLifetime(loop) {}
    }

    func test_ignores_properties_the_body_did_not_read() async {
        let box = Box()
        var runs = 0
        let loop = ObservationLoop { _ = box.value; runs += 1 }

        box.other = 5
        await settle()

        XCTAssertEqual(runs, 1)
        withExtendedLifetime(loop) {}
    }

    func test_cancel_stops_further_runs() async {
        let box = Box()
        var runs = 0
        let loop = ObservationLoop { _ = box.value; runs += 1 }
        loop.cancel()

        box.value = 1
        await settle()

        XCTAssertEqual(runs, 1)
    }
}
