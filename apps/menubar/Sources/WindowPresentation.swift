import AppKit

extension NSWindow {
    /// Restores the window's saved frame (or centers it the first time) and
    /// keeps saving it under `name`. A frame saved before the window's
    /// `contentMinSize` grew is enlarged to fit it, keeping its top-left corner.
    func restoreFrame(autosaveName name: NSWindow.FrameAutosaveName) {
        if !setFrameUsingName(name) { center() }
        let content = contentRect(forFrameRect: frame)
        let width = max(content.width, contentMinSize.width)
        let height = max(content.height, contentMinSize.height)
        if width != content.width || height != content.height {
            let top = frame.maxY
            setContentSize(NSSize(width: width, height: height))
            setFrameTopLeftPoint(NSPoint(x: frame.minX, y: top))
        }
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

    /// Dark, title-less chrome for the Projects, Insights and Settings windows: content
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
