import AppKit
import XCTest

@MainActor
final class WindowPresentationTests: XCTestCase {
    private let autosave = "pmdr.test.windowPresentation"

    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "NSWindow Frame \(autosave)")
        super.tearDown()
    }

    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 400),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        return window
    }

    func test_restoreFrame_growsASavedFrameBelowTheContentMinimum() {
        let old = makeWindow()
        old.setContentSize(NSSize(width: 520, height: 380))
        old.setFrameTopLeftPoint(NSPoint(x: 100, y: 700))
        old.saveFrame(usingName: autosave)

        let window = makeWindow()
        window.contentMinSize = NSSize(width: 560, height: 360)
        window.restoreFrame(autosaveName: autosave)

        let content = window.contentRect(forFrameRect: window.frame)
        XCTAssertEqual(content.width, 560)
        XCTAssertEqual(content.height, 380, "height already met the minimum")
        XCTAssertEqual(window.frame.minX, 100)
        XCTAssertEqual(window.frame.maxY, 700, "keeps the top-left corner")
    }

    func test_restoreFrame_keepsASavedFrameThatMeetsTheMinimum() {
        let old = makeWindow()
        old.setContentSize(NSSize(width: 700, height: 500))
        old.saveFrame(usingName: autosave)

        let window = makeWindow()
        window.contentMinSize = NSSize(width: 560, height: 360)
        window.restoreFrame(autosaveName: autosave)

        XCTAssertEqual(window.contentRect(forFrameRect: window.frame).width, 700)
    }
}
