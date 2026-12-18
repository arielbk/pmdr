import SwiftUI

/// Motion presets. Rules (see docs/swiftui-migration/brief.md):
/// - Every animation needs a purpose; when in doubt, don't animate.
/// - Springs, not curves. Nothing UI-blocking over 0.35 s.
/// - The per-second countdown never animates; use `.numericText()` only on
///   discontinuous jumps (start, skip, phase change).
/// - Keyboard-summoned panels appear in ≤150 ms and dismiss faster.
/// - Respect Reduce Motion: pass `reduceMotion` to drop movement/scale.
enum Motion {
    /// UI response to a click/press: button state, badge swaps, toggles.
    static let snappy = Animation.snappy(duration: 0.2)
    /// Layout or size changes: rows inserting, containers resizing.
    static let smooth = Animation.smooth(duration: 0.3)
    /// Small celebratory moments only (a focus dot filling).
    static let bouncy = Animation.bouncy(duration: 0.3)
    /// Hotkey-summoned panels appearing. Fast enough never to block typing.
    static let panelAppear = Animation.snappy(duration: 0.15)
    /// Hover reveals: fade only.
    static let hover = Animation.easeOut(duration: 0.12)

    /// `animation`, or nil when Reduce Motion is on — use for movement/scale.
    /// Opacity-only changes can keep animating under Reduce Motion.
    static func unlessReduced(_ animation: Animation, _ reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }
}

extension AnyTransition {
    /// Entrance for hotkey-summoned content: fade + scale from 0.97; exit is a
    /// plain fade (exits are quicker and simpler than entrances).
    static var panelEnter: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.97)),
            removal: .opacity
        )
    }

    /// Inline content revealed below a control (e.g. the New project field).
    static var reveal: AnyTransition {
        .asymmetric(
            insertion: .opacity.combined(with: .move(edge: .top)),
            removal: .opacity
        )
    }

    /// Reduce-Motion-aware version of `reveal`: opacity only.
    static func reveal(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : reveal
    }
}
