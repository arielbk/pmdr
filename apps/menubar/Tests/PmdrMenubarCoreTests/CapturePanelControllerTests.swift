import AppKit
import PmdrMenubarCore
import XCTest

/// Window behaviour of the capture panel shell. Submit / cancel / history
/// logic is covered by `CapturePanelStateTests`; the SwiftUI content is
/// checked manually.
@MainActor
final class CapturePanelControllerTests: XCTestCase {
    // MARK: - Window

    func testShowCreatesABorderlessFloatingKeyablePanelOnEverySpace() {
        let controller = makeController()

        controller.show()

        guard let panel = controller.panel else {
            XCTFail("Expected show() to create a panel")
            return
        }
        XCTAssertTrue(panel.isVisible)
        XCTAssertTrue(panel.styleMask.contains(.borderless))
        XCTAssertTrue(panel.isFloatingPanel)
        XCTAssertEqual(panel.level, .floating)
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertTrue(panel.collectionBehavior.contains(.canJoinAllSpaces))
        XCTAssertTrue(panel.collectionBehavior.contains(.fullScreenAuxiliary))
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertTrue(panel.isMovableByWindowBackground)
    }

    func testPanelIsClearSoOnlyTheSurfaceIsVisibleAndClickable() {
        let controller = makeController()

        controller.show()

        guard let panel = controller.panel else {
            XCTFail("Expected a panel")
            return
        }
        XCTAssertFalse(panel.isOpaque)
        XCTAssertEqual(panel.backgroundColor, .clear)
        XCTAssertFalse(panel.hasShadow, "SwiftUI draws the shadow so it follows the animated surface")
        XCTAssertFalse(
            panel.ignoresMouseEvents,
            "left unset so the window server passes clicks on transparent pixels through"
        )
    }

    func testCollapsedPanelIsTheInputRowPlusShadowMargin() {
        let controller = makeController()

        controller.show()

        XCTAssertEqual(
            controller.panel?.frame.size,
            OverlaySurface.standard.panelSize(forVisualSize: NSSize(width: 480, height: 48))
        )
    }

    func testToggleShowsThenHides() {
        let controller = makeController()

        controller.toggle()
        XCTAssertEqual(controller.panel?.isVisible, true)

        controller.toggle()
        XCTAssertEqual(controller.panel?.isVisible, false)
    }

    func testShowResetsTheDraftAndCollapsesHistory() async {
        let state = makeState(notes: 3)
        let controller = makeController(state: state)
        controller.show()
        await state.prepareForShow().value
        state.text = "left over"
        state.toggleHistory()

        controller.hide()
        controller.show()

        XCTAssertEqual(state.text, "")
        XCTAssertFalse(state.isHistoryExpanded)
    }

    // MARK: - Dismissal

    func testSubmitDismissesAndHandsTheNoteOver() {
        var submitted: [String] = []
        let state = CapturePanelState(onSubmit: { submitted.append($0) })
        let controller = makeController(state: state)
        controller.show()
        state.text = "ship it"

        state.submit()

        XCTAssertEqual(controller.panel?.isVisible, false)
        XCTAssertEqual(submitted, ["ship it"])
    }

    func testEscapeDismissesWithoutSubmitting() {
        var submitted: [String] = []
        let state = CapturePanelState(onSubmit: { submitted.append($0) })
        let controller = makeController(state: state)
        controller.show()
        state.text = "never mind"

        controller.panel?.sendEvent(keyDown(keyCode: 53, characters: "\u{1b}"))

        XCTAssertEqual(controller.panel?.isVisible, false)
        XCTAssertTrue(submitted.isEmpty)
    }

