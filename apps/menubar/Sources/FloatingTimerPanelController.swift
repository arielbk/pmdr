import AppKit
import PmdrMenubarCore
import SwiftUI

/// Thin window shell around the SwiftUI floating timer. Owns only window
/// behaviour: level, spaces, per-display positioning, show/hide, hover
/// tracking and when the panel may take keyboard focus. Everything visual and
/// stateful lives in `FloatingTimerState` and `FloatingTimerView`.
@MainActor
final class FloatingTimerPanelController: NSObject, NSWindowDelegate {
    /// Builds the panel's SwiftUI content. `hide` closes the panel the way the
    /// hotkey does (saving its position).
    typealias MakeContent = @MainActor (_ hide: @escaping () -> Void) -> AnyView

    // The puck sits at the center of the clear, borderless window. Leaving
    // room on both sides lets it change direction mid-drag without moving
    // the window under the pointer or fighting AppKit's drag loop.
    private static let reach = FloatingTimerLayout.extensionWidth
    static let visualSize = NSSize(width: FloatingTimerLayout.pill.width + reach,
                                   height: FloatingTimerLayout.pill.height)
    private static let surface = OverlaySurface.standard
    static let defaultPanelSize = surface.panelSize(forVisualSize: visualSize)

    let state: FloatingTimerState
    private(set) var panel: FloatingTimerPanel?
    private let positionStore: FloatingTimerPosition
    private let screenProvider: () -> NSScreen?
    private let makeContent: MakeContent
    private var panelObservation: ObservationLoop?

    init(
        state: FloatingTimerState,
        positionStore: FloatingTimerPosition = FloatingTimerPosition(),
        screenProvider: @escaping () -> NSScreen? = {
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(mouse) }
                ?? NSScreen.main
                ?? NSScreen.screens.first
        },
        makeContent: @escaping MakeContent
    ) {
        self.state = state
        self.positionStore = positionStore
        self.screenProvider = screenProvider
        self.makeContent = makeContent
    }

    func toggle() {
        if panel?.isVisible == true {
            hide()
        } else {
            show()
        }
    }

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        position(panel, on: screenProvider())
        panel.orderFrontRegardless()
        // Pick up projects created outside the app since the last refresh.
        let model = state.model
        Task { try? await model.refresh() }
    }

    func hide() {
        saveCurrentPosition()
        panel?.orderOut(nil)
        // A hidden panel gets no mouseExited; don't come back mid-hover.
        state.reset()
    }

    func saveCurrentPosition() {
        guard let panel,
              let screen = screen(containing: panel.frame) ?? screenProvider()
        else {
            return
        }

        // Persist the collapsed position, independent of hover and direction.
        positionStore.record(NSPoint(x: panel.frame.minX + Self.reach, y: panel.frame.minY), for: screen)
    }

    // MARK: Panel

    private func makePanel() -> FloatingTimerPanel {
        let frame = NSRect(origin: .zero, size: Self.defaultPanelSize)
        let panel = FloatingTimerPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        Self.surface.configure(panel)
        // SwiftUI casts the shadow from the capsule itself.
        panel.hasShadow = false

        panel.delegate = self
        let root = FloatingTimerRoot(
            state: state,
            content: makeContent { [weak self] in self?.hide() }
        ).padding(Self.surface.shadowMargin)
        let host = FloatingTimerHostingView(rootView: AnyView(root))
        // Fixed-size content: don't let SwiftUI push min/max sizes onto the panel.
        host.sizingOptions = []
        host.frame = frame
        host.autoresizingMask = [.width, .height]
        host.appearance = NSAppearance(named: Self.surface.appearanceName)
        host.onHoverChange = { [weak self] hovered in self?.state.isHovered = hovered }
        panel.contentView = host

        panelObservation = ObservationLoop { [weak self, weak panel, weak host] in
            guard let self, let panel, let host else { return }
            // Only the visible area should trigger hover. While editing, keep
            // tracking the full pill even if the pointer leaves and returns.
            let surface = Self.surface.surfaceFrame(forVisualSize: Self.visualSize)
            let extra = self.state.showsControls ? Self.reach : 0
            let x = surface.minX + Self.reach - (self.state.expandsLeft ? extra : 0)
            let rect = NSRect(x: x, y: surface.minY,
                              width: FloatingTimerLayout.puck.width + extra, height: surface.height)
            if rect != host.hoverRect { host.hoverRect = rect }
            self.updateKeyStatus(of: panel, wantsKey: self.state.isAddingProject)
        }
        return panel
    }

    /// The panel is normally never key, so it doesn't steal typing from the
    /// app underneath. The inline New project field is the one exception.
    private func updateKeyStatus(of panel: FloatingTimerPanel, wantsKey: Bool) {
        guard panel.allowsKey != wantsKey else { return }
        panel.allowsKey = wantsKey
        if wantsKey {
            if panel.isVisible { panel.makeKey() }
        } else if panel.isKeyWindow, panel.isVisible {
            // Ordering out hands key status back to the frontmost app's window.
            panel.orderOut(nil)
            panel.orderFrontRegardless()
        }
    }

    private func position(_ panel: NSPanel, on screen: NSScreen?) {
        guard let screen else { return }

        let size = Self.surface.panelSize(forVisualSize: FloatingTimerLayout.puck)
        let origin = positionStore.position(for: screen)
            ?? positionStore.defaultPosition(for: screen, windowSize: size)
        // Saved coordinates may predate a display layout or resolution change.
        let visible = screen.visibleFrame
        let x = max(visible.minX, min(origin.x, visible.maxX - size.width))
        let y = max(visible.minY, min(origin.y, visible.maxY - size.height))
        panel.setFrameOrigin(NSPoint(x: x - Self.reach, y: y))
        updateExpansion(for: panel.frame, on: screen)
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel, let screen = screen(containing: panel.frame) ?? screenProvider() else { return }
        updateExpansion(for: panel.frame, on: screen)
    }

    private func updateExpansion(for frame: NSRect, on screen: NSScreen) {
        let visible = screen.visibleFrame
        let right = visible.maxX - frame.midX
        let left = frame.midX - visible.minX
        let required = FloatingTimerLayout.puck.width / 2 + Self.reach
        state.expandsLeft = right < required && left > right
    }

    private func screen(containing frame: NSRect) -> NSScreen? {
        let center = NSPoint(x: frame.midX, y: frame.midY)
        // Check the injected screen first so position bookkeeping stays keyed to
        // the display the controller was told about, not whichever real screen
        // happens to overlap the same coordinates.
        let candidates = [screenProvider()].compactMap { $0 } + NSScreen.screens
        return candidates.first { $0.frame.contains(center) }
    }
}

