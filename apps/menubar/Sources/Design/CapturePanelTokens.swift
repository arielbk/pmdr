import SwiftUI

enum CaptureFont {
    static let input = Font.system(size: 15)
    static let control = Font.system(size: 12).monospacedDigit()
    static let note = Font.system(size: 13)
}

enum CaptureColor {
    // Capture sits above arbitrary desktop content, including dark editors.
    static let border = LinearGradient(
        colors: [Color.white.opacity(0.20), Color.white.opacity(0.13), Color.white.opacity(0.11)],
        startPoint: .top, endPoint: .bottom
    )
    static let divider = Color(hex: 0x35373F)
    static let track = Color(hex: 0x4B4D55)
    static let placeholder = Color(hex: 0xA1A3AB)
    static let active = Color(hex: 0xC4C6CD)
    static let hint = Color(hex: 0x91939D)
    static let time = Color(hex: 0x91939D)
    static let note = Color(hex: 0xC9CACD)
}

extension Motion {
    /// The top row stays pinned. Reveal rows just after the container starts moving.
    static let captureContainer = Animation.smooth(duration: 0.21)
    static let captureContentIn = Animation.easeOut(duration: 0.15)
    static let captureContentOut = Animation.easeOut(duration: 0.09)
    static let captureStagger: Double = 0.04
}
