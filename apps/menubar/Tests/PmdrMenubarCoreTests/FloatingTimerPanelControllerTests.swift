import AppKit
import SwiftUI
import XCTest
import PmdrMenubarCore

/// Window behaviour of the floating timer's AppKit shell. The content is
/// SwiftUI (checked on screen); its state is covered by `FloatingTimerStateTests`.
@MainActor
final class FloatingTimerPanelControllerTests: XCTestCase {
    private var hideActions: [() -> Void] = []

    /// Screen origin of the puck including its own shadow padding. The clear
    /// room for expansion to the left is not part of the stored position.
    private func puckOrigin(_ controller: FloatingTimerPanelController) -> NSPoint? {
        guard let frame = controller.panel?.frame else { return nil }
        return NSPoint(x: frame.midX - 68, y: frame.minY)
    }

    private func makeController(
        positionStore: FloatingTimerPosition? = nil,
        screenProvider: (() -> NSScreen?)? = nil
    ) -> FloatingTimerPanelController {
        let model = AppModel(
            commands: IdleCommands(),
            scheduleTick: { _, _ in {} },
            lastProjectReader: { nil }
        )
        let store = positionStore ?? FloatingTimerPosition(defaults: makeDefaults())
        let content: FloatingTimerPanelController.MakeContent = { [unowned self] hide in
            self.hideActions.append(hide)
            return AnyView(Color.clear)
        }
        if let screenProvider {
            return FloatingTimerPanelController(
                state: FloatingTimerState(model: model),
                positionStore: store,
                screenProvider: screenProvider,
                makeContent: content
            )
        }
        return FloatingTimerPanelController(
            state: FloatingTimerState(model: model),
            positionStore: store,
            makeContent: content
        )
    }

    // MARK: Position

    func testShowUsesSavedPositionForActiveDisplay() {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = FloatingTimerPosition(defaults: makeDefaults())
        store.record(NSPoint(x: 123, y: 456), for: screen)
        let controller = makeController(positionStore: store, screenProvider: { screen })

        controller.show()

        XCTAssertEqual(puckOrigin(controller), NSPoint(x: 123, y: 456))
    }

    func testHideRecordsCurrentPositionForPanelDisplay() {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = FloatingTimerPosition(defaults: makeDefaults())
        let controller = makeController(positionStore: store, screenProvider: { screen })
        controller.show()
        controller.panel?.setFrameOrigin(NSPoint(x: 333 - 192, y: 444))

        controller.hide()

        XCTAssertEqual(store.position(for: screen), NSPoint(x: 333, y: 444))
    }

    func testShowUsesPositionForCurrentActiveDisplay() {
        let left = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let right = TestScreen(displayID: 200, frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080))
        var activeScreen: NSScreen? = left
        let store = FloatingTimerPosition(defaults: makeDefaults())
        store.record(NSPoint(x: 111, y: 222), for: left)
        store.record(NSPoint(x: 1555, y: 777), for: right)
        let controller = makeController(positionStore: store, screenProvider: { activeScreen })

        controller.show()
        XCTAssertEqual(puckOrigin(controller), NSPoint(x: 111, y: 222))

        controller.hide()
        activeScreen = right
        controller.show()

