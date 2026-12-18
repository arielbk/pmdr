import AppKit
import SwiftUI

/// Categorical project colors for Insights charts. Indexed by
/// `InsightsViewModel.colorIndex(for:)` — the range-wide order — so a project
/// keeps its color when the chart is filtered.
enum ProjectPalette {
    static let colors: [Color] = [
        Color(nsColor: .systemBlue),
        Color(nsColor: .systemPurple),
        Color(nsColor: .systemTeal),
        Color(nsColor: .systemOrange),
        Color(nsColor: .systemPink),
        Color(nsColor: .systemIndigo),
        Color(nsColor: .systemGreen),
        Color(nsColor: .systemBrown),
    ]

    static func color(at index: Int) -> Color { colors[index % colors.count] }
}

/// Surfaces inside regular (non-overlay) windows.
enum WindowSurface {
    /// Card fill that follows light/dark appearance.
    static let card = Color(nsColor: .controlBackgroundColor)
    /// Hairline around cards so they read on the window background.
    static let cardBorder = Color.primary.opacity(0.06)
}

extension View {
    /// Rounded, appearance-aware card used by window content (Insights).
    func windowCard(padding: CGFloat = Spacing.md) -> some View {
        let shape = RoundedRectangle(cornerRadius: Radius.card, style: .continuous)
        return self
            .padding(padding)
            .background(WindowSurface.card, in: shape)
            .overlay { shape.strokeBorder(WindowSurface.cardBorder, lineWidth: 1) }
    }
}
