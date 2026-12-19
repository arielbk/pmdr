import AppKit
import PmdrMenubarCore
import SwiftUI

struct FloatingTimerViewActions {
    var hide: () -> Void
    var open: (AppDestination) -> Void
    var quit: () -> Void
}

/// The compact puck gives a sense of time without a second countdown.
/// Hover to read the time and control the session, or right-click for app actions.
struct FloatingTimerView: View {
    @Bindable var state: FloatingTimerState
    let actions: FloatingTimerViewActions

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var isFieldFocused: Bool

    private var phase: BezelPhase { BezelPhase(model: state.model) }
    private var primaryTitle: String { state.model.isBreakReady ? "Start break" : state.primaryAction.title }
    private var stopTitle: String { state.model.isBreakReady ? "Skip break" : "Stop" }
    private var expanded: Bool { state.showsControls }

    var body: some View {
        let size = expanded ? FloatingTimerLayout.pill : FloatingTimerLayout.puck
        let diameter: CGFloat = expanded ? 64 : 80
        let anchor: Alignment = state.expandsLeft ? .trailing : .leading

        // Keep the dial on one axis. Only the mask and surface stretch. The
        // text keeps its final line width during a reveal or a fast reversal.
        BezelDial(model: state.model)
            .frame(width: diameter, height: diameter)
            .overlay { centerGlyph }
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(state.phaseLabel.capitalized), \(state.time), \(state.projectName)")
            .accessibilityValue(state.dotsAccessibilityLabel)
            .accessibilityAction(named: Text(primaryTitle)) { state.performPrimary() }
            .accessibilityAction(named: Text(stopTitle)) { state.stop() }
            .frame(width: FloatingTimerLayout.puck.width)
            .frame(width: size.width, height: size.height, alignment: anchor)
            .overlay(alignment: anchor) {
                if expanded {
                    details
                        .frame(width: 174)
                        .offset(x: state.expandsLeft ? -94 : 94)
                        .transition(.opacity)
                }
            }
            .background(WindowDragArea())
            .clipShape(Capsule())
            .background {
                Capsule()
                    .fill(PmdrColor.floatingBorder)
                    .shadow(color: .black.opacity(0.35), radius: 15, y: 10)
                    .overlay { Capsule().fill(phase.ground).padding(1) }
            }
            .contentShape(Capsule())
            .contextMenu {
                Button("Hide timer", action: actions.hide)
                Divider()
                Button("Settings…") { actions.open(.settings) }
                Button("Insights…") { actions.open(.insights) }
                Button("Manage projects…") { actions.open(.manageProjects) }
                Divider()
                Button("Quit pmdr", action: actions.quit)
            }
            .frame(maxWidth: .infinity, alignment: anchor)
            .animation(Motion.unlessReduced(FloatingTimerLayout.expansion, reduceMotion), value: expanded)
            .animation(Motion.unlessReduced(Motion.snappy, reduceMotion), value: state.isAddingProject)
            .environment(\.colorScheme, .dark)
    }

    /// Status only, never an affordance: the dial isn't clickable, so it
    /// carries no play glyph. Idle already reads from the resting ticks and
    /// hollow marker. Paused shows bars on the puck, and they give way to the
    /// real controls once the pill opens.
    @ViewBuilder private var centerGlyph: some View {
        if phase == .paused && !expanded {
            pauseBars(width: 3.5, height: 14, gap: 4)
                .foregroundStyle(PmdrColor.floatingPause)
                .transition(.opacity)
        }
    }

    private func pauseBars(width: CGFloat, height: CGFloat, gap: CGFloat) -> some View {
        HStack(spacing: gap) {
            RoundedRectangle(cornerRadius: 1.2).frame(width: width, height: height)
            RoundedRectangle(cornerRadius: 1.2).frame(width: width, height: height)
        }
    }

    @ViewBuilder private var details: some View {
        if state.isAddingProject {
            newProjectField
        } else {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.time)
                        .font(PmdrFont.timerOverlay)
                        .tracking(-0.6)
                        .foregroundStyle(Bezel.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                        .frame(height: 34)
                        .contentTransition(.numericText(countsDown: true))
                        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: state.discontinuity)
                    projectPicker
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                controls
            }
        }
    }

    private var projectPicker: some View {
        Menu {
            ForEach(state.projects, id: \.self) { name in
                Toggle(isOn: Binding(get: { name == state.selectedProject },
                                     set: { _ in state.choose(name) })) {
                    Label {
                        Text(name)
                    } icon: {
                        Image(nsImage: state.model.colorID(for: name).menuImage)
                    }
                }
            }
            Divider()
            Toggle("None", isOn: Binding(get: { !state.model.isIdle && state.selectedProject == nil },
                                         set: { _ in state.choose(nil) }))
            Button("New project…") { state.beginAddingProject() }
        } label: {
            HStack(spacing: 6) {
                if let color = state.model.displayProjectColor {
                    ProjectDot(color: color, size: 6)
                }
                Text(state.projectName)
                    .font(.system(size: 12))
                    .minimumScaleFactor(0.95)
                    .foregroundStyle(PmdrColor.floatingSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 16)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .help("Change project: \(state.projectName)")
    }

    private var newProjectField: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            TextField("New project", text: $state.newProjectName)
                .textFieldStyle(.roundedBorder)
                .focused($isFieldFocused)
                .onSubmit { state.commitNewProject() }
                .onExitCommand { state.cancelAddingProject() }
                .task {
                    // Let the shell make the panel key before requesting focus.
                    await Task.yield()
                    isFieldFocused = true
                }
            HStack {
                Button("Cancel") { state.cancelAddingProject() }
                Button(state.commitTitle) { state.commitNewProject() }
                    .disabled(!state.canCommitNewProject)
            }
            .controlSize(.small)
        }
    }

    private var controls: some View {
        HStack(spacing: 6) {
            Button { state.performPrimary() } label: {
                Group {
                    if state.primaryAction == .pause {
                        pauseBars(width: 2.5, height: 10, gap: 3)
                    } else {
                        Image(systemName: state.primaryAction.systemImage)
                            .font(.system(size: 11))
                    }
                }
                .foregroundStyle(Bezel.ink)
                .frame(width: 32, height: 32)
                .background(PmdrColor.floatingControl, in: Circle())
                .contentShape(Circle())
            }
            .help(primaryTitle)
            .accessibilityLabel(primaryTitle)

            Button { state.stop() } label: {
                RoundedRectangle(cornerRadius: 2)
                    .fill(PmdrColor.floatingSecondary)
                    .frame(width: 9, height: 9)
                    .frame(width: 32, height: 32)
                    .overlay { Circle().strokeBorder(PmdrColor.floatingControlBorder) }
                    .contentShape(Circle())
            }
            .help(stopTitle)
            .accessibilityLabel(stopTitle)
            .disabled(!state.canStop)
            .opacity(state.canStop ? 1 : 0.4)
        }
        .buttonStyle(.plain)
        .fixedSize()
    }
}

/// Misses fall through to the drag view, so controls keep their clicks.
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
