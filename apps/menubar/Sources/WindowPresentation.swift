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
}
