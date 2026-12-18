import SwiftUI

/// Capture-panel type styles and motion, layered on the shared tokens.
enum CaptureFont {
    /// The note being typed.
    static let input = Font.system(size: 15)
    /// `Today · N` disclosure control.
    static let control = Font.system(size: 12, weight: .medium).monospacedDigit()
    /// A note in the history.
    static let note = Font.system(size: 13)
    /// A note's capture time.
    static let noteTime = Font.system(size: 11).monospacedDigit()
    /// "No notes yet" / "Notes unavailable".
    static let placeholder = Font.system(size: 12)
}

extension Motion {
    /// History container growing/shrinking.
    static let captureContainer = Animation.smooth(duration: 0.28)
    /// History rows fading in once the container is moving.
    static let captureContentIn = Animation.easeOut(duration: 0.18)
    /// History rows leaving before the container shrinks — quicker than entry.
    static let captureContentOut = Animation.easeOut(duration: 0.1)
    /// Overlap: content starts this long after the container on open, and the
    /// container starts this long after the content on close.
    static let captureStagger: Double = 0.06
}
