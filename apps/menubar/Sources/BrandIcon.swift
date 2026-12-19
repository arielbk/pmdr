import AppKit
import PmdrMenubarCore

enum BrandIcon {
    static let menuBarSize = NSSize(width: 16, height: 16)

    /// Draw at the display's backing scale. AppKit uses only the alpha channel
    /// of the template, so the ring follows the menu bar on any wallpaper.
    static func templateImage(
        _ style: MenuBarIconStyle,
        remaining: Double,
        size: NSSize = menuBarSize
    ) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.saveGState()
            defer { context.restoreGState() }
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / 16, y: rect.height / 16)
            context.setLineCap(.round)
            let ring = CGRect(x: 2, y: 2, width: 12, height: 12)
            context.setStrokeColor(gray: 0, alpha: 1)
            guard let phase = style.phase else {
                context.setLineWidth(1.2)
                context.strokeEllipse(in: ring)
                return true
            }

            let hairline = phase == .break && !style.isDimmed
            context.setStrokeColor(gray: 0, alpha: 0.28)
            context.setLineWidth(hairline ? 0.8 : 1.5)
            context.strokeEllipse(in: ring)
            if remaining > 0 {
                context.setStrokeColor(gray: 0, alpha: style.isDimmed ? 0.55 : 1)
                context.setLineWidth(style.isDimmed ? 1.5 : (hairline ? 1 : 2))
                context.addArc(
                    center: CGPoint(x: 8, y: 8), radius: 6,
                    startAngle: .pi / 2, endAngle: .pi / 2 - 2 * .pi * min(1, remaining),
                    clockwise: true
                )
                context.strokePath()
            }

            // Keep the pause glyph at full contrast, even at the end of a block.
            if style.isDimmed {
                context.setFillColor(gray: 0, alpha: 1)
                for x in [5.9, 8.7] {
                    context.addPath(CGPath(
                        roundedRect: CGRect(x: x, y: 5.5, width: 1.4, height: 5),
                        cornerWidth: 0.5, cornerHeight: 0.5, transform: nil
                    ))
                }
                context.fillPath()
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// Keep adjacent status items stationary while the seconds tick.
    static func menuBarTitle(_ text: String, dimmed: Bool) -> NSAttributedString {
        NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .medium),
                .foregroundColor: NSColor.labelColor.withAlphaComponent(dimmed ? 0.55 : 1),
                .baselineOffset: -1,
            ]
        )
    }
}
