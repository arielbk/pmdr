import AppKit

extension NSWindow {
    /// Restores the window's saved frame (or centers it the first time) and
    /// keeps saving it under `name`.
    func restoreFrame(autosaveName name: NSWindow.FrameAutosaveName) {
        if !setFrameUsingName(name) { center() }
        setFrameAutosaveName(name)
    }

    /// Brings a regular window to the front from the menubar (accessory) app.
    /// `NSApp.activate()` is cooperative on macOS 14, so the window is also
    /// ordered front regardless in case activation is declined.
    func presentFromAccessoryApp() {
        NSApp.activate()
        orderFrontRegardless()
        makeKeyAndOrderFront(nil)
    }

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
