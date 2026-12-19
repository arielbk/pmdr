/// The phase determines the ring weight, while pausing mutes the arc and
/// countdown. VoiceOver also announces which phase is on hold.
public struct MenuBarIconStyle: Equatable, Hashable, Sendable {
    public let phase: Phase?
    public let isDimmed: Bool

    public var accessibilityLabel: String {
        guard let phase else { return "pmdr — idle" }
        return "pmdr — \(phase.rawValue)" + (isDimmed ? ", paused" : "")
    }

    public init(status: Status) {
        switch status {
        case .idle:
            phase = nil
            isDimmed = false
        case .running(let active):
            phase = active.phase
            isDimmed = false
        case .paused(let active):
            phase = active.phase
            isDimmed = true
        }
    }
}
