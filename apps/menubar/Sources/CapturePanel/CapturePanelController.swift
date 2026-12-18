import AppKit
import PmdrMenubarCore
import SwiftUI

/// Thin window shell for the quick-note capture panel; content is `CaptureView`.
///
/// Owns only window behaviour: a borderless, keyable, always-on-top panel that
/// joins all spaces, is positioned per display, and resizes around the history
/// disclosure. Submit / cancel / history logic lives in `CapturePanelState`.
///
/// Resize strategy: the window is never animated. SwiftUI owns the visible
/// motion; the window only has to be at least as tall as the surface.
/// - Expanding: grow the window (top edge fixed) *before* the history animates
///   in, so the surface unfolds into transparent space that already exists.
/// - Collapsing: shrink it once the history has animated out.
/// Content is top-aligned, so the input row never moves. The panel is clear
/// and `ignoresMouseEvents` is never set, so the window server passes clicks on
/// fully transparent pixels (the unused area while history is collapsing)
/// through to whatever is underneath.
@MainActor
final class CapturePanelController: NSObject, NSWindowDelegate {
    private static let surface = OverlaySurface.standard
    static let collapsedPanelSize = surface.panelSize(
        forVisualSize: NSSize(width: CapturePanelLayout.width, height: CapturePanelLayout.rowHeight)
    )
    private static let showFadeDuration: TimeInterval = 0.12

    let state: CapturePanelState
    private(set) var panel: NSPanel?

    private let iconProvider: () -> NSImage?
    private let positionStore: CapturePanelPosition
    private let screenProvider: () -> NSScreen?

    init(
        state: CapturePanelState,
        iconProvider: @escaping () -> NSImage? = {
            BrandIcon.templateImage(.filled, size: NSSize(width: CaptureView.iconSize.width, height: CaptureView.iconSize.height))
        },
        positionStore: CapturePanelPosition = CapturePanelPosition(),
        screenProvider: @escaping () -> NSScreen? = {
            let mouse = NSEvent.mouseLocation
            return NSScreen.screens.first { $0.frame.contains(mouse) }
                ?? NSScreen.main
                ?? NSScreen.screens.first
        }
    ) {
        self.state = state
        self.iconProvider = iconProvider
        self.positionStore = positionStore
        self.screenProvider = screenProvider
        super.init()
        state.onDismiss = { [weak self] in self?.hide() }
        state.onWillExpandHistory = { [weak self] in self?.growForHistory() }
        state.onHistoryHeightChange = { [weak self] in self?.growForHistory() }
        state.onDidCollapseHistory = { [weak self] in self?.setVisualHeight(CapturePanelLayout.rowHeight) }
    }

    // MARK: - Presentation

    func toggle() {
        if panel?.isVisible == true {
            state.cancel()
        } else {
            show()
        }
    }

    func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        let wasVisible = panel.isVisible
        // A fresh presentation must not replay the previous one's collapse.
        var reset = Transaction()
        reset.disablesAnimations = true
        withTransaction(reset) { _ = state.prepareForShow() }
        panel.setContentSize(Self.collapsedPanelSize)
        position(panel, on: screenProvider())
        NSApp.activate(ignoringOtherApps: true)
        if !wasVisible {
            panel.alphaValue = 0
        }
        panel.makeKeyAndOrderFront(nil)
        if !wasVisible {
            // Fast enough never to block typing; focus is already in the field.
            NSAnimationContext.runAnimationGroup { context in
                context.duration = Self.showFadeDuration
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                panel.animator().alphaValue = 1
            }
        }
    }

    /// Dismisses instantly: exits are quicker than entrances.
    func hide() {
        saveCurrentPosition()
        panel?.orderOut(nil)
    }

    /// Records where the panel sits so the next summon on this display reopens
    /// there. Stored as the collapsed frame's origin (top edge preserved), so a
    /// panel dismissed with history open reopens with its input row in place.
    func saveCurrentPosition() {
        guard let panel,
              let screen = screen(containing: panel.frame) ?? screenProvider()
        else {
            return
        }

        var origin = panel.frame.origin
        origin.y += panel.frame.height - Self.collapsedPanelSize.height
        positionStore.record(origin, for: screen)
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        guard panel?.isVisible == true else { return }
        state.cancel()
    }

    // MARK: - Sizing

    private func growForHistory() {
        if let visible = activeScreen()?.visibleFrame {
            state.fitHistory(toAvailableSurfaceHeight: visible.height - Self.surface.shadowMargin * 2)
        }
        setVisualHeight(state.expandedSurfaceHeight)
    }

    /// Resizes to a surface height, keeping the top edge where it is so the
    /// typing target never moves, then nudges back inside the display if the
    /// growth would hang off its bottom.
    private func setVisualHeight(_ visualHeight: CGFloat) {
        guard let panel else { return }

        let size = Self.surface.panelSize(
            forVisualSize: NSSize(width: CapturePanelLayout.width, height: visualHeight)
        )
        var frame = panel.frame
        frame.origin.y += frame.height - size.height
        frame.size = size
        if let visible = activeScreen()?.visibleFrame {
            if frame.maxY > visible.maxY { frame.origin.y = visible.maxY - frame.height }
            if frame.minY < visible.minY { frame.origin.y = visible.minY }
        }
        panel.setFrame(frame, display: true, animate: false)
    }

    private func activeScreen() -> NSScreen? {
        panel.flatMap { screen(containing: $0.frame) } ?? screenProvider()
    }

    // MARK: - Panel construction

    private func makePanel() -> NSPanel {
        let frame = NSRect(origin: .zero, size: Self.collapsedPanelSize)
        let panel = CapturePanel(
            contentRect: frame,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        Self.surface.configure(panel)
        // SwiftUI draws the shadow (`.overlaySurface()`), so it follows the
        // surface through the history animation without `invalidateShadow()`.
        panel.hasShadow = false
        panel.delegate = self
        panel.onCancel = { [weak self] in self?.state.cancel() }

        let host = NSHostingView(rootView: CapturePanelRoot(state: state, icon: iconProvider()))
        // The controller sizes the window; SwiftUI must not impose min/max.
        host.sizingOptions = []
        host.frame = frame
        host.autoresizingMask = [.width, .height]
        panel.contentView = host
        return panel
    }

    private func position(_ panel: NSPanel, on screen: NSScreen?) {
        guard let screen else { return }

        let origin = positionStore.position(for: screen)
            ?? positionStore.defaultPosition(for: screen, windowSize: Self.collapsedPanelSize)
        panel.setFrameOrigin(origin)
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

/// Re-creates `CaptureView` for every presentation so focus, disclosure and
/// animation state start fresh, and pads it for the shadow.
private struct CapturePanelRoot: View {
    let state: CapturePanelState
    let icon: NSImage?

    var body: some View {
        CaptureView(state: state, icon: icon)
            .id(state.presentationID)
            .padding(OverlaySurface.standard.shadowMargin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }
}

/// Borderless panels are not keyable by default; capture needs key status to
/// accept typed text while floating over another app.
final class CapturePanel: NSPanel {
    /// Escape, intercepted here because the text field's editor would
    /// otherwise swallow it as `complete:`.
    var onCancel: (() -> Void)?

    private static let escapeKeyCode: UInt16 = 53

    override var canBecomeKey: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.keyCode == Self.escapeKeyCode,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask).isEmpty,
           // Escape first cancels an input-method composition in progress.
           (firstResponder as? NSTextView)?.hasMarkedText() != true,
           let onCancel {
            onCancel()
            return
        }
        super.sendEvent(event)
    }
}
