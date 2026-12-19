import AppKit
import SwiftUI

/// Geist Mono (Resources/Fonts, SIL OFL 1.1) for the small figures the Bezel
/// designs set in mono: the cycle total, Insights hours, tooltip percentages
/// and the agent hint. The countdown stays SF Pro.
enum BezelFont {
    static let geistMonoName = "GeistMono-Regular"

    /// Registers the bundled face for this process on first use. Falls back to
    /// SF Mono when the font isn't in the bundle (e.g. in unit tests).
    static let geistMonoAvailable: Bool = {
        if NSFont(name: geistMonoName, size: 12) != nil { return true }
        let bundles = [Bundle.main] + Bundle.allBundles
        guard let url = bundles.lazy
            .compactMap({ $0.url(forResource: geistMonoName, withExtension: "otf") }).first
        else { return false }
        CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        return NSFont(name: geistMonoName, size: 12) != nil
    }()

    static func mono(size: CGFloat) -> Font {
        geistMonoAvailable
            ? Font.custom(geistMonoName, fixedSize: size)
            : Font.system(size: size, design: .monospaced)
    }
}
