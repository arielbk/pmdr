import AppKit
import PmdrMenubarCore
import SwiftUI

/// Thin AppKit shell for the Settings window: owns the `NSWindow`, hosts
/// `SettingsView`, and brings it to the front from the accessory app.
/// State lives in `SettingsModel`.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    let model: SettingsModel
    let window: NSWindow

    init(model: SettingsModel) {
        self.model = model
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        // One fixed size for every section, so the window never jumps.
        hosting.sizingOptions = []
        window = NSWindow(contentViewController: hosting)
        super.init()
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = "Settings"
        window.applyBezelChrome()
        window.backgroundColor = SettingsPalette.groundNS
        window.setContentSize(SettingsMetrics.windowSize)
        window.isReleasedWhenClosed = false
        window.delegate = self
    }

    var isVisible: Bool { window.isVisible }

    func show() {
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        // LSUIElement apps aren't frontmost by default; without this the
        // window opens behind whatever the user was in.
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        // End a temporary blank edit before reusing this window.
        window.makeFirstResponder(nil)
        // Don't lose a stepper change still waiting on the debounce.
        model.flush()
    }
}
