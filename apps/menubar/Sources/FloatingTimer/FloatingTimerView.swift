import AppKit
import PmdrMenubarCore
import SwiftUI

/// What the floating timer can ask its host to do beyond `FloatingTimerState`
/// intents.
struct FloatingTimerViewActions {
    var hide: () -> Void
    var open: (AppDestination) -> Void
    var quit: () -> Void
}

/// The floating timer overlay: phase, project, a large countdown and today's
/// focus-block dots. Hover swaps the project label for a picker and the dots
/// for timer controls, and reveals close / overflow buttons in the corners.
///
/// Thin by design — reads `FloatingTimerState` and calls its intents.
struct FloatingTimerView: View {
    @Bindable var state: FloatingTimerState
    let actions: FloatingTimerViewActions

    /// The visible surface; the hosting panel adds the shadow margin.
    static let visualSize = CGSize(width: 240, height: 136)

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFieldFocused: Bool

    private var slotWidth: CGFloat { Self.visualSize.width - Spacing.md * 2 }

    var body: some View {
        VStack(spacing: Spacing.xxs) {
            Text(state.phaseLabel)
                .font(PmdrFont.badge)
                .kerning(0.6)
                .foregroundStyle(state.isMuted ? .tertiary : .secondary)

            projectSlot
                .frame(width: slotWidth, height: 22)

            countdown
                .padding(.bottom, Spacing.xxs)

            bottomSlot
                .frame(width: slotWidth, height: 24)
        }
        // Horizontal inset only: the stack centres vertically in the surface,
        // as the AppKit overlay did, so the 36 pt countdown has room to breathe.
        .padding(.horizontal, Spacing.md)
        .frame(width: Self.visualSize.width, height: Self.visualSize.height)
        .background(WindowDragArea())
        .overlay(alignment: .topLeading) {
            if state.showsControls {
                closeButton
                    .padding(Spacing.sm)
                    .transition(.opacity)
            }
        }
        .overlay(alignment: .topTrailing) {
            if state.showsControls {
                overflowMenu
                    .padding(Spacing.sm)
                    .transition(.opacity)
            }
        }
        .overlaySurface()
        // Hover reveals fade only — opacity is fine under Reduce Motion too.
        .animation(Motion.hover, value: state.showsControls)
        .animation(Motion.snappy, value: state.isAddingProject)
    }

    // MARK: Countdown

