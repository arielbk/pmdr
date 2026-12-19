import AppKit
import PmdrMenubarCore
import SwiftUI

/// Thin AppKit shell for the SwiftUI `InsightsView`: owns the window and
/// refreshes the view model on every open. All state lives in
/// `InsightsViewModel` (Core).
@MainActor
final class InsightsWindowController: NSWindowController {
    let model: InsightsViewModel

    init(
        loadLog: @escaping InsightsViewModel.LogLoader,
        now: @escaping () -> Date = Date.init,
        calendar: Calendar = .current,
        colorFor: @escaping (String) -> ProjectColorID = { ProjectColorID.resolved(stored: nil, projectName: $0) }
    ) {
        model = InsightsViewModel(loadLog: loadLog, now: now, calendar: calendar)
        let hosting = NSHostingController(rootView: InsightsView(model: model, colorFor: colorFor))
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Insights"
        window.applyBezelChrome()
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 760, height: 656))
        window.restoreFrame(autosaveName: "pmdr.insights")
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    /// Shows the window and fetches the weekly range. This is the only load
    /// on open — the view doesn't load on appearance.
    func show() {
        window?.presentFromAccessoryApp()
        model.loadWeekly()
    }
}
