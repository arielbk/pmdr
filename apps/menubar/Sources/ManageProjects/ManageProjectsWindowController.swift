import AppKit
import PmdrMenubarCore
import SwiftUI

/// Thin AppKit shell for the SwiftUI `ManageProjectsView`: owns the window
/// and re-lists projects on every open. State lives in `ProjectsViewModel`.
@MainActor
final class ManageProjectsWindowController: NSWindowController {
    let model: ProjectsViewModel

    init(
        client: ProjectManaging,
        loadLog: InsightsViewModel.LogLoader? = nil,
        openInsights: @escaping () -> Void = {},
        onProjectsChanged: @escaping @MainActor ([ProjectRecord]) -> Void = { _ in }
    ) {
        model = ProjectsViewModel(client: client, loadLog: loadLog, onProjectsChanged: onProjectsChanged)
        let hosting = NSHostingController(rootView: ManageProjectsView(model: model, openInsights: openInsights))
        hosting.sizingOptions = [.minSize]
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.title = "Projects"
        window.applyBezelChrome()
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 560, height: 400))
        window.restoreFrame(autosaveName: "pmdr.manageProjects")
        super.init(window: window)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    func show() {
        window?.presentFromAccessoryApp()
        Task { await model.refresh() }
    }
}

extension NSWindow {
    /// Dark, title-less chrome for the Projects and Insights windows: content
    /// runs under a transparent 52pt titlebar (an empty unified toolbar), so
    /// the traffic lights sit on the window's own ground as in Paper.
    func applyBezelChrome() {
        titlebarAppearsTransparent = true
        titleVisibility = .hidden
        toolbar = NSToolbar(identifier: "pmdr.bezelChrome")
        toolbarStyle = .unified
        appearance = NSAppearance(named: .darkAqua)
    }
}
