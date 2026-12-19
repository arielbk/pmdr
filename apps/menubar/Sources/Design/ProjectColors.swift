import AppKit
import PmdrMenubarCore
import SwiftUI

/// The colour each `ProjectColorID` draws in (Paper: Bezel · Windows,
/// "Projects · v2" swatches). Every surface that shows a project uses these.
extension ProjectColorID {
    var hex: UInt32 {
        switch self {
        case .amber: 0xF0B34A
        case .moon: 0x9BC5E3
        case .violet: 0xBCA6E5
        case .sage: 0x99C8AF
        case .rose: 0xE8A3A0
        case .clay: 0xD9CF8C
        case .teal: 0x8FD1CF
        case .slate: 0xB8BAC0
        }
    }

    var color: Color { Color(hex: hex) }

    /// Display name for VoiceOver and tooltips.
    var title: String { rawValue.capitalized }

    /// Swatch order in the Projects pane: warm to cool, as drawn in Paper.
    static let swatchOrder: [ProjectColorID] = [.amber, .moon, .violet, .sage, .rose, .clay, .teal, .slate]

    /// A non-template dot for native menus, which tint SwiftUI shapes and
    /// template symbols with the menu's text colour.
    var menuImage: NSImage {
        let side: CGFloat = 8
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1).setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}

/// A project's colour dot.
struct ProjectDot: View {
    let color: ProjectColorID
    var size: CGFloat = 8

    var body: some View {
        Circle()
            .fill(color.color)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
