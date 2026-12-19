import PmdrMenubarCore
import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 255) / 255,
                  green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

enum Bezel {
    static let ground = Color(hex: 0x141518)
    static let ink = Color(hex: 0xEDEDEA)
    static let amber = Color(hex: 0xF0B34A)
    static let moon = Color(hex: 0x9CC3E0)
    static let track = Color(hex: 0x2A2C32)
}

/// The palette every Bezel window (Settings, Projects, Insights) shares.
/// Each window's own tokens point here; anything one window alone uses
/// stays in its tokens file.
enum BezelWindowPalette {
    static let ground = Color(hex: 0x17181C)
    static let card = Color(hex: 0x232429)
    /// Hairlines on cards (row rules, chart axis) and around fields.
    static let hairline = Color(hex: 0x35363C)
    static let ink = Bezel.ink
    static let secondaryInk = Color(hex: 0xA1A3AB)
    static let tertiaryInk = Color(hex: 0x7C7E85)
}

/// Shared tint above the system blur, including the popover chevron.
struct BezelGlassTint: View {
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        Color(hex: 0x101115)
            .opacity(reduceTransparency ? 1 : 0.83)
            .allowsHitTesting(false)
    }
}

enum BezelPhase {
    case idle, focus, paused, breakTime

    @MainActor init(model: AppModel) {
        if model.isBreakReady { self = .breakTime }
        else if model.isPaused { self = .paused }
        else if model.isIdle { self = .idle }
        else { self = model.activeSession?.phase == .break ? .breakTime : .focus }
    }

    var ground: Color { self == .breakTime ? Color(hex: 0x101216) : Bezel.ground }

    var accent: Color {
        switch self {
        case .idle: Color(hex: 0x7C7E85)
        case .focus: Bezel.amber
        case .paused: Color(hex: 0x6A6C73)
        case .breakTime: Bezel.moon
        }
    }

    fileprivate func tickColor(remaining: Bool, compact: Bool) -> Color {
        if !compact {
            switch self {
            case .idle: return Color(hex: 0x64666E)
            case .paused: return Color(hex: remaining ? 0x61636B : 0x42454C)
            default: return Color(hex: remaining ? 0x777A82 : 0x45474F)
            }
        }
        return switch self {
        case .idle: Color(hex: 0x45474E)
        case .paused: Color(hex: remaining ? 0x45474D : 0x2A2C31)
        case .breakTime: Color(hex: remaining ? 0x4E5560 : 0x2A2D33)
        default: Color(hex: remaining ? 0x5E6067 : 0x2E3036)
        }
    }
}

/// A clockwise arc from noon. The puck and its hover state keep hairline
/// strokes at native size, even though their tick lengths are shorter.
struct BezelDial: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let phase = BezelPhase(model: model)
        if model.isIdle || model.isPaused || reduceMotion {
            DialFace(phase: phase, progress: 1 - model.progress)
        } else {
            // Scale cadence to the distance the end marker travels. Only
            // this canvas redraws, leaving labels and controls at 1 Hz.
            let duration = Double(model.activeSession?.durationMs ?? 0) / 1000
            TimelineView(.animation(minimumInterval: min(0.25, max(1.0 / 30, duration / 2400)))) { _ in
                DialFace(phase: phase, progress: 1 - model.continuousProgress)
            }
        }
    }
}

private struct DialFace: View {
    let phase: BezelPhase
    /// Fraction remaining, not elapsed.
    let progress: Double

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height) - 4
            let compact = side <= 96
            let hover = side <= 64
            let radius = side / 2 - (compact ? 2 : 5)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let fraction = phase == .idle ? 0 : min(1, max(0, progress))
            let moon = compact && phase == .breakTime

            func point(_ turn: Double, _ r: CGFloat) -> CGPoint {
                let angle = CGFloat(turn * 2 * Double.pi)
                return CGPoint(x: center.x + r * sin(angle), y: center.y - r * cos(angle))
            }
            func disk(_ at: CGPoint, _ r: CGFloat) -> Path {
                Path(ellipseIn: CGRect(x: at.x - r, y: at.y - r, width: 2 * r, height: 2 * r))
            }

            let track = compact ? (moon ? Color(hex: 0x23262C) : Bezel.track) : Color(hex: 0x41434B)
            context.stroke(disk(center, radius), with: .color(track),
                           lineWidth: 1)
            let count = phase == .breakTime ? 5 : 25
            let outer = radius - (hover ? 4 : compact ? 5 : 8)
            for i in 0..<count {
                let major = count == 5 || i.isMultiple(of: 5)
                let length: CGFloat = major ? (hover ? 4.5 : compact ? 5 : 7) : (hover ? 2.5 : compact ? 2.75 : 4)
                let turn = Double(i) / Double(count)
                var tick = Path()
                tick.move(to: point(turn, outer - length))
                tick.addLine(to: point(turn, outer))
                let tint = phase.tickColor(remaining: turn < fraction, compact: compact)
                context.stroke(tick, with: .color(tint),
                               style: StrokeStyle(lineWidth: major ? 1.3 : 1, lineCap: .round))
            }

            if fraction > 0 {
                var arc = Path()
                arc.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                           endAngle: .degrees(fraction * 360 - 90), clockwise: false)
                context.stroke(arc, with: .color(phase.accent),
                               style: StrokeStyle(lineWidth: moon ? 1.25 : 1.5, lineCap: .round))
            }
            let marker = disk(point(fraction, radius), hover ? 2.5 : compact ? 2.75 : 3.5)
            if phase == .idle || phase == .paused {
                context.fill(marker, with: .color(phase.ground))
                context.stroke(marker, with: .color(phase.accent),
                               lineWidth: phase == .paused ? 1.5 : compact ? 1.1 : 1.2)
            } else {
                context.fill(marker, with: .color(phase.accent))
            }
        }
        .padding(-2) // Leave room for the puck marker outside its track.
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