        XCTAssertEqual(puckOrigin(controller), NSPoint(x: 1555, y: 777))
    }

    func testShowFallsBackToDefaultPositionForActiveDisplayWithoutSavedPosition() {
        let left = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let right = TestScreen(displayID: 200, frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080))
        let store = FloatingTimerPosition(defaults: makeDefaults())
        store.record(NSPoint(x: 111, y: 222), for: left)
        let controller = makeController(positionStore: store, screenProvider: { right })

        controller.show()

        let expected = store.defaultPosition(for: right, windowSize: NSSize(width: 136, height: 136))
        XCTAssertEqual(puckOrigin(controller), expected)
    }

    /// The SwiftUI close button calls the `hide` it was handed, which must
    /// behave like the hotkey: hide and remember where the panel was.
    func testContentHideActionHidesAndRoundTripsPosition() {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = FloatingTimerPosition(defaults: makeDefaults())
        let controller = makeController(positionStore: store, screenProvider: { screen })
        controller.show()
        controller.panel?.setFrameOrigin(NSPoint(x: 222 - 192, y: 333))

        XCTAssertEqual(hideActions.count, 1)
        hideActions.first?()

        XCTAssertEqual(controller.panel?.isVisible, false)
        XCTAssertEqual(store.position(for: screen), NSPoint(x: 222, y: 333))
    }

    // MARK: Window configuration

    func testToggleShowsAndHidesConfiguredFloatingPanel() {
        let controller = makeController()

        controller.toggle()

        guard let panel = controller.panel else {
            XCTFail("Expected toggle to create a panel")
            return
        }
        XCTAssertTrue(panel.isVisible)
        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.isFloatingPanel)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertTrue(panel.collectionBehavior.contains(.stationary))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.isMovableByWindowBackground)
        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor, .clear)
        // SwiftUI draws the shadow; the window server must not.
        XCTAssertFalse(panel.hasShadow)
        XCTAssertFalse(panel.canBecomeKey, "the timer must not steal typing from other apps")
        XCTAssertEqual(
            panel.contentView?.appearance?.name,
            OverlaySurface.standard.appearanceName
        )

        controller.toggle()

        XCTAssertFalse(panel.isVisible)
    }

    func testPanelFrameSizeIncludesShadowMarginAndStaysFixedAcrossHover() {
        let controller = makeController()
        controller.show()
        let frame = controller.panel?.frame

        XCTAssertEqual(frame?.size, FloatingTimerPanelController.defaultPanelSize)
        XCTAssertEqual(
            FloatingTimerPanelController.defaultPanelSize,
            OverlaySurface.standard.panelSize(forVisualSize: FloatingTimerPanelController.visualSize)
        )

        controller.state.isHovered = true
        XCTAssertEqual(controller.panel?.frame, frame)
        controller.state.isHovered = false
        XCTAssertEqual(controller.panel?.frame, frame)
    }

    // MARK: Hover

    func testHoverIsTrackedOverTheVisibleSurfaceOnly() async {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let controller = makeController(screenProvider: { screen })
        controller.show()

        guard let host = controller.panel?.contentView as? FloatingTimerHostingView,
              let area = host.hoverArea
        else {
            XCTFail("Expected the hosting view to track hover")
            return
        }
        let expanded = OverlaySurface.standard.surfaceFrame(forVisualSize: NSSize(width: 288, height: 96))
        let puck = NSRect(x: expanded.maxX - 96, y: expanded.minY, width: 96, height: 96)
        XCTAssertEqual(area.rect, puck)
        XCTAssertTrue(area.options.contains(.activeAlways), "the panel is never key; hover must still track")
        XCTAssertTrue(host.acceptsFirstMouse(for: nil))

        host.onHoverChange?(true)
        XCTAssertTrue(controller.state.isHovered)
        await settleObservation()
        XCTAssertEqual(host.hoverArea?.rect, expanded)
        controller.state.beginAddingProject()
        host.onHoverChange?(false)
        XCTAssertFalse(controller.state.isHovered)
        await settleObservation()
        XCTAssertEqual(host.hoverArea?.rect, expanded)
        controller.state.cancelAddingProject()
        await settleObservation()
        XCTAssertEqual(host.hoverArea?.rect, puck)
    }

    func testPuckStaysAnchoredAcrossHoverAndChangesDirectionDuringDrag() async throws {
        let screen = TestScreen(displayID: 101, frame: NSRect(x: -1440, y: 0, width: 1440, height: 900))
        let store = FloatingTimerPosition(defaults: makeDefaults())
        store.record(NSPoint(x: -1200, y: 300), for: screen)
        let controller = makeController(positionStore: store, screenProvider: { screen })
        controller.show()
        let panel = try XCTUnwrap(controller.panel)
        let host = try XCTUnwrap(panel.contentView as? FloatingTimerHostingView)
        let puck = host.hoverRect
        XCTAssertFalse(controller.state.expandsLeft)
        XCTAssertEqual(puck.midX, panel.frame.width / 2)
        XCTAssertNil(host.hitTest(NSPoint(x: puck.maxX + 80, y: puck.midY)))

        host.onHoverChange?(true)
        await settleObservation()
        XCTAssertEqual(host.hoverRect.minX, puck.minX)
        XCTAssertEqual(host.hoverRect.width, 288)
        XCTAssertEqual(puckOrigin(controller), NSPoint(x: -1200, y: 300))

        panel.setFrameOrigin(NSPoint(x: -160 - 192, y: 320))
        await settleObservation()
        XCTAssertTrue(controller.state.expandsLeft)
        XCTAssertEqual(host.hoverRect.maxX, puck.maxX)
        XCTAssertEqual(host.hoverRect.width, 288)
        host.onHoverChange?(false)
        await settleObservation()
        XCTAssertEqual(host.hoverRect, puck)
        controller.hide()
        XCTAssertEqual(store.position(for: screen), NSPoint(x: -160, y: 320))
        controller.show()
        XCTAssertEqual(puckOrigin(controller), NSPoint(x: -160, y: 320))
        XCTAssertTrue(controller.state.expandsLeft)
    }

    func testRestoreClampsAnOffscreenPuckToTheVisibleDisplay() {
        let screen = TestScreen(displayID: 102, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = FloatingTimerPosition(defaults: makeDefaults())
        store.record(NSPoint(x: 1800, y: -234), for: screen)
        let controller = makeController(positionStore: store, screenProvider: { screen })
        controller.show()
        XCTAssertEqual(puckOrigin(controller), NSPoint(x: 1440 - 136, y: 0))
        XCTAssertTrue(controller.state.expandsLeft)
    }

    func testHideClearsHoverAndNewProjectField() {
        let controller = makeController()
        controller.show()
        controller.state.isHovered = true
        controller.state.beginAddingProject()

        controller.hide()

        XCTAssertFalse(controller.state.isHovered)
        XCTAssertFalse(controller.state.isAddingProject)
    }

    // MARK: Keyability

    func testPanelOnlyAcceptsKeyWhileAddingAProject() async {
        let controller = makeController()
        controller.show()
        guard let panel = controller.panel else {
            XCTFail("Expected show() to create a panel")
            return
        }

        controller.state.beginAddingProject()
        await settleObservation()
        XCTAssertTrue(panel.canBecomeKey)

        controller.state.cancelAddingProject()
        await settleObservation()
        XCTAssertFalse(panel.canBecomeKey)
    }

    // MARK: Helpers

    /// `ObservationLoop` re-runs on the next main-actor turn.
    private func settleObservation() async {
        for _ in 0 ..< 3 { await Task.yield() }
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "FloatingTimerPanelControllerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        return defaults
    }
}

/// A CLI that is always idle and accepts every command.
private struct IdleCommands: PmdrCommanding {
    func status() async throws -> Status { .idle() }
    func start(project: String?, forceUnassigned: Bool) async throws {}
    func pause() async throws {}
    func resume() async throws {}
    func stop() async throws {}
    func setProject(_ name: String?) async throws {}
    func listProjects(includeArchived: Bool) async throws -> [ProjectRecord] { [] }
    func config() async throws -> PmdrConfig { .defaults }
    func note(_ text: String) async throws {}
}

private final class TestScreen: NSScreen {
    private let testDisplayID: CGDirectDisplayID
    private let testFrame: NSRect

    init(displayID: CGDirectDisplayID, frame: NSRect) {
        self.testDisplayID = displayID
        self.testFrame = frame
        super.init()
    }

    override var frame: NSRect {
        testFrame
    }

    override var visibleFrame: NSRect {
        testFrame
    }

    override var deviceDescription: [NSDeviceDescriptionKey: Any] {
        [NSDeviceDescriptionKey("NSScreenNumber"): NSNumber(value: testDisplayID)]
    }
}
