import AppKit
import PmdrMenubarCore
import SwiftUI

// Shared visual tokens for every SwiftUI surface (popover, floating timer,
// capture panel, windows). Use these instead of literals so the whole app can
// be retuned from one place.

// MARK: - Color

/// Semantic colors. Phase colors match the floating timer's AppKit palette
/// (`systemRed` / `systemGreen` / secondary label) so ported and unported
/// surfaces agree.
enum PmdrColor {
    /// A focus block is counting down.
    static let focus = Color(nsColor: .systemRed)
    /// A break is counting down.
    static let `break` = Color(nsColor: .systemGreen)
    /// Idle or paused — nothing is counting down.
    static let muted = Color.secondary
    /// Something needs the user's attention (e.g. notifications are off).
    static let warning = Color(nsColor: .systemOrange)
    /// Hover/pressed fill for plain rows.
    static let rowHighlight = Color.primary.opacity(0.08)
    /// Unfilled track behind progress rings and bars.
    static let track = Color.primary.opacity(0.1)

    static func phase(_ tint: PhaseTint) -> Color {
        switch tint {
        case .focus: return focus
        case .break: return `break`
        case .muted: return muted
        }
    }
}

// MARK: - Spacing

/// 4-pt spacing scale.
enum Spacing {
    static let xxs: CGFloat = 2
    static let xs: CGFloat = 4
    static let sm: CGFloat = 8
    static let md: CGFloat = 12
    static let lg: CGFloat = 16
    static let xl: CGFloat = 24
}

// MARK: - Corner radius

/// Corner radii. Always pair with `style: .continuous`.
enum Radius {
    /// Hover highlights on rows and small chips.
    static let row: CGFloat = 6
    /// Controls and inline fields.
    static let control: CGFloat = 8
    /// Cards inside windows.
    static let card: CGFloat = 12
    /// Floating overlays — matches `OverlaySurface.standard.cornerRadius`.
    static let overlay: CGFloat = OverlaySurface.standard.cornerRadius
}

// MARK: - Type

/// Type styles. Anything that shows a changing number uses a
/// `monospacedDigit()` style so its width never jitters as it ticks.
enum PmdrFont {
    /// The big countdown in the popover ring.
    static let timerHero = Font.system(size: 44, weight: .light, design: .rounded).monospacedDigit()
    /// The floating timer's countdown.
    static let timerOverlay = Font.system(size: 28, weight: .medium, design: .rounded).monospacedDigit()
    /// Small inline countdowns and counters (e.g. "3 / 8 today").
    static let counter = Font.caption.monospacedDigit()
    /// Uppercase-ish phase badges.
    static let badge = Font.caption.weight(.semibold)
    /// Secondary line under a headline (project name).
    static let subtitle = Font.callout

    /// The menu-bar title: system menu-bar font with monospaced digits. AppKit,
    /// because the status item title is an `NSAttributedString`.
    static var menuBarTitle: NSFont {
        NSFont.monospacedDigitSystemFont(
            ofSize: NSFont.menuBarFont(ofSize: 0).pointSize,
            weight: .regular
        )
    }
}