    /// The per-second tick never animates: `discontinuity` only changes on
    /// start, pause/resume, skip and phase change, so only those roll the
    /// digits and cross-fade the phase color.
    private var countdown: some View {
        Text(state.time)
            .font(PmdrFont.timerOverlay)
            .foregroundStyle(PmdrColor.phase(state.tint))
            .contentTransition(.numericText(countsDown: true))
            .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: state.discontinuity)
            .accessibilityLabel("\(state.phaseLabel.capitalized), \(state.time)")
    }

    // MARK: Project

    @ViewBuilder
    private var projectSlot: some View {
        if state.isAddingProject {
            newProjectField
                .transition(.opacity)
        } else if state.showsControls {
            projectPicker
                .transition(.opacity)
        } else {
            Text(state.projectName)
                .font(PmdrFont.subtitle)
                .foregroundStyle(state.hasProject ? .secondary : .tertiary)
                .lineLimit(1)
                .truncationMode(.tail)
                .transition(.opacity)
        }
    }

    /// Idle: picking a project starts a block on it. Active: switches the
    /// running block's project. Same as the popover.
    private var projectPicker: some View {
        Menu {
            if state.projects.isEmpty {
                Text("No projects")
            }
            ForEach(state.projects, id: \.self) { name in
                Button {
                    state.choose(name)
                } label: {
                    if name == state.selectedProject {
                        Label(name, systemImage: "checkmark")
                    } else {
                        Text(name)
                    }
                }
            }
            Divider()
            Button {
                state.choose(nil)
            } label: {
                if !state.model.isIdle && state.selectedProject == nil {
                    Label("None", systemImage: "checkmark")
                } else {
                    Text("None")
                }
            }
            Button("New project…") {
                state.beginAddingProject()
            }
        } label: {
            Text(state.projectName)
                .font(PmdrFont.subtitle)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
        .fixedSize()
        .frame(maxWidth: slotWidth)
        .foregroundStyle(.secondary)
        .help("Change project")
    }

    private var newProjectField: some View {
        HStack(spacing: Spacing.xs) {
            TextField("New project", text: $state.newProjectName)
                .textFieldStyle(.plain)
                .font(PmdrFont.subtitle)
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, 3)
                .background(
                    PmdrColor.rowHighlight,
                    in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                )
                .focused($isFieldFocused)
                .onSubmit { state.commitNewProject() }
                .onExitCommand { state.cancelAddingProject() }
                .task {
                    // The shell makes the panel key on the same change that
                    // inserted this field; focus once that has landed.
                    await Task.yield()
                    isFieldFocused = true
                }
            Button(state.commitTitle) { state.commitNewProject() }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .disabled(!state.canCommitNewProject)
        }
    }

    // MARK: Dots / controls

    @ViewBuilder
    private var bottomSlot: some View {
        if state.showsControls {
            controls
                .transition(.opacity)
        } else {
            dots
                .transition(.opacity)
        }
    }

    private var controls: some View {
        HStack(spacing: Spacing.sm) {
            Button {
                state.performPrimary()
            } label: {
                Label {
                    Text(state.primaryAction.title)
                } icon: {
                    Image(systemName: state.primaryAction.systemImage)
                        .contentTransition(.symbolEffect(.replace))
                }
            }
            Button {
                state.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .disabled(!state.canStop)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .font(.caption.weight(.medium))
        .animation(Motion.snappy, value: state.primaryAction)
    }

    private var dots: some View {
        HStack(spacing: FocusDot.spacing) {
            ForEach(state.dots) { dot in
                FocusDot(isFilled: dot.isFilled, isMuted: state.isMuted)
                    .padding(.leading, dot.startsGroup ? FocusDot.groupGap - FocusDot.spacing : 0)
            }
        }
        // A dot filling is a small celebratory moment: bouncy, unless Reduce
        // Motion, where the fill simply appears.
        .animation(Motion.unlessReduced(Motion.bouncy, reduceMotion), value: state.dots)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(state.dotsAccessibilityLabel)
    }

    // MARK: Corner buttons

    private var closeButton: some View {
        Button(action: actions.hide) {
            Image(systemName: "xmark.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(.tertiary)
        }
        .buttonStyle(.plain)
        .help("Hide timer")
        .accessibilityLabel("Hide timer")
    }

    /// The app menu minus the timer controls the overlay already shows. The
    /// status item can be swallowed by the notch on a crowded menu bar, and the
    /// overlay has its own global hotkey, so this doubles as the way in.
    private var overflowMenu: some View {
        Menu {
            Button("Settings…") { actions.open(.settings) }
            Button("Insights…") { actions.open(.insights) }
            Button("Manage projects…") { actions.open(.manageProjects) }
            Divider()
            Button("Quit pmdr", action: actions.quit)
        } label: {
            Image(systemName: "ellipsis.circle.fill")
                .font(.system(size: 13))
                .foregroundStyle(.tertiary)
        }
        // `.borderlessButton` tints the label itself and ignores
        // `foregroundStyle`; a plain button-style menu keeps it grey like the
        // close button.
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Settings, insights and projects")
        .accessibilityLabel("More")
    }
}

/// One focus block. Filling pops it from slightly small to full size.
private struct FocusDot: View {
    let isFilled: Bool
    let isMuted: Bool

    /// Matches the AppKit overlay's 11 pt ●/○ glyphs and their spacing.
    static let diameter: CGFloat = 9
    static let spacing: CGFloat = 5
    static let groupGap: CGFloat = 11

    var body: some View {
        Circle()
            .fill(isFilled ? PmdrColor.break.opacity(isMuted ? 0.4 : 1) : .clear)
            .overlay {
                Circle().strokeBorder(isFilled ? .clear : PmdrColor.emptyDot, lineWidth: 1.2)
            }
            .frame(width: Self.diameter, height: Self.diameter)
            .scaleEffect(isFilled ? 1 : 0.86)
    }
}

/// Lets empty parts of the surface drag the window. Placed as a background, so
/// SwiftUI controls above it keep their clicks; only misses fall through.
private struct WindowDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}
