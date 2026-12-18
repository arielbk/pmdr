import AppKit
import PmdrMenubarCore
import SwiftUI

/// Owns the menu-bar `NSStatusItem` and the SwiftUI popover it toggles.
///
/// The button (tomato mark + monospaced `M:SS`) is driven by observing
/// `AppModel`; left click toggles a `.transient` `NSPopover` hosting
/// `PopoverView`. Kept in AppKit so hotkeys can open/close the popover directly.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private weak var router: AppRouting?
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var observation: ObservationLoop?
    private var renderedStyle: MenuBarIconStyle?
    /// A transient popover closes on mouse-down outside it — including on our
    /// own button — and the button's action then fires on mouse-up. Without
    /// this, clicking the item to dismiss would immediately reopen it.
    private var lastCloseAt: Date = .distantPast

    /// Called each time the popover is about to show (e.g. to refresh caches).
    var onPopoverWillShow: (() -> Void)?

    init(model: AppModel, router: AppRouting) {
        self.model = model
        self.router = router
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.imagePosition = .imageLeading
        }

        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let host = NSHostingController(
            rootView: PopoverView(
                model: model,
                actions: PopoverActions(
                    open: { [weak self] in self?.open($0) },
                    quit: { [weak self] in self?.router?.quit() }
                )
            )
        )
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host

        observation = ObservationLoop { [weak self] in self?.render() }
    }

    var isPopoverShown: Bool { popover.isShown }

    func showPopover() {
        guard let button = statusItem.button, !popover.isShown else { return }
        // Activate first so the popover's window can become key — needed for
        // typing in the New project field and for ⌘, / ⌘Q.
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        popover.performClose(nil)
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover()
        } else if Date().timeIntervalSince(lastCloseAt) > 0.25 {
            showPopover()
        }
    }

    /// Popover links close the popover before the window opens, so the
    /// window isn't fighting a transient popover for key status.
    private func open(_ destination: AppDestination) {
        closePopover()
        router?.open(destination)
    }

    // MARK: Rendering

    private func render() {
        guard let button = statusItem.button else { return }
        let style = model.iconStyle
        let title = model.title

        if style != renderedStyle {
            renderedStyle = style
            button.image = BrandIcon.templateImage(style.weight)
            button.setAccessibilityLabel(style.accessibilityLabel)
            button.alphaValue = style.isDimmed ? BrandIcon.dimmedAlpha : 1
        }
        if button.image == nil, title.isEmpty {
            button.title = "pmdr"
        } else {
            button.attributedTitle = BrandIcon.menuBarTitle(title)
        }
    }

    // MARK: NSPopoverDelegate

    func popoverWillShow(_ notification: Notification) {
        statusItem.button?.highlight(true)
        onPopoverWillShow?()
        Task { await model.setPopoverOpen(true) }
    }

    func popoverDidClose(_ notification: Notification) {
        lastCloseAt = Date()
        statusItem.button?.highlight(false)
        Task { await model.setPopoverOpen(false) }
    }
}
