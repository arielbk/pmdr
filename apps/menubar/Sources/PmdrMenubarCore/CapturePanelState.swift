import CoreGraphics
import Foundation
import Observation

/// Fixed geometry of the quick-note capture surface, shared by the SwiftUI
/// content (which draws it) and the panel shell (which sizes the window to it).
public enum CapturePanelLayout {
    public static let width: CGFloat = 480
    /// The input row: phase ring, text field and disclosure.
    public static let rowHeight: CGFloat = 48
    /// Hairline between the input row and the history.
    public static let dividerHeight: CGFloat = 1
    /// The history never grows past this; beyond it, the notes scroll.
    public static let historyMaxHeight: CGFloat = 220
}

/// State and intents behind the quick-note capture panel.
///
/// Holds the draft, today's notes and the history disclosure. The panel shell
/// supplies window behaviour through the `on…` hooks; the SwiftUI view reads
/// this and calls the intents.
@MainActor
@Observable
public final class CapturePanelState {
    /// One note in the history, ready to render.
    public struct Row: Equatable, Identifiable, Sendable {
        public let id: String
        public let time: String
        public let text: String

        /// One VoiceOver stop per note: time and text together.
        public var accessibilityLabel: String { "\(time), \(text)" }
    }

    /// The note being typed.
    public var text = ""
    /// Whether today's notes are shown beneath the input. Logical state: the
    /// view animates toward it and reports back via `historyCollapseDidFinish()`.
    public private(set) var isHistoryExpanded = false
    /// Today's notes; nil until loaded or when `pmdr today --json` failed.
    public private(set) var notes: [NoteRecord]?
    /// Changes on every presentation. The view keys its identity on this so
    /// each summon starts fresh (focus re-asserted, history collapsed, no
    /// leftover animation state).
    public private(set) var presentationID = UUID()

    /// Natural height of all history rows at the panel width, measured by the view.
    /// When it changes with the history open (notes loading after ⌘/), the
    /// window is re-fitted so the last rows aren't clipped.
    public var historyContentHeight: CGFloat = 0 {
        didSet {
            guard isHistoryExpanded, historyContentHeight != oldValue else { return }
            onHistoryHeightChange()
        }
    }
    /// Tallest the history may be on the current display.
    public private(set) var historyHeightLimit: CGFloat = CapturePanelLayout.historyMaxHeight

    /// Dismiss the panel (orders it out and saves its position).
    @ObservationIgnored public var onDismiss: () -> Void = {}
    /// Called just before the history expands, so the window can grow first
    /// and the content unfolds into space that already exists.
    @ObservationIgnored public var onWillExpandHistory: () -> Void = {}
    /// Called once the history has finished animating out, so the window can
    /// shrink back without clipping the collapse.
    @ObservationIgnored public var onDidCollapseHistory: () -> Void = {}
    /// Called when the open history's natural height changes, so the window
    /// can resize to `expandedSurfaceHeight`.
    @ObservationIgnored public var onHistoryHeightChange: () -> Void = {}

    @ObservationIgnored private let onSubmit: (String) -> Void
    @ObservationIgnored private let notesProvider: () async -> [NoteRecord]?
    @ObservationIgnored private let timeFormatter: (Date) -> String
    @ObservationIgnored private var load: Task<Void, Never>?

    public init(
        onSubmit: @escaping (String) -> Void,
        notesProvider: @escaping () async -> [NoteRecord]? = { nil },
        timeFormatter: @escaping (Date) -> String = NoteHistory.localizedTime(for:)
    ) {
        self.onSubmit = onSubmit
        self.notesProvider = notesProvider
        self.timeFormatter = timeFormatter
    }

    // MARK: Derived presentation

    /// Only show the save hint on a known empty day. An unavailable count
    /// should never imply that no notes have been captured.
    public var historyTitle: String {
        guard let count = notes?.count else { return "— today" }
        return count == 0 && !isHistoryExpanded ? "↵ to save" : "\(count) today"
    }

    /// An accessibility label replaces the visible title, so it carries the count.
    public var historyAccessibilityLabel: String {
        guard let count = notes?.count else { return "Today's notes: count unavailable" }
        return "Today's notes: \(count)"
    }

    public var isHistoryAvailable: Bool { notes != nil }

    public var rows: [Row] {
        NoteHistory.newestFirst(notes ?? []).enumerated().map { index, note in
            Row(
                id: "\(note.at)-\(index)",
                time: timeFormatter(NoteHistory.date(forEpochMilliseconds: note.at)),
                text: note.text
            )
        }
    }

    /// Shown in place of rows when there are none.
    public var historyPlaceholder: String? {
        guard rows.isEmpty else { return nil }
        return notes == nil ? "Notes unavailable" : "No notes yet"
    }

    /// Height the history occupies when expanded: hugs its rows up to the cap.
    public var historyHeight: CGFloat {
        min(historyContentHeight, historyHeightLimit)
    }

    public var isHistoryScrollable: Bool {
        historyContentHeight > historyHeightLimit + 0.5
    }

    /// Surface height (excluding the shadow margin) with the history open.
    public var expandedSurfaceHeight: CGFloat {
        CapturePanelLayout.rowHeight + CapturePanelLayout.dividerHeight + historyHeight
    }

    // MARK: Intents

    /// Resets for a fresh summon and starts loading today's notes. Returns the
    /// load so callers (tests) can await it.
    @discardableResult
    public func prepareForShow() -> Task<Void, Never> {
        text = ""
        isHistoryExpanded = false
        presentationID = UUID()
        load?.cancel()
        let provider = notesProvider
        let load = Task { [weak self] in
            let notes = await provider()
            guard !Task.isCancelled else { return }
            self?.notes = notes
        }
        self.load = load
        return load
    }

    public func submit() {
        let draft = text
        onDismiss()
        onSubmit(draft)
    }

    public func cancel() {
        onDismiss()
    }

    public func toggleHistory() {
        if isHistoryExpanded {
            isHistoryExpanded = false
        } else {
            guard isHistoryAvailable else { return }
            onWillExpandHistory()
            isHistoryExpanded = true
        }
    }

    /// The view calls this when its collapse animation completes. Ignored if
    /// the history was reopened meanwhile.
    public func historyCollapseDidFinish() {
        guard !isHistoryExpanded else { return }
        onDidCollapseHistory()
    }

    /// Caps the history so the whole surface fits `height` (the display's
    /// usable height minus the shadow margin). Never above the 220pt cap.
    public func fitHistory(toAvailableSurfaceHeight height: CGFloat) {
        let room = height - CapturePanelLayout.rowHeight - CapturePanelLayout.dividerHeight
        historyHeightLimit = max(0, min(CapturePanelLayout.historyMaxHeight, room))
    }
}
