import AppKit
import PmdrMenubarCore
import SwiftUI

/// Owns the menu-bar `NSStatusItem` and the SwiftUI popover it toggles.
///
/// The button (Bezel ring + monospaced `M:SS`) is driven by observing
/// `AppModel`; left click toggles a `.transient` `NSPopover` hosting
/// `PopoverView`. Kept in AppKit so hotkeys can open/close the popover directly.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    private let model: AppModel
    private weak var router: AppRouting?
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private var observation: ObservationLoop?
    // A status item's window can move independently of its button's frame.
    // Keep its footprint stable until the arrow is no longer on screen.
    private var openTitleWidth: CGFloat?
    /// AppKit may dismiss a transient popover before delivering the same
    /// mouse-down to our button. Ignore only that event, never a later click.
    private var dismissingMouseDown: TimeInterval?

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
            button.sendAction(on: .leftMouseDown)
            button.imagePosition = .imageLeading
        }

        popover.behavior = .transient
        popover.appearance = NSAppearance(named: .darkAqua)
        popover.hasFullSizeContent = true
        popover.animates = false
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
        guard button.window != nil, button.bounds.width > 0 else { return }
        openTitleWidth = button.attributedTitle.size().width
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        guard popover.isShown else {
            releaseAnchor()
            return
        }
        popover.contentViewController?.view.window?.makeKey()
    }

    private func releaseAnchor() {
        openTitleWidth = nil
        render()
    }

    func closePopover() {
        popover.performClose(nil)
    }

    @objc private func togglePopover(_ sender: Any?) {
        if popover.isShown {
            closePopover()
            return
        }
        if let event = NSApp.currentEvent, event.type == .leftMouseDown,
           event.timestamp == dismissingMouseDown { return }
        showPopover()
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
        button.image = BrandIcon.templateImage(style, remaining: 1 - model.progress)
        button.setAccessibilityLabel(style.accessibilityLabel)
        let title = BrandIcon.menuBarTitle(model.title, dimmed: style.isDimmed)
        // The large dial already shows the time. If a new countdown would
        // need extra space, keep the icon centered until the popover closes.
        let fits = openTitleWidth.map { title.size().width <= $0 } ?? true
        // AppKit adds its own menu-bar padding. Copying button.bounds.width
        // into length would add it twice and shift the icon on mouse-down.
        // Set the content width before opening and freeze it while visible.
        if openTitleWidth == nil {
            let width = title.length == 0 ? NSStatusItem.variableLength
                : ceil(title.size().width) + BrandIcon.menuBarSize.width + 5
            if statusItem.length != width { statusItem.length = width }
        }
        button.imagePosition = fits && title.length > 0 ? .imageLeading : .imageOnly
        button.attributedTitle = fits ? title : NSAttributedString(string: "")
    }

    // MARK: NSPopoverDelegate

    func popoverWillShow(_ notification: Notification) {
        statusItem.button?.highlight(true)
        onPopoverWillShow?()
        Task { await model.setPopoverOpen(true) }
    }

    func popoverDidClose(_ notification: Notification) {
        let event = NSApp.currentEvent
        dismissingMouseDown = event?.type == .leftMouseDown ? event?.timestamp : nil
        statusItem.button?.highlight(false)
        releaseAnchor()
        Task { await model.setPopoverOpen(false) }
    }
}