/// Align the hosting slot to the chosen side of the fixed window. The
/// floating view animates inside this slot, anchored at its opposite edge.
private struct FloatingTimerRoot: View {
    let state: FloatingTimerState
    let content: AnyView

    var body: some View {
        content
            .frame(width: FloatingTimerLayout.pill.width, height: FloatingTimerLayout.pill.height)
            .frame(width: FloatingTimerPanelController.visualSize.width,
                   alignment: state.expandsLeft ? .leading : .trailing)
    }
}

/// Borderless non-activating panel that may sit partly off-screen and only
/// takes key status when asked to.
final class FloatingTimerPanel: NSPanel {
    var allowsKey = false

    override var canBecomeKey: Bool { allowsKey }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

/// Hosting view for the floating timer.
///
/// - `acceptsFirstMouse`: a click on the non-activating timer acts at once
///   instead of being spent focusing the window.
/// - Hover comes from an AppKit tracking area with `.activeAlways`: the panel
///   is never key and pmdr is usually not the active app, so this doesn't
///   depend on how SwiftUI's `onHover` configures its own tracking.
final class FloatingTimerHostingView: NSHostingView<AnyView> {
    var onHoverChange: ((Bool) -> Void)?
    /// Hover only counts inside this rect (the visible surface), not the
    /// transparent shadow margin.
    var hoverRect: NSRect = .zero {
        didSet { updateTrackingAreas() }
    }
    private(set) var hoverArea: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Only the capsule hosts controls or a drag target. Keep the clear
        // space reserved for expansion out of the hit-testing hierarchy.
        guard hoverRect.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(
            rect: hoverRect == .zero ? bounds : hoverRect,
            options: [.mouseEnteredAndExited, .activeAlways],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        if event.trackingArea === hoverArea { onHoverChange?(true) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        if event.trackingArea === hoverArea { onHoverChange?(false) }
    }
}
