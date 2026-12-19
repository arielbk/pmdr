import AppKit
import PmdrMenubarCore
import SwiftUI
import XCTest

/// Opt-in exports of the Projects and Insights windows, plus the popover and
/// floating timer showing a project colour, for comparison with Paper's
/// "Bezel · Windows" third row. After scripts/menubar-gen.sh, run from the
/// repository root:
/// PMDR_SNAPSHOT_DIR="$PWD/apps/menubar/.derivedData/windows" scripts/menubar-test.sh WindowsSnapshotTests
@MainActor
final class WindowsSnapshotTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        guard let path = ProcessInfo.processInfo.environment["PMDR_SNAPSHOT_DIR"], !path.isEmpty else {
            throw XCTSkip("Set PMDR_SNAPSHOT_DIR to export window screenshots.")
        }
        directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        _ = NSApplication.shared
    }

    func testExportProjects() async throws {
        let model = ProjectsViewModel(
            client: SampleProjects(Sample.projects),
            loadLog: { range in Sample.monthLog(range) },
            now: { Sample.now },
            calendar: Sample.calendar
        )
        await model.refresh()
        await model.select("pmdr")
        let view = ManageProjectsView(model: model)
            .overlay(alignment: .topLeading) { TrafficLights().padding(.leading, 18).padding(.top, 18) }
        try await export(view, name: "projects", width: 560, height: 400)

        await model.select("thesis")
        try await export(view, name: "projects-archived", width: 560, height: 400)
    }

    func testExportInsights() async throws {
        let colors = Dictionary(uniqueKeysWithValues: Sample.projects.map { ($0.name, $0.colorID) })
        let colorFor: (String) -> ProjectColorID = { colors[$0] ?? .slate }
        for mode in InsightsValueMode.allCases {
            let model = InsightsViewModel(loadLog: { Sample.log($0) }, now: { Sample.now }, calendar: Sample.calendar)
            await model.loadWeekly().value
            model.valueMode = mode
            let view = InsightsView(model: model, colorFor: colorFor, hoveredWeek: 10)
                .overlay(alignment: .topLeading) { TrafficLights(zoom: true).padding(.leading, 18).padding(.top, 20) }
            try await export(view, name: "insights-\(mode.rawValue.lowercased())", width: 760, height: 656)
        }
        let sixMonths = InsightsViewModel(loadLog: { Sample.log($0) }, now: { Sample.now }, calendar: Sample.calendar)
        sixMonths.weekRange = .sixMonths
        await sixMonths.loadWeekly().value
        try await export(InsightsView(model: sixMonths, colorFor: colorFor), name: "insights-6-months",
                         width: 760, height: 656)
    }

    func testExportProjectColourInPopoverAndFloatingTimer() async throws {
        let nowMs = 1_700_000_000_000
        let duration = 25 * 60_000
        let end = nowMs + (18 * 60 + 42) * 1_000
        let active = Status.Active(remainingMs: (18 * 60 + 42) * 1_000, endsAt: end, durationMs: duration,
                                   startedAt: end - duration, phase: .focus, completedFocusBlocks: 3,
                                   todayFocusBlocks: 3, project: "pmdr")
        let commands = RecordingCommands()
        await commands.set(status: .running(active))
        await commands.set(projects: Sample.projects)
        let model = AppModel(
            commands: commands, now: { Date(timeIntervalSince1970: Double(nowMs) / 1_000) },
            scheduleTick: { _, _ in {} }, lastProjectReader: { "pmdr" }
        )
        try await model.refresh()

        let popover = PopoverView(model: model, actions: .init(open: { _ in }, quit: {}))
            .background(Color(hex: 0x35383E))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        try await export(popover, name: "popover-project-colour", width: 300, height: 395)

        let timer = FloatingTimerState(model: model)
        timer.isHovered = true
        let floating = FloatingTimerView(state: timer, actions: .init(hide: {}, open: { _ in }, quit: {}))
        try await export(floating, name: "floating-project-colour", width: 288, height: 96)
    }

    // Use AppKit's view cache so native controls participate too. The window
    // stays offscreen and never takes focus from the user's app.
    private func export(_ view: some View, name: String, width: CGFloat, height: CGFloat) async throws {
        let bounds = NSRect(x: 0, y: 0, width: width, height: height)
        let window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        let host = NSHostingView(rootView: view.frame(width: width, height: height).environment(\.displayScale, 2))
        window.contentView = host
        defer { window.contentView = nil }
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.layoutSubtreeIfNeeded()
        window.makeFirstResponder(nil)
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

/// Stand-in for the window's real traffic lights, which offscreen exports lack.
private struct TrafficLights: View {
    var zoom = false

    var body: some View {
        HStack(spacing: 8) {
            Circle().fill(Color(hex: 0xFF5F57))
            Circle().fill(Color(hex: 0xFEBC2E))
            Circle().fill(Color(hex: zoom ? 0x28C840 : 0x3A3C42))
        }
        .frame(width: 52, height: 12)
    }
}

/// Paper's sample: four active projects and an archived one, twelve weeks
/// ending Wednesday 17 Dec 2025 (the week of 15 Dec is "Now").
private enum Sample {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    static let now = calendar.date(from: DateComponents(year: 2025, month: 12, day: 17, hour: 15))!

    static let projects = [
        ProjectRecord(name: "learning", archived: false, createdAt: "2025-01-01", color: "amber"),
        ProjectRecord(name: "pmdr", archived: false, createdAt: "2025-01-01", color: "moon"),
        ProjectRecord(name: "Equinox", archived: false, createdAt: "2025-01-01", color: "violet"),
        ProjectRecord(name: "SPAJKI", archived: false, createdAt: "2025-01-01", color: "sage"),
        ProjectRecord(name: "thesis", archived: true, createdAt: "2025-01-01", color: "slate"),
    ]

    /// Hours per week from 29 Sep: learning, pmdr, Equinox, SPAJKI.
    static let weeks: [[Double]] = [
        [5.5, 2, 9, 4], [7, 2, 8, 5], [8, 3, 7, 4], [9, 4, 6, 3],
        [7, 6, 5, 2], [5, 9, 4, 2], [4, 11, 4, 1], [6, 10, 5, 1],
        [8, 8, 6, 2], [9, 9, 5, 1], [8, 11, 4, 2], [6, 8, 3, 2],
    ]

    /// December so far, as Paper's "31h 15m this month".
    static func monthLog(_ range: InsightsDateRange) -> LogResult {
        let pmdr = LogGroup(project: "pmdr", pomodoros: 75, totalMs: 112_500_000)
        let total = LogTotal(pomodoros: 75, totalMs: 112_500_000)
        return LogResult(from: range.from, to: range.to,
                         days: [LogDay(date: range.from, groups: [pmdr], total: total)], total: total)
    }

    static func log(_ range: InsightsDateRange) -> LogResult {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let first = calendar.date(from: DateComponents(year: 2025, month: 9, day: 29))!
        let names = ["learning", "pmdr", "Equinox", "SPAJKI"]
        var days: [LogDay] = weeks.enumerated().map { index, hours in
            let date = calendar.date(byAdding: .weekOfYear, value: index, to: first)!
            let groups = zip(names, hours).map { LogGroup(project: $0, pomodoros: Int($1 * 2), totalMs: Int($1 * 3_600_000)) }
            return LogDay(date: formatter.string(from: date), groups: groups,
                          total: LogTotal(pomodoros: groups.reduce(0) { $0 + $1.pomodoros },
                                          totalMs: groups.reduce(0) { $0 + $1.totalMs }))
        }
        days = days.filter { $0.date >= range.from && $0.date <= range.to }
        let total = days.reduce(0) { $0 + $1.total.totalMs }
        return LogResult(from: range.from, to: range.to, days: days, total: LogTotal(pomodoros: 0, totalMs: total))
    }
}

private actor SampleProjects: ProjectManaging {
    private var store: [ProjectRecord]
    init(_ projects: [ProjectRecord]) { store = projects }
    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord] { store }
    func addProject(_ name: String) async throws {}
    func renameProject(_ oldName: String, to newName: String) async throws {}
    func archiveProject(_ name: String) async throws {}
    func unarchiveProject(_ name: String) async throws {}
    func setProjectColor(_ name: String, to color: String?) async throws {}
}
