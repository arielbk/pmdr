import AppKit
import PmdrMenubarCore
import SwiftUI

/// SwiftUI wrapper for `NSVisualEffectView` — the real behind-window blur that
/// `.background(.material)` can't give a transparent panel.
struct VisualEffectBackground: NSViewRepresentable {
    var material: NSVisualEffectView.Material
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow
    var state: NSVisualEffectView.State = .active
    /// Forces the material's appearance (e.g. `.darkAqua`); nil inherits.
    var appearanceName: NSAppearance.Name?

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.isEmphasized = true
        update(view)
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        update(view)
    }

    private func update(_ view: NSVisualEffectView) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = state
        view.appearance = appearanceName.flatMap(NSAppearance.init(named:))
    }
}

/// SwiftUI port of `OverlaySurface.apply(to:)`: blur, stabilising graphite
/// tint, hairline border, continuous corner radius and a soft shadow, with the
/// subtree forced to dark appearance so semantic colors read against it.
struct OverlaySurfaceModifier: ViewModifier {
    var surface: OverlaySurface

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: surface.cornerRadius, style: .continuous)
        content
            .background {
                ZStack {
                    VisualEffectBackground(
                        material: surface.material,
                        blendingMode: surface.blendingMode,
                        state: surface.effectState,
                        appearanceName: surface.appearanceName
                    )
                    Color(nsColor: surface.tintColor)
                }
                .clipShape(shape)
            }
            .overlay {
                shape.strokeBorder(Color(nsColor: surface.borderColor), lineWidth: surface.borderWidth)
            }
            .clipShape(shape)
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
            .environment(\.colorScheme, surface.appearanceName == .darkAqua ? .dark : .light)
    }
}

extension View {
    /// Draws this view on pmdr's floating-overlay material.
    ///
    /// Host it in a clear, non-opaque panel (`OverlaySurface.configure(_:)`)
    /// and leave `surface.shadowMargin` of transparent padding around it so
    /// the shadow isn't clipped by the window bounds.
    func overlaySurface(_ surface: OverlaySurface = .standard) -> some View {
        modifier(OverlaySurfaceModifier(surface: surface))
    }
}

/// The Bezel glass shared by the popover's floating siblings (capture panel,
/// floating timer): native popover blur under the Bezel tint, a soft double
/// shadow and a top-lit hairline border.
struct BezelGlassSurface<S: InsettableShape>: ViewModifier {
    let shape: S

    func body(content: Content) -> some View {
        content
            .clipShape(shape)
            .background {
                ZStack {
                    VisualEffectBackground(material: .popover, appearanceName: .darkAqua)
                    BezelGlassTint()
                }
                .clipShape(shape)
                .allowsHitTesting(false)
                .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                .shadow(color: .black.opacity(0.52), radius: 11, y: 5)
            }
            .overlay { shape.strokeBorder(BezelGlassBorder.gradient, lineWidth: 1).allowsHitTesting(false) }
            .environment(\.colorScheme, .dark)
    }
}

enum BezelGlassBorder {
    // Floating surfaces sit above arbitrary desktop content, including dark editors.
    static let gradient = LinearGradient(
        colors: [Color.white.opacity(0.20), Color.white.opacity(0.13), Color.white.opacity(0.11)],
        startPoint: .top, endPoint: .bottom
    )
}

extension View {
    /// Draws this view on the Bezel glass the popover uses.
    func bezelGlassSurface<S: InsettableShape>(_ shape: S) -> some View {
        modifier(BezelGlassSurface(shape: shape))
    }
}
