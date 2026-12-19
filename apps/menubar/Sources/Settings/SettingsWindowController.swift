import AppKit
import PmdrMenubarCore
import SwiftUI

/// Thin AppKit shell for the Settings window: owns the `NSWindow`, hosts
/// `SettingsView`, and brings it to the front from the accessory app.
/// State lives in `SettingsModel`.
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    let model: SettingsModel
    private let window: NSWindow

    init(model: SettingsModel) {
        self.model = model
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        // The window follows the form's height (e.g. when the error row appears).
        hosting.sizingOptions = [.preferredContentSize]
        window = NSWindow(contentViewController: hosting)
        super.init()
        window.styleMask = [.titled, .closable]
        window.title = "Settings"
        // Bezel is dark-only: the title bar blends into the window's ground.
        window.appearance = NSAppearance(named: .darkAqua)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = SettingsPalette.groundNS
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
