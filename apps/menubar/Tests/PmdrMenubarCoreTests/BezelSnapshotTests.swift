import AppKit
import PmdrMenubarCore
import SwiftUI
import XCTest

/// Opt-in exports of the production views for comparison with Bezel · Final.
/// After scripts/menubar-gen.sh, run from the repository root:
/// PMDR_SNAPSHOT_DIR="$PWD/apps/menubar/.derivedData/bezel" scripts/menubar-test.sh BezelSnapshotTests
@MainActor
final class BezelSnapshotTests: XCTestCase {
    func testExportDesignStates() async throws {
        guard let path = ProcessInfo.processInfo.environment["PMDR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set PMDR_SNAPSHOT_DIR to export Bezel screenshots.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared

        let project = "pmdr · menubar"
        let nowMs = 1_700_000_000_000
        func active(_ seconds: Int, phase: Phase = .focus) -> Status.Active {
            let duration = (phase == .focus ? 25 : 5) * 60_000
            let end = nowMs + seconds * 1_000
            let blocks = phase == .focus ? 3 : 4
            return .init(remainingMs: seconds * 1_000, endsAt: end, durationMs: duration,
                         startedAt: end - duration, phase: phase, completedFocusBlocks: blocks,
                         todayFocusBlocks: blocks, project: project)
        }

        let states: [(String, Status)] = [
            ("idle", .idle(todayFocusBlocks: 3)),
            ("focus", .running(active(18 * 60 + 42))),
            ("paused", .paused(active(11 * 60 + 7))),
            ("pending", .paused(active(5 * 60, phase: .break))),
            ("break", .running(active(3 * 60 + 20, phase: .break)))
        ]
        for (name, status) in states {
            let commands = RecordingCommands()
            await commands.set(status: status)
            await commands.set(projects: [.init(name: project, archived: false, createdAt: "2026-01-01")])
            let model = AppModel(
                commands: commands, now: { Date(timeIntervalSince1970: Double(nowMs) / 1_000) },
                scheduleTick: { _, _ in {} }, lastProjectReader: { project }
            )
            try await model.refresh()
            let popover = PopoverView(model: model, actions: .init(open: { _ in }, quit: {}))
                // Offscreen hosts lack the real NSPopover material.
                .background(Color(hex: 0x35383E))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            try await export(popover, to: directory, name: "popover-\(name)", width: 300, height: 395)

            if name == "idle" {
                let updated = AppModel(
                    commands: commands, now: { Date(timeIntervalSince1970: Double(nowMs) / 1_000) },
                    scheduleTick: { _, _ in {} }, lastProjectReader: { project },
                    updateReader: { AvailableUpdate(version: "0.8.0", command: "pmdr update") },
                    updateRunner: {
                        try await Task.sleep(nanoseconds: 1_500_000_000)
                        throw PmdrClientError.nonZeroExit(code: 1, stderr: "offline")
                    }
                )
                try await updated.refresh()
                await updated.refreshAvailableUpdate()
                let row = PopoverView(model: updated, actions: .init(open: { _ in }, quit: {}))
                    .background(Color(hex: 0x35383E))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                try await export(row, to: directory, name: "popover-update", width: 300, height: 433)
                let updating = updated.installUpdate()
                try await export(row, to: directory, name: "popover-updating", width: 300, height: 433)
                await updating.value
                try await export(row, to: directory, name: "popover-update-failed", width: 300, height: 433)

                // Approximate a bright blue selection under the system blur.
                let stress = PopoverView(model: model, actions: .init(open: { _ in }, quit: {}))
                    .background(LinearGradient(colors: [Color(hex: 0x383B41), Color(hex: 0x36619A),
                                                        Color(hex: 0x34363A)], startPoint: .top, endPoint: .bottom))
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                try await export(stress, to: directory, name: "popover-blue", width: 300, height: 395)
            }
            let timer = FloatingTimerState(model: model)
            let floating = FloatingTimerView(state: timer, actions: .init(hide: {}, open: { _ in }, quit: {}))
            try await export(floating, to: directory, name: "floating-\(name)", width: 96, height: 96)
            if name == "focus" {
                timer.isHovered = true
                try await export(floating, to: directory, name: "floating-hover", width: 288, height: 96)
                timer.expandsLeft = true
                try await export(floating, to: directory, name: "floating-hover-left", width: 288, height: 96)
                try await exportNotes(model: model, to: directory)
            }
        }
    }

    private func exportNotes(model: AppModel, to directory: URL) async throws {
        let notes = [
            NoteRecord(text: "Ask Dana when the release is cut", at: 1_000),
            NoteRecord(text: "Idea: stamp notes with the git branch", at: 0)
        ]
        for name in ["empty", "typing", "history"] {
            let state = CapturePanelState(
                onSubmit: { _ in }, notesProvider: { name == "empty" ? [] : notes },
                timeFormatter: { $0.timeIntervalSince1970 > 0 ? "14:05" : "11:32" }
            )
            await state.prepareForShow().value
            if name == "typing" { state.text = "Call the dentist before 5" }
            if name == "history" {
                state.historyContentHeight = 73
                state.toggleHistory()
            }
            try await export(CaptureView(state: state, model: model), to: directory,
                             name: "notes-\(name)", width: 480, height: name == "history" ? 122 : 48)
        }
    }

    // Use AppKit's view cache so native text fields and menus participate too.
    // The window stays offscreen and never takes focus from the user's app.
    private func export(_ view: some View, to directory: URL, name: String,
                        width: CGFloat, height: CGFloat) async throws {
        let bounds = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        let host = NSHostingView(rootView: view.frame(width: width, height: height).environment(\.displayScale, 2))
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        // Allow SwiftUI's initial appearance and preference updates to settle.
        try await Task.sleep(for: .milliseconds(100))
        host.layoutSubtreeIfNeeded()
        if let editor = window.firstResponder as? NSTextView {
            editor.setSelectedRange(NSRange(location: editor.string.utf16.count, length: 0))
        }
        let bitmap = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(width * 2), pixelsHigh: Int(height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        bitmap.size = bounds.size
        host.cacheDisplay(in: bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        try png.write(to: directory.appendingPathComponent("\(name).png"))
    }
}
