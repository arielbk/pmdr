import XCTest
@testable import PmdrMenubarCore

private struct Offline: Error {}

/// Hands out scripted answers to `updateReader`, repeating the last one.
private actor Answers {
    private var queue: [Result<AvailableUpdate?, Error>]
    private(set) var asked = 0
    init(_ queue: [Result<AvailableUpdate?, Error>]) { self.queue = queue }
    func next() throws -> AvailableUpdate? {
        asked += 1
        return try (queue.count > 1 ? queue.removeFirst() : queue[0]).get()
    }
}

private final class Writes: ConfigWriting, @unchecked Sendable {
    private(set) var all: [String] = []
    func setConfigValue(key: String, value: String) async throws { all.append("\(key)=\(value)") }
}

@MainActor
final class UpdateCheckTests: XCTestCase {
    private let update = AvailableUpdate(version: "0.8.0", command: "pmdr update")

    private func makeModel(
        _ answers: Answers, run: (@Sendable () async throws -> Void)? = nil
    ) -> AppModel {
        AppModel(commands: RecordingCommands(), scheduleTick: { _, _ in {} }, lastProjectReader: { nil },
                 updateReader: { try await answers.next() }, updateRunner: run)
    }

    func test_decodes_what_the_cli_prints() throws {
        let json = #"{"enabled":true,"current":"0.7.0","latest":"0.8.0","updateAvailable":true,"checkedAt":1,"updateVersion":"0.8.0","upgradeCommand":"pmdr update","automatic":true}"#
        XCTAssertEqual(try PmdrClient.decodeAvailableUpdate(from: Data(json.utf8)), update)

        // Only the app is behind, and the server hasn't been asked yet.
        let app = #"{"enabled":true,"current":"0.8.0","latest":null,"updateAvailable":true,"checkedAt":null,"updateVersion":"0.8.0","upgradeCommand":"pmdr update","automatic":true}"#
        XCTAssertEqual(try PmdrClient.decodeAvailableUpdate(from: Data(app.utf8)), update)

        // pmdr 0.8.0, which had no `pmdr update`.
        let old = #"{"enabled":true,"current":"0.7.0","latest":"0.8.0","updateAvailable":true,"checkedAt":1,"upgradeCommand":"npm i"}"#
        XCTAssertEqual(
            try PmdrClient.decodeAvailableUpdate(from: Data(old.utf8)),
            AvailableUpdate(version: "0.8.0", command: "npm i", isAutomatic: false)
        )

        let off = #"{"enabled":false,"current":"0.7.0","latest":null,"updateAvailable":false,"checkedAt":null,"upgradeCommand":"x"}"#
        XCTAssertNil(try PmdrClient.decodeAvailableUpdate(from: Data(off.utf8)))
    }

    func test_shows_an_update_and_drops_it_once_installed() async {
        let model = makeModel(Answers([.success(update), .success(nil)]))
        await model.refreshAvailableUpdate()
        XCTAssertEqual(model.availableUpdate, update)
        await model.refreshAvailableUpdate()
        XCTAssertNil(model.availableUpdate)
    }

    func test_a_failed_check_is_not_shown_and_keeps_the_known_update() async {
        let model = makeModel(Answers([.success(update), .failure(Offline())]))
        await model.refreshAvailableUpdate()
        await model.refreshAvailableUpdate()
        XCTAssertEqual(model.availableUpdate, update)
        XCTAssertNil(model.lastError)
    }

    func test_turning_checks_off_hides_the_update() async {
        let model = makeModel(Answers([.success(update)]))
        await model.refreshAvailableUpdate()
        model.applyConfig(PmdrConfig(updateCheck: false))
        XCTAssertNil(model.availableUpdate)
        await model.refreshAvailableUpdate()
        XCTAssertNil(model.availableUpdate)
    }

    func test_updating_shows_progress_and_clears_the_row() async {
        let model = makeModel(Answers([.success(update), .success(nil)]), run: {})
        await model.refreshAvailableUpdate()
        let task = model.installUpdate()
        XCTAssertEqual(model.updateProgress, .updating)
        await task.value
        XCTAssertEqual(model.updateProgress, .idle)
        XCTAssertNil(model.availableUpdate)
    }

    func test_a_second_click_does_not_update_twice() async {
        let runs = Answers([.success(nil)])
        let model = makeModel(Answers([.success(update)]), run: { _ = try await runs.next() })
        await model.refreshAvailableUpdate()
        let first = model.installUpdate()
        await model.installUpdate().value
        await first.value
        let count = await runs.asked
        XCTAssertEqual(count, 1)
    }

    func test_a_failed_update_says_why_and_can_be_retried() async {
        let model = makeModel(Answers([.success(update)]), run: {
            throw PmdrClientError.nonZeroExit(code: 1, stderr: "npm couldn't update pmdr.\n")
        })
        await model.refreshAvailableUpdate()
        await model.installUpdate().value
        XCTAssertEqual(model.updateProgress, .failed("npm couldn't update pmdr."))
        XCTAssertEqual(model.availableUpdate, update)
        XCTAssertNil(model.lastError)
    }

    func test_never_runs_an_update_pmdr_cannot_do_itself() async {
        let runs = Answers([.success(nil)])
        let manual = AvailableUpdate(version: "0.8.0", command: "npm i", isAutomatic: false)
        let model = makeModel(Answers([.success(manual)]), run: { _ = try await runs.next() })
        await model.refreshAvailableUpdate()
        await model.installUpdate().value
        let count = await runs.asked
        XCTAssertEqual(count, 0)
        XCTAssertEqual(model.updateProgress, .idle)
    }

    func test_the_switch_writes_at_once_and_restore_defaults_leaves_it_off() async {
        let writes = Writes()
        let settings = SettingsModel(writer: writes, loginItem: nil)
        settings.setUpdateCheck(false)
        await settings.pendingWrites?.value
        XCTAssertEqual(writes.all, ["updateCheck=off"])
        XCTAssertTrue(settings.isAtDefaults)

        settings.set(.focusMinutes, to: 50)
        settings.restoreDefaults()
        await settings.pendingWrites?.value
        XCTAssertFalse(settings.values.updateCheck)
        XCTAssertEqual(writes.all, ["updateCheck=off"])
    }
}
