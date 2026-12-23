import AppKit
import PmdrMenubarCore
import SwiftUI
import XCTest

/// Opt-in export of the Settings window content for comparison with Paper's
/// Settings · Directions, "B · Sidebar". After scripts/menubar-gen.sh, run from the repository root:
/// PMDR_SNAPSHOT_DIR="$PWD/apps/menubar/.derivedData/bezel" scripts/menubar-test.sh SettingsSnapshotTests
@MainActor
final class SettingsSnapshotTests: XCTestCase {
    private struct NoWrites: ConfigWriting {
        func setConfigValue(key: String, value: String) async throws {}
    }

    func testExportSettings() async throws {
        guard let path = ProcessInfo.processInfo.environment["PMDR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set PMDR_SNAPSHOT_DIR to export Settings screenshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared

        // Match the design's sample: automatic breaks on, Submarine for breaks.
        let suite = "dev.pmdr.settings-snapshot"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defaults.set(true, forKey: "autoStartBreaks")
        defer { defaults.removePersistentDomain(forName: suite) }

        let model = SettingsModel(writer: NoWrites(), loginItem: nil)
        model.load(config: PmdrConfig(focusEndSound: "Glass", breakEndSound: "Submarine"),
                   launchAtLogin: false, shortcuts: .defaults)
        for pane in SettingsPane.allCases {
            try await export(SettingsView(model: model, pane: pane).defaultAppStorage(defaults),
                             to: directory, name: "settings-\(pane)")
        }

        model.record(HotkeySettings.defaults.timer, for: .captureNote)
        try await export(SettingsView(model: model, pane: .shortcuts).defaultAppStorage(defaults),
                         to: directory, name: "settings-shortcuts-conflict")

        model.set(.longBreakEvery, to: 2)
        model.set(.focusMinutes, to: 50)
        model.set(.longBreakMinutes, to: 30)
        try await export(SettingsView(model: model).defaultAppStorage(defaults),
                         to: directory, name: "settings-timer-2x50")

        let failing = SettingsModel(writer: NoWrites(), loginItem: nil, applyShortcuts: { _ in false })
        failing.record(HotkeyShortcut(keyCode: 0, modifiers: HotkeySettings.defaults.timer.modifiers, keyLabel: "A"), for: .timer)
        try await export(SettingsView(model: failing).defaultAppStorage(defaults),
                         to: directory, name: "settings-timer-error")
    }

    func testWindowKeepsItsDesignedSize() {
        let controller = SettingsWindowController(model: SettingsModel(writer: NoWrites(), loginItem: nil))
        controller.window.layoutIfNeeded()
        XCTAssertEqual(controller.window.frame.size, SettingsMetrics.windowSize)
    }

    /// Renders the window chrome too: the snapshot is a real titled window.
    private func export(_ view: some View, to directory: URL, name: String) async throws {
        // Offscreen windows are never key, so switches draw in their inactive gray.
        let host = NSHostingView(rootView: view.environment(\.displayScale, 2))
        host.sizingOptions = []
        let size = SettingsMetrics.windowSize
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.title = "Settings"
        window.applyBezelChrome()
        window.backgroundColor = SettingsPalette.groundNS
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()

        let frameView = try XCTUnwrap(host.superview)
        let bounds = frameView.bounds
        let bitmap = try XCTUnwrap(frameView.bitmapImageRepForCachingDisplay(in: bounds))
        frameView.cacheDisplay(in: bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
