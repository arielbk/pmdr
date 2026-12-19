import Foundation
import PmdrMenubarCore
import XCTest

@MainActor
final class CapturePanelStateTests: XCTestCase {
    // MARK: - Submit / cancel

    func testSubmitHandsTheDraftOverAndDismisses() {
        var events: [String] = []
        let state = CapturePanelState(onSubmit: { events.append("submit:\($0)") })
        state.onDismiss = { events.append("dismiss") }
        state.text = "call the bank"

        state.submit()

        XCTAssertEqual(events, ["dismiss", "submit:call the bank"])
    }

    func testSubmitPassesEmptyTextVerbatimForTheCliToNoOp() {
        var submitted: [String] = []
        let state = CapturePanelState(onSubmit: { submitted.append($0) })

        state.submit()

        XCTAssertEqual(submitted, [""])
    }

    func testCancelDismissesWithoutSubmitting() {
        var submitted: [String] = []
        var dismissals = 0
        let state = CapturePanelState(onSubmit: { submitted.append($0) })
        state.onDismiss = { dismissals += 1 }
        state.text = "never mind"

        state.cancel()

        XCTAssertEqual(dismissals, 1)
        XCTAssertTrue(submitted.isEmpty)
    }

    // MARK: - Presentation reset

    func testPrepareForShowClearsThePreviousDraftAndCollapsesHistory() async {
        let state = makeState(notes: [note("a", minute: 0)])
        await state.prepareForShow().value
        state.text = "left over"
        state.toggleHistory()
        XCTAssertTrue(state.isHistoryExpanded)

        await state.prepareForShow().value

        XCTAssertEqual(state.text, "")
        XCTAssertFalse(state.isHistoryExpanded)
    }

    func testEveryPresentationGetsAFreshIdentitySoFocusIsReasserted() {
        let state = makeState(notes: [])
        let first = state.presentationID

        state.prepareForShow()

        XCTAssertNotEqual(state.presentationID, first)
    }

    func testNotesAreReloadedOnEveryPresentation() async {
        var calls = 0
        let state = CapturePanelState(onSubmit: { _ in }, notesProvider: {
            calls += 1
            return Array(repeating: NoteRecord(text: "n", at: 0), count: calls)
        })

        await state.prepareForShow().value
        XCTAssertEqual(state.historyTitle, "1 today")
        await state.prepareForShow().value
        XCTAssertEqual(state.historyTitle, "2 today")
    }

    func testAStaleLoadDoesNotOverwriteANewerOne() async {
        var responses: [[NoteRecord]?] = [[note("old", minute: 0)], [note("new", minute: 1), note("x", minute: 2)]]
        let state = CapturePanelState(onSubmit: { _ in }, notesProvider: {
            let response = responses.removeFirst()
            if response?.count == 1 { try? await Task.sleep(nanoseconds: 50_000_000) }
            return response
        })

        let stale = state.prepareForShow()
        let fresh = state.prepareForShow()
        await fresh.value
        await stale.value

        XCTAssertEqual(state.historyTitle, "2 today")
    }

    // MARK: - Count and availability

    func testTitleShowsTodaysCount() async {
        let state = makeState(notes: [note("a", minute: 0), note("b", minute: 1), note("c", minute: 2)])
        await state.prepareForShow().value

        XCTAssertEqual(state.historyTitle, "3 today")
        XCTAssertEqual(state.historyAccessibilityLabel, "Today's notes: 3")
        XCTAssertTrue(state.isHistoryAvailable)
    }

    func testEmptyDayShowsSaveHintAndKeepsHistoryAccessible() async {
        let state = makeState(notes: [])
        await state.prepareForShow().value

        XCTAssertEqual(state.historyTitle, "↵ to save")
        XCTAssertEqual(state.historyAccessibilityLabel, "Today's notes: 0")
        state.toggleHistory()
        XCTAssertEqual(state.historyTitle, "0 today")
        XCTAssertTrue(state.isHistoryAvailable)
    }

    func testAnUnreadableCountIsShownAsUnavailableNeverAsZero() async {
        let state = makeState(notes: nil)
        await state.prepareForShow().value

        XCTAssertEqual(state.historyTitle, "— today")
        XCTAssertEqual(state.historyAccessibilityLabel, "Today's notes: count unavailable")
        XCTAssertFalse(state.isHistoryAvailable)
    }

    func testBeforeNotesLoadTheCountIsUnavailable() {
        let state = makeState(notes: [])

        XCTAssertEqual(state.historyTitle, "— today")
        XCTAssertFalse(state.isHistoryAvailable)
    }

    // MARK: - Rows

    func testRowsAreNewestFirstWithFormattedTimeAndOneVoiceOverLabel() async {
        let notes = [note("first", minute: 0), note("second", minute: 5)]
        let state = CapturePanelState(
            onSubmit: { _ in },
            notesProvider: { notes },
            timeFormatter: { date in "t\((Int(date.timeIntervalSince1970) - 1_700_000_000) / 60)" }
        )
        await state.prepareForShow().value

        XCTAssertEqual(state.rows.map(\.text), ["second", "first"])
        XCTAssertEqual(state.rows.first?.time, "t5")
        XCTAssertEqual(state.rows.first?.accessibilityLabel, "t5, second")
        XCTAssertNil(state.historyPlaceholder)
    }

    func testRowsKeepDistinctIdentitiesForNotesCapturedInTheSameMillisecond() async {
        let state = makeState(notes: [note("a", minute: 0), note("b", minute: 0)])
        await state.prepareForShow().value

        XCTAssertEqual(Set(state.rows.map(\.id)).count, 2)
    }