    func testLosingKeyDismissesWithoutSubmitting() {
        var submitted: [String] = []
        let state = CapturePanelState(onSubmit: { submitted.append($0) })
        let controller = makeController(state: state)
        controller.show()
        state.text = "never mind"

        controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification))

        XCTAssertEqual(controller.panel?.isVisible, false)
        XCTAssertTrue(submitted.isEmpty)
    }

    // MARK: - History sizing

    func testExpandingGrowsDownwardFromAFixedTopEdgeBeforeTheContentAnimates() async {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = CapturePanelPosition(defaults: makeDefaults())
        store.record(NSPoint(x: 200, y: 500), for: screen)
        let state = makeState(notes: 5)
        let controller = makeController(state: state, store: store, screen: screen)
        controller.show()
        await state.prepareForShow().value
        state.historyContentHeight = 120
        guard let collapsed = controller.panel?.frame else {
            XCTFail("Expected a panel")
            return
        }

        state.toggleHistory()

        guard let expanded = controller.panel?.frame else {
            XCTFail("Expected a panel")
            return
        }
        XCTAssertEqual(expanded.maxY, collapsed.maxY, "the input row's top edge is the anchor")
        XCTAssertEqual(expanded.origin.x, collapsed.origin.x)
        XCTAssertEqual(expanded.height, collapsed.height + CapturePanelLayout.dividerHeight + 120)
    }

    func testExpandingNearTheBottomEdgeShiftsThePanelUpToStayFullyVisible() async {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = CapturePanelPosition(defaults: makeDefaults())
        store.record(NSPoint(x: 200, y: 0), for: screen)
        let state = makeState(notes: 40)
        let controller = makeController(state: state, store: store, screen: screen)
        controller.show()
        await state.prepareForShow().value
        state.historyContentHeight = 1200

        state.toggleHistory()

        guard let frame = controller.panel?.frame else {
            XCTFail("Expected a panel")
            return
        }
        XCTAssertGreaterThanOrEqual(frame.minY, screen.visibleFrame.minY)
        XCTAssertLessThanOrEqual(frame.maxY, screen.visibleFrame.maxY)
    }

    func testExpandingOnAShortDisplayCapsTheHistoryToWhatFits() async {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 260))
        let state = makeState(notes: 40)
        let controller = makeController(state: state, screen: screen)
        controller.show()
        await state.prepareForShow().value
        state.historyContentHeight = 1200

        state.toggleHistory()

        guard let frame = controller.panel?.frame else {
            XCTFail("Expected a panel")
            return
        }
        XCTAssertLessThanOrEqual(frame.height, screen.visibleFrame.height)
        XCTAssertGreaterThanOrEqual(frame.minY, screen.visibleFrame.minY)
        XCTAssertLessThanOrEqual(frame.maxY, screen.visibleFrame.maxY)
        XCTAssertTrue(state.isHistoryScrollable, "history the display cannot fit must still scroll")
    }

    func testCollapsingKeepsTheWindowUntilTheHistoryHasAnimatedOut() async {
        let state = makeState(notes: 5)
        let controller = makeController(state: state)
        controller.show()
        await state.prepareForShow().value
        state.historyContentHeight = 120
        guard let collapsed = controller.panel?.frame else {
            XCTFail("Expected a panel")
            return
        }
        state.toggleHistory()
        let expanded = controller.panel?.frame

        state.toggleHistory()
        XCTAssertEqual(controller.panel?.frame, expanded, "shrinking now would clip the collapse animation")

        state.historyCollapseDidFinish()
        XCTAssertEqual(controller.panel?.frame, collapsed, "collapsing undoes the growth exactly")
    }

    // MARK: - Remembered placement

    func testFirstInvocationUsesTheDefaultPlacementForTheActiveDisplay() {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = CapturePanelPosition(defaults: makeDefaults())
        let controller = makeController(store: store, screen: screen)

        controller.show()

        let expected = store.defaultPosition(for: screen, windowSize: CapturePanelController.collapsedPanelSize)
        XCTAssertEqual(controller.panel?.frame.origin, expected)
    }

    func testDismissingRecordsWhereThePanelWasDraggedTo() {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = CapturePanelPosition(defaults: makeDefaults())
        let state = makeState(notes: 0)
        let controller = makeController(state: state, store: store, screen: screen)
        controller.show()
        controller.panel?.setFrameOrigin(NSPoint(x: 333, y: 444))

        state.cancel()

        XCTAssertEqual(store.position(for: screen), NSPoint(x: 333, y: 444))
    }

    func testSubmittingRecordsWhereThePanelWasDraggedTo() {
        let screen = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let store = CapturePanelPosition(defaults: makeDefaults())
        let state = makeState(notes: 0)
        let controller = makeController(state: state, store: store, screen: screen)
        controller.show()
        controller.panel?.setFrameOrigin(NSPoint(x: 210, y: 620))

        state.submit()

        XCTAssertEqual(store.position(for: screen), NSPoint(x: 210, y: 620))
    }

    func testReopeningAfterAnExpandedHistoryKeepsTheInputRowWhereItWas() async {
        let state = makeState(notes: 5)
        let controller = makeController(state: state)
        controller.show()
        await state.prepareForShow().value
        state.historyContentHeight = 120
        state.toggleHistory()
        let expandedTop = controller.panel?.frame.maxY

        state.cancel()
        controller.show()

        XCTAssertFalse(state.isHistoryExpanded)
        XCTAssertEqual(controller.panel?.frame.height, CapturePanelController.collapsedPanelSize.height)
        XCTAssertEqual(
            controller.panel?.frame.maxY, expandedTop,
            "the input row reopens where it was left, not where the expanded panel's bottom was"
        )
    }

    func testReopeningRestoresTheSavedPositionOfTheActiveDisplay() {
        let left = TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let right = TestScreen(displayID: 200, frame: NSRect(x: 1440, y: 0, width: 1920, height: 1080))
        var activeScreen: NSScreen? = left
        let store = CapturePanelPosition(defaults: makeDefaults())
        let state = makeState(notes: 0)
        let controller = CapturePanelController(
            state: state,
            model: AppModel(commands: PmdrClient(), lastProjectReader: { nil }),
            positionStore: store,
            screenProvider: { activeScreen }
        )

        controller.show()
        controller.panel?.setFrameOrigin(NSPoint(x: 120, y: 340))
        state.cancel()

        controller.show()
        XCTAssertEqual(controller.panel?.frame.origin, NSPoint(x: 120, y: 340))

        // A second display keeps its own placement rather than inheriting the first's.
        state.cancel()
        activeScreen = right
        controller.show()
        XCTAssertEqual(
            controller.panel?.frame.origin,
            store.defaultPosition(for: right, windowSize: CapturePanelController.collapsedPanelSize)
        )
        controller.panel?.setFrameOrigin(NSPoint(x: 1600, y: 800))
        state.cancel()

        activeScreen = left
        controller.show()
        XCTAssertEqual(controller.panel?.frame.origin, NSPoint(x: 120, y: 340))
        state.cancel()

        activeScreen = right
        controller.show()
        XCTAssertEqual(controller.panel?.frame.origin, NSPoint(x: 1600, y: 800))
    }

    // MARK: - Helpers

    private func makeState(notes count: Int) -> CapturePanelState {
        let notes = (0..<count).map { NoteRecord(text: "note \($0)", at: 1_700_000_000_000 + $0 * 60_000) }
        return CapturePanelState(onSubmit: { _ in }, notesProvider: { notes })
    }

    private func makeController(
        state: CapturePanelState? = nil,
        store: CapturePanelPosition? = nil,
        screen: NSScreen? = nil
    ) -> CapturePanelController {
        let screen = screen ?? TestScreen(displayID: 100, frame: NSRect(x: 0, y: 0, width: 1440, height: 900))
        let controller = CapturePanelController(
            state: state ?? makeState(notes: 0),
            model: AppModel(commands: PmdrClient(), lastProjectReader: { nil }),
            positionStore: store ?? CapturePanelPosition(defaults: makeDefaults()),
            screenProvider: { screen }
        )
        addTeardownBlock { @MainActor in controller.panel?.orderOut(nil) }
        return controller
    }

    private func keyDown(keyCode: UInt16, characters: String) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown,
            location: .zero,
            modifierFlags: [],
            timestamp: 0,
            windowNumber: 0,
            context: nil,
            characters: characters,
            charactersIgnoringModifiers: characters,
            isARepeat: false,
            keyCode: keyCode
        )!
    }

    private func makeDefaults() -> UserDefaults {
        let suiteName = "CapturePanelControllerTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        addTeardownBlock { defaults.removePersistentDomain(forName: suiteName) }
        return defaults
    }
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
