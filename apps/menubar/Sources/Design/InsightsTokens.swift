import AppKit
import SwiftUI

/// Palette for the Projects and Insights windows (Paper: Bezel · Windows,
/// third row). Both windows are always dark.
enum WindowPalette {
    /// Insights window ground.
    static let ground = BezelWindowPalette.ground
    /// Projects window detail pane ground.
    static let detailGround = Color(hex: 0x141518)
    /// Projects window sidebar.
    static let sidebar = Color(hex: 0x101114)
    /// Hairlines inside the Projects window (sidebar edge, actions rule).
    static let divider = Color(hex: 0x212328)
    static let card = BezelWindowPalette.card
    /// Hairlines on cards (row rules, chart axis) and around fields.
    static let hairline = BezelWindowPalette.hairline
    static let field = Color(hex: 0x1C1D22)
    static let selectedRow = Color(hex: 0x22242A)
    static let buttonBorder = Color(hex: 0x2E3036)
    static let linkUnderline = Color(hex: 0x3A3C42)
    static let hoveredWeek = Color(hex: 0x2C2D33)
    /// Paper's selected segment: neutral, never the system accent.
    static let selectedSegment = NSColor(srgbRed: 0x45 / 255, green: 0x46 / 255, blue: 0x4D / 255, alpha: 1)
    static let tooltip = Color(hex: 0x2E2F36)
    static let tooltipBorder = Color(hex: 0x3E3F46)

    static let ink = BezelWindowPalette.ink
    static let secondaryInk = BezelWindowPalette.secondaryInk
    static let tertiaryInk = BezelWindowPalette.tertiaryInk
    /// Section labels in the sidebar and archived projects.
    static let quietInk = Color(hex: 0x55575D)
}

/// Type styles for the Projects and Insights windows. SF Pro stands in for
/// Paper's Inter; Geist Mono goes through `mono(_:)`.
enum WindowFont {
    static let sectionLabel = Font.system(size: 11, weight: .semibold)
    static let sectionTracking: CGFloat = 1.1
    static let row = Font.system(size: 13)
    static let rowSelected = Font.system(size: 13, weight: .medium)
    static let nameField = Font.system(size: 15, weight: .medium)
    static let body = Font.system(size: 12)
    static let bodyEmphasis = Font.system(size: 12, weight: .medium)
    static let heading = Font.system(size: 13, weight: .semibold)
    static let caption = Font.system(size: 11)
    /// Paper's Geist Mono (weekly hours, tooltip percentages, the agent
    /// hint). The single place to point at the bundled font.
    static func mono(_ size: CGFloat) -> Font { BezelFont.mono(size: size) }
    static let value = mono(12)
    static let smallValue = mono(11)
}

enum WindowRadius {
    static let card: CGFloat = 12
    static let row: CGFloat = 7
    static let field: CGFloat = 8
    static let tooltip: CGFloat = 10
}

extension View {
    /// The Insights cards: flat #232429, 12pt corners, no border.
    func windowCard() -> some View {
        background(WindowPalette.card, in: RoundedRectangle(cornerRadius: WindowRadius.card, style: .continuous))
    }

    /// Uppercase section label ("ACTIVE", "NAME", "COLOUR").
    func sectionLabelStyle(_ color: Color) -> some View {
        font(WindowFont.sectionLabel)
            .tracking(WindowFont.sectionTracking)
            .textCase(.uppercase)
            .foregroundStyle(color)
    }
}
