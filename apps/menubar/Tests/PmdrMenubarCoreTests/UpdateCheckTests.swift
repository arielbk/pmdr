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
    private let update = AvailableUpdate(version: "0.8.0", command: "npm install -g @pmdr/cli@latest && pmdr app install")

    private func makeModel(_ answers: Answers) -> AppModel {
        AppModel(commands: RecordingCommands(), scheduleTick: { _, _ in {} }, lastProjectReader: { nil },
                 updateReader: { try await answers.next() })
    }

    func test_decodes_what_the_cli_prints() throws {
        let json = #"{"enabled":true,"current":"0.7.0","latest":"0.8.0","updateAvailable":true,"checkedAt":1,"upgradeCommand":"npm install -g @pmdr/cli@latest && pmdr app install"}"#
        XCTAssertEqual(try PmdrClient.decodeAvailableUpdate(from: Data(json.utf8)), update)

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
