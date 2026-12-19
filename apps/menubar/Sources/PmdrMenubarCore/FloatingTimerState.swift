import Foundation
import Observation

/// State behind the floating timer overlay.
///
/// Timer data comes straight from `AppModel` (the single source of truth);
/// this type only adds what is local to the overlay — hover, the inline
/// "New project…" field — and the presentation the SwiftUI view reads
/// (uppercased phase, focus-block dots, which controls show). The view stays
/// thin: it reads these properties and calls the intents.
@MainActor
@Observable
public final class FloatingTimerState {
    /// One focus-block dot. `startsGroup` marks a long-break boundary so the
    /// view can widen the gap there.
    public struct Dot: Equatable, Identifiable, Sendable {
        public let id: Int
        public let isFilled: Bool
        public let startsGroup: Bool
    }

    public let model: AppModel

    /// Pointer is over the overlay's surface. Fed by the AppKit shell's
    /// tracking area (the panel is never key, so SwiftUI hover is unreliable).
    public var isHovered = false

    /// The shell chooses the side with room for the controls as the puck moves.
    public var expandsLeft = false
    /// The inline new-project field is open. The shell makes the panel key
    /// while this is true so the field can take typing.
    public private(set) var isAddingProject = false
    public var newProjectName = ""

    public init(model: AppModel) {
        self.model = model
    }

    // MARK: Presentation

    /// "FOCUS", "BREAK · PAUSED", "IDLE".
    public var phaseLabel: String { model.phaseLabel.uppercased() }

    public var projectName: String { model.displayProject ?? "No project" }
    public var hasProject: Bool { model.displayProject != nil }

    public var time: String { model.displayTime }
    public var tint: PhaseTint { model.phaseTint }
    /// Idle or paused — nothing is counting down.
    public var isMuted: Bool { model.phaseTint == .muted }

    public var primaryAction: AppModel.PrimaryAction { model.primaryAction }
    public var canStop: Bool { model.canStop }

    /// Hover reveals the controls; they stay up while the new-project field is
    /// open so moving the pointer away doesn't yank it mid-typing.
    public var showsControls: Bool { isHovered || isAddingProject }

    /// Changes only on discontinuous jumps (start, pause/resume, skip, phase
    /// change) — never on the per-second tick. The countdown animates on this.
    public struct Discontinuity: Equatable, Sendable {
        let action: AppModel.PrimaryAction
        let phase: Phase?
    }

    public var discontinuity: Discontinuity {
        Discontinuity(action: model.primaryAction, phase: model.activeSession?.phase)
    }

    public var dailyGoal: Int { max(1, model.config.dailyGoal) }
    public var completedFocusBlocks: Int { max(0, model.todayFocusBlocks) }

    /// Today's focus blocks against the daily goal, grouped by the long-break
    /// cadence. Completions beyond the goal fill every dot.
    public var dots: [Dot] {
        let goal = dailyGoal
        let cadence = max(1, model.config.longBreakEvery)
        let filled = min(completedFocusBlocks, goal)
        return (0 ..< goal).map { index in
            Dot(id: index, isFilled: index < filled, startsGroup: index > 0 && index % cadence == 0)
        }
    }

    public var dotsAccessibilityLabel: String {
        "\(completedFocusBlocks) of \(dailyGoal) focus blocks today"
    }

    public var projects: [String] { model.visibleProjects.map(\.name) }

    /// The project the picker marks as chosen: the active block's (nil means
    /// "None" while active), or the one Start would use while idle.
    public var selectedProject: String? { model.isIdle ? model.lastUsedProject : model.currentProject }

    public var commitTitle: String { model.isIdle ? "Start" : "Switch" }
    public var canCommitNewProject: Bool {
        !newProjectName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: Intents

    public func performPrimary() {
        model.performPrimary()
    }

    public func stop() {
        guard model.canStop else { return }
        model.stop()
    }

    /// Same as the popover: idle starts a block on `project`; active switches
    /// the running block to it (nil = unassigned).
    public func choose(_ project: String?) {
        if model.isIdle {
            model.start(project: project)
        } else {
            model.setProject(project)
        }
    }

    public func beginAddingProject() {
        newProjectName = ""
        isAddingProject = true
    }

    /// `AppModel.addProject` semantics: starts when idle, switches when active.
    /// A blank name keeps the field open.
    public func commitNewProject() {
        guard model.addProject(newProjectName) != nil else { return }
        cancelAddingProject()
    }

    public func cancelAddingProject() {
        newProjectName = ""
        isAddingProject = false
    }

    /// The panel was hidden: drop transient UI state.
    public func reset() {
        isHovered = false
        cancelAddingProject()
    }
}
