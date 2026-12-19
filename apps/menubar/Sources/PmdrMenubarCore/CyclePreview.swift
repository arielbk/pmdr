import Foundation

/// One full pomodoro cycle as Settings previews it: focus blocks separated by
/// short breaks, ending on the long break. Read-only, recomputed from the
/// current values on every change.
public struct CyclePreview: Equatable, Sendable {
    public enum Kind: Sendable {
        case focus, shortBreak, longBreak
    }

    public struct Segment: Equatable, Sendable {
        public let kind: Kind
        public let minutes: Int

        public init(kind: Kind, minutes: Int) {
            self.kind = kind
            self.minutes = minutes
        }
    }

    public let segments: [Segment]
    private let focusBlocks: Int

    public init(focusMinutes: Int, shortBreakMinutes: Int, longBreakMinutes: Int, longBreakEvery: Int) {
        let blocks = max(1, longBreakEvery)
        var segments: [Segment] = []
        for block in 0..<blocks {
            segments.append(Segment(kind: .focus, minutes: focusMinutes))
            segments.append(block == blocks - 1
                ? Segment(kind: .longBreak, minutes: longBreakMinutes)
                : Segment(kind: .shortBreak, minutes: shortBreakMinutes))
        }
        self.segments = segments
        focusBlocks = blocks
    }

    public init(values: SettingsValues) {
        self.init(focusMinutes: values[.focusMinutes], shortBreakMinutes: values[.shortBreakMinutes],
                  longBreakMinutes: values[.longBreakMinutes], longBreakEvery: values[.longBreakEvery])
    }

    public var totalMinutes: Int { segments.reduce(0) { $0 + $1.minutes } }

    /// "2h 10m", "45m", "2h".
    public var totalText: String {
        let hours = totalMinutes / 60, minutes = totalMinutes % 60
        switch (hours, minutes) {
        case (0, _): return "\(minutes)m"
        case (_, 0): return "\(hours)h"
        default: return "\(hours)h \(minutes)m"
        }
    }

    public var summary: String {
        "One cycle: \(focusBlocks) focus block\(focusBlocks == 1 ? "" : "s"), then a long break"
    }

    /// Each segment's width in a strip `width` wide with `gap` between
    /// segments, proportional to its minutes.
    public func widths(in width: CGFloat, gap: CGFloat) -> [CGFloat] {
        let total = CGFloat(totalMinutes)
        let available = max(0, width - gap * CGFloat(segments.count - 1))
        guard total > 0 else { return segments.map { _ in 0 } }
        return segments.map { available * CGFloat($0.minutes) / total }
    }
}
