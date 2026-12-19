import AppKit
import SwiftUI

/// The Settings window's Bezel palette and metrics (Paper: Settings · v2).
/// The window is always dark, like the rest of Bezel.
enum SettingsPalette {
    static let ground = Color(hex: 0x17181C)
    static let card = Color(hex: 0x232429)
    static let hairline = Color(hex: 0x35363C)
    static let text = Bezel.ink
    static let secondaryText = Color(hex: 0xA1A3AB)
    static let tertiaryText = Color(hex: 0x7C7E85)
    /// Fill behind the sound cards' play buttons.
    static let control = Color(hex: 0x3A3B42)
    static let focus = Bezel.amber
    static let shortBreak = Color(hex: 0x4A5866)
    static let longBreak = Bezel.moon

    static let groundNS = NSColor(srgbRed: 0x17 / 255, green: 0x18 / 255, blue: 0x1C / 255, alpha: 1)
}

enum SettingsMetrics {
    static let windowWidth: CGFloat = 440
    static let contentWidth: CGFloat = 400
    static let rowHeight: CGFloat = 39
    static let cardInset: CGFloat = 11
    static let headerHeight: CGFloat = 28
    static let headerInset: CGFloat = 8
    static let sectionSpacing: CGFloat = 14
    static let unitWidth: CGFloat = 40
    static let stripHeight: CGFloat = 8
    static let stripGap: CGFloat = 2
    static let stripRadius: CGFloat = 2
    static let playButton: CGFloat = 28
}

enum SettingsFont {
    static let header = Font.system(size: 13, weight: .semibold)
    static let row = Font.system(size: 13)
    static let value = Font.system(size: 13, weight: .medium).monospacedDigit()
    static let caption = Font.system(size: 11)
    /// Geist Mono in the design; SF Mono stands in since the app bundles no fonts.
    static let captionMono = Font.system(size: 11, design: .monospaced)
}
