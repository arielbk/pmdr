import AppKit
import SwiftUI

/// The Settings window's Bezel palette and metrics (Paper: Settings ·
/// Directions, "B · Sidebar").
/// The window is always dark, like the rest of Bezel.
enum SettingsPalette {
    static let ground = BezelWindowPalette.ground
    static let sidebar = Color(hex: 0x1E1F24)
    static let divider = Bezel.track
    static let card = BezelWindowPalette.card
    static let hairline = BezelWindowPalette.hairline
    static let text = BezelWindowPalette.ink
    static let secondaryText = BezelWindowPalette.secondaryInk
    static let tertiaryText = BezelWindowPalette.tertiaryInk
    /// Fill behind the sound cards' play buttons.
    static let control = Color(hex: 0x3A3B42)
    static let focus = Bezel.amber
    static let shortBreak = Color(hex: 0x4A5866)
    static let longBreak = Bezel.moon

    static let groundNS = NSColor(srgbRed: 0x17 / 255, green: 0x18 / 255, blue: 0x1C / 255, alpha: 1)
}

enum SettingsMetrics {
    static let windowSize = CGSize(width: 720, height: 520)
    static let sidebarWidth: CGFloat = 188
    /// Room for the window's traffic lights above the sidebar list.
    static let sidebarTopInset: CGFloat = 56
    static let paneInset: CGFloat = 32
    static let groupSpacing: CGFloat = 22
    static let rowHeight: CGFloat = 46
    static let cardInset: CGFloat = 16
    static let unitWidth: CGFloat = 44
    static let stripHeight: CGFloat = 16
    static let stripGap: CGFloat = 3
    static let stripRadius: CGFloat = 4
    /// Extra space above and below the cycle strip, on top of `groupSpacing`.
    static let stripMargin: CGFloat = 10
    /// Rows with a second line of text.
    static let detailRowHeight: CGFloat = 60
    static let swatch: CGFloat = 10
    static let playButton: CGFloat = 32
    static let recorderWidth: CGFloat = 92
}

enum SettingsFont {
    static let title = Font.system(size: 20, weight: .semibold)
    static let header = Font.system(size: 13, weight: .semibold)
    static let row = Font.system(size: 13)
    static let value = Font.system(size: 13, weight: .medium).monospacedDigit()
    static let caption = Font.system(size: 12)
    static let captionMono = BezelFont.mono(size: 12)
}