    func testPlaceholderDistinguishesAnEmptyDayFromUnreadableNotes() async {
        let empty = makeState(notes: [])
        await empty.prepareForShow().value
        let unreadable = makeState(notes: nil)
        await unreadable.prepareForShow().value

        XCTAssertEqual(empty.historyPlaceholder, "No notes yet")
        XCTAssertEqual(unreadable.historyPlaceholder, "Notes unavailable")
    }

    // MARK: - Disclosure

    func testToggleDoesNothingWhileTheCountIsUnavailable() async {
        var willExpand = 0
        let state = makeState(notes: nil)
        state.onWillExpandHistory = { willExpand += 1 }
        await state.prepareForShow().value

        state.toggleHistory()

        XCTAssertFalse(state.isHistoryExpanded)
        XCTAssertEqual(willExpand, 0)
    }

    func testExpandingLetsTheWindowGrowBeforeTheHistoryAnimatesIn() async {
        let state = makeState(notes: [note("a", minute: 0)])
        var expandedWhenWindowGrew: Bool?
        state.onWillExpandHistory = { expandedWhenWindowGrew = state.isHistoryExpanded }
        await state.prepareForShow().value

        state.toggleHistory()

        XCTAssertEqual(expandedWhenWindowGrew, false, "the window grows first, then the content animates")
        XCTAssertTrue(state.isHistoryExpanded)
    }

    func testCollapsingShrinksTheWindowOnlyOnceTheHistoryHasAnimatedOut() async {
        var shrinks = 0
        let state = makeState(notes: [note("a", minute: 0)])
        state.onDidCollapseHistory = { shrinks += 1 }
        await state.prepareForShow().value
        state.toggleHistory()

        state.toggleHistory()
        XCTAssertFalse(state.isHistoryExpanded)
        XCTAssertEqual(shrinks, 0, "the window must outlast the collapse animation")

        state.historyCollapseDidFinish()
        XCTAssertEqual(shrinks, 1)
    }

    func testACollapseInterruptedByReopeningDoesNotShrinkTheWindow() async {
        var shrinks = 0
        let state = makeState(notes: [note("a", minute: 0)])
        state.onDidCollapseHistory = { shrinks += 1 }
        await state.prepareForShow().value
        state.toggleHistory()
        state.toggleHistory()

        state.toggleHistory()
        state.historyCollapseDidFinish()

        XCTAssertTrue(state.isHistoryExpanded)
        XCTAssertEqual(shrinks, 0)
    }

    func testDisclosureLeavesTheDraftAlone() async {
        let state = makeState(notes: [note("a", minute: 0)])
        await state.prepareForShow().value
        state.text = "half-typed"

        state.toggleHistory()
        state.toggleHistory()

        XCTAssertEqual(state.text, "half-typed")
    }

    func testOpenHistoryGrowingRefitsTheWindow() async {
        var refits = 0
        let state = makeState(notes: [note("a", minute: 0)])
        state.onHistoryHeightChange = { refits += 1 }
        await state.prepareForShow().value
        state.historyContentHeight = 30
        XCTAssertEqual(refits, 0, "a collapsed history doesn't resize the window")

        state.toggleHistory()
        state.historyContentHeight = 60
        state.historyContentHeight = 60

        XCTAssertEqual(refits, 1, "only an actual change while open re-fits")
    }

    // MARK: - History height

    func testHistoryHugsShortContent() {
        let state = makeState(notes: [])
        state.historyContentHeight = 90

        XCTAssertEqual(state.historyHeight, 90)
        XCTAssertFalse(state.isHistoryScrollable)
        XCTAssertEqual(
            state.expandedSurfaceHeight,
            CapturePanelLayout.rowHeight + CapturePanelLayout.dividerHeight + 90
        )
    }

    func testLongHistoryIsCappedAt220AndScrolls() {
        let state = makeState(notes: [])
        state.historyContentHeight = 900

        XCTAssertEqual(state.historyHeight, 220)
        XCTAssertTrue(state.isHistoryScrollable)
    }

    func testAShortDisplayCapsTheHistoryToWhatFits() {
        let state = makeState(notes: [])
        state.historyContentHeight = 900

        state.fitHistory(toAvailableSurfaceHeight: 200)

        XCTAssertEqual(state.expandedSurfaceHeight, 200)
        XCTAssertTrue(state.isHistoryScrollable)
    }

    func testATallDisplayNeverLiftsTheCapAbove220() {
        let state = makeState(notes: [])
        state.historyContentHeight = 900

        state.fitHistory(toAvailableSurfaceHeight: 2000)

        XCTAssertEqual(state.historyHeight, CapturePanelLayout.historyMaxHeight)
    }

    func testADisplayTooShortForAnyHistoryClampsToZeroRatherThanNegative() {
        let state = makeState(notes: [])
        state.historyContentHeight = 100

        state.fitHistory(toAvailableSurfaceHeight: 20)

        XCTAssertEqual(state.historyHeight, 0)
    }

    // MARK: - Helpers

    private func makeState(notes: [NoteRecord]?) -> CapturePanelState {
        CapturePanelState(onSubmit: { _ in }, notesProvider: { notes })
    }

    private func note(_ text: String, minute: Int) -> NoteRecord {
        NoteRecord(text: text, at: 1_700_000_000_000 + minute * 60_000)
    }
}
