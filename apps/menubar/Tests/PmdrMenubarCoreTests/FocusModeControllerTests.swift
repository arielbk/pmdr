import XCTest
@testable import PmdrMenubarCore

final class RecordingShortcutRunner: ShortcutRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var _runs: [String] = []
    var failing: Set<String> = []

    var runs: [String] { lock.withLock { _runs } }

    func run(named name: String) async throws {
        lock.withLock { _runs.append(name) }
        if failing.contains(name) { throw ShortcutRunnerError.nonZeroExit(code: 1, stderr: "boom") }
    }
}

struct StubFocusStatus: FocusStatusReading {
    var focused: Bool?
    func isFocused() async -> Bool? { focused }
}

private func active(_ phase: Phase) -> Status.Active {
    Status.Active(remainingMs: 60_000, durationMs: 60_000, startedAt: 0, phase: phase, completedFocusBlocks: 0)
}

private let focusRunning = Status.running(active(.focus))
private let focusPaused = Status.paused(active(.focus))
private let breakRunning = Status.running(active(.break))
private let breakWaiting = Status.paused(active(.break))
private let idle = Status.idle()

@MainActor
final class FocusModeControllerTests: XCTestCase {
    private var runner: RecordingShortcutRunner!
    private var names = FocusModeShortcuts(on: "Focus On", off: "Focus Off")

    override func setUp() {
        super.setUp()
        runner = RecordingShortcutRunner()
        names = FocusModeShortcuts(on: "Focus On", off: "Focus Off")
    }

    private func makeController(focused: Bool? = false) -> FocusModeController {
        FocusModeController(runner: runner, focusStatus: StubFocusStatus(focused: focused), shortcuts: { [unowned self] in names })
    }

    func testFocusStartRunsOnShortcut() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        XCTAssertEqual(runner.runs, ["Focus On"])
    }

    func testBreakAndIdleRunOffShortcutOnce() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.update(for: breakWaiting).value
        await controller.update(for: breakRunning).value
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, ["Focus On", "Focus Off"])
    }

    func testRepeatedPollsOfSamePhaseDoNothing() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.update(for: focusRunning).value
        await controller.update(for: focusPaused).value
        XCTAssertEqual(runner.runs, ["Focus On"])
    }

    func testStoppingFocusRunsOff() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, ["Focus On", "Focus Off"])
    }

    func testIdleOrBreakAtLaunchDoesNothing() async {
        let controller = makeController()
        await controller.update(for: idle).value
        await controller.update(for: breakRunning).value
        XCTAssertEqual(runner.runs, [])
    }

    func testDisabledWithoutBothShortcuts() async {
        names = FocusModeShortcuts(on: "Focus On", off: "")
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, [])
    }

    func testFocusTheUserAlreadyHadIsLeftAlone() async {
        let controller = makeController(focused: true)
        await controller.update(for: focusRunning).value
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, [])
    }

    func testUnknownFocusStatusStillTurnsOn() async {
        let controller = makeController(focused: nil)
        await controller.update(for: focusRunning).value
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, ["Focus On", "Focus Off"])
    }

    func testFailedOnShortcutIsNotUndone() async {
        runner.failing = ["Focus On"]
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, ["Focus On"])
    }

    func testOffUsesTheShortcutThatWasPairedWithOn() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        names = FocusModeShortcuts(on: "Other On", off: "Other Off")
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, ["Focus On", "Focus Off"])
    }

    func testStartThenStopBeforeOnRunsDoesNothing() async {
        let controller = makeController()
        controller.update(for: focusRunning)
        await controller.update(for: idle).value
        XCTAssertEqual(runner.runs, [])
    }

    func testReleaseUndoesOwnedFocus() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.release()
        XCTAssertEqual(runner.runs, ["Focus On", "Focus Off"])
    }

    func testReleaseWithoutOwnershipDoesNothing() async {
        let controller = makeController()
        await controller.release()
        XCTAssertEqual(runner.runs, [])
    }

    func testNextFocusAfterBreakTurnsOnAgain() async {
        let controller = makeController()
        await controller.update(for: focusRunning).value
        await controller.update(for: breakRunning).value
        await controller.update(for: focusRunning).value
        XCTAssertEqual(runner.runs, ["Focus On", "Focus Off", "Focus On"])
    }

    func testShortcutsFollowTheEnabledFlag() {
        let defaults = UserDefaults(suiteName: "FocusModeControllerTests")!
        defaults.removePersistentDomain(forName: "FocusModeControllerTests")
        XCTAssertFalse(FocusModeShortcuts.fromUserDefaults(defaults).isEnabled)
        defaults.set(true, forKey: FocusModeShortcuts.userDefaultsEnabledKey)
        XCTAssertEqual(FocusModeShortcuts.fromUserDefaults(defaults), FocusModeShortcuts(on: "pmdr Focus On", off: "pmdr Focus Off"))
    }

    func testMissingListsBundledShortcutsNotYetAdded() {
        XCTAssertEqual(FocusModeShortcuts.missing(from: ["Other", "pmdr Focus On"]), ["pmdr Focus Off"])
        XCTAssertEqual(FocusModeShortcuts.missing(from: ["pmdr Focus Off", "pmdr Focus On"]), [])
    }
}
