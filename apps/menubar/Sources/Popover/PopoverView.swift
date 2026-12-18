import AppKit
import PmdrMenubarCore
import SwiftUI

/// What the popover can ask its host to do beyond `AppModel` intents.
struct PopoverActions {
    var open: (AppDestination) -> Void
    var quit: () -> Void
}

/// The menu-bar popover: phase, today's progress, the countdown ring, timer
/// controls, project picker and links to the app's windows.
///
/// Thin by design — reads `AppModel` and calls its intents. Strings and
/// derived state come from the model.
struct PopoverView: View {
    let model: AppModel
    let actions: PopoverActions

    @State private var isAddingProject = false
    @State private var newProjectName = ""
    @FocusState private var isNewProjectFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.lg) {
            header
            CountdownRing(model: model)
                .frame(maxWidth: .infinity)
            controls
            projectSection
            if let error = model.lastError {
                errorRow(error)
                    .transition(.reveal(reduceMotion: reduceMotion))
            }
            Divider()
            links
        }
        .padding(Spacing.lg)
        .frame(width: 300)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: isAddingProject)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.lastError)
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Text(model.phaseLabel)
                .font(PmdrFont.badge)
                .foregroundStyle(PmdrColor.phase(model.phaseTint))
                .padding(.horizontal, Spacing.sm)
                .padding(.vertical, 3)
                .background(PmdrColor.phase(model.phaseTint).opacity(0.15), in: Capsule())
                .animation(Motion.snappy, value: model.phaseTint)
            Spacer()
            Text(model.todayLabel)
                .font(PmdrFont.counter)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: Controls

    private var primaryTint: Color {
        model.activeSession?.phase == .break ? PmdrColor.break : PmdrColor.focus
    }

    private var controls: some View {
        HStack(spacing: Spacing.sm) {
            Button {
                model.performPrimary()
            } label: {
                Label {
                    Text(model.primaryAction.title)
                } icon: {
                    Image(systemName: model.primaryAction.systemImage)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(primaryTint)
            .keyboardShortcut(isAddingProject ? nil : .defaultAction)

            if model.canStop {
                Button(role: .destructive) {
                    model.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .transition(.opacity)
            }
        }
        .controlSize(.large)
        .animation(Motion.snappy, value: model.primaryAction)
        .animation(Motion.snappy, value: model.canStop)
    }

    // MARK: Projects

    private var projectSection: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            projectMenu
            if isAddingProject {
                newProjectField
                    .transition(.reveal(reduceMotion: reduceMotion))
            }
        }
    }

    /// Idle: picking a project starts a block on it. Active: switches the
    /// running block's project.
    private var projectMenu: some View {
        Menu {
            if model.visibleProjects.isEmpty {
                Text("No projects")
            }
            ForEach(model.visibleProjects, id: \.name) { project in
                Button {
                    choose(project.name)
                } label: {
                    if project.name == model.currentProject {
                        Label(project.name, systemImage: "checkmark")
                    } else {
                        Text(project.name)
                    }
                }
            }
            Divider()
            Button {
                choose(nil)
            } label: {
                if !model.isIdle && model.currentProject == nil {
                    Label("None", systemImage: "checkmark")
                } else {
                    Text("None")
                }
            }
            Button("New project…") {
                isAddingProject = true
                isNewProjectFocused = true
            }
        } label: {
            HStack(spacing: Spacing.xs) {
                Image(systemName: "folder")
                    .foregroundStyle(.secondary)
                Text(model.isIdle ? "Start with project" : "Project")
                    .foregroundStyle(.secondary)
                Spacer(minLength: Spacing.sm)
                Text(model.displayProject ?? "None")
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.visible)
    }

    private func choose(_ project: String?) {
        if model.isIdle {
            model.start(project: project)
        } else {
            model.setProject(project)
        }
    }

    private var newProjectField: some View {
        HStack(spacing: Spacing.sm) {
            TextField("Project name", text: $newProjectName)
                .textFieldStyle(.roundedBorder)
                .focused($isNewProjectFocused)
                .onSubmit(commitNewProject)
                .onExitCommand(perform: cancelNewProject)
            Button(model.isIdle ? "Start" : "Switch", action: commitNewProject)
                .disabled(newProjectName.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func commitNewProject() {
        guard model.addProject(newProjectName) != nil else { return }
        cancelNewProject()
    }

    private func cancelNewProject() {
        newProjectName = ""
        isAddingProject = false
    }

    // MARK: Error

    private func errorRow(_ error: ClientFailure) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
            Text(error.message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button {
                model.clearError()
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .accessibilityLabel("Dismiss error")
        }
    }

    // MARK: Links

    private var links: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            if let message = model.notificationAuthorization.problemMessage {
                LinkRow(title: "Notifications are off…", systemImage: "bell.slash", tint: PmdrColor.warning) {
                    actions.open(.notificationSettings)
                }
                .help(message)
            }
            LinkRow(title: "Insights…", systemImage: "chart.bar") { actions.open(.insights) }
            LinkRow(title: "Manage projects…", systemImage: "folder.badge.gearshape") {
                actions.open(.manageProjects)
            }
            LinkRow(title: "Settings…", systemImage: "gearshape", shortcut: ",") { actions.open(.settings) }
            Divider().padding(.vertical, Spacing.xs)
            LinkRow(title: "Quit pmdr", systemImage: "power", shortcut: "q") { actions.quit() }
        }
    }
}

// MARK: - Countdown ring

/// Progress ring with the large countdown and project name. The per-second
/// tick never animates; only discontinuous jumps (start, pause/resume, skip,
/// phase change) roll the digits and sweep the ring.
private struct CountdownRing: View {
    let model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let lineWidth: CGFloat = 6

    var body: some View {
        ZStack {
            Circle()
                .stroke(PmdrColor.track, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: model.progress)
                .stroke(
                    PmdrColor.phase(model.phaseTint),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            VStack(spacing: Spacing.xxs) {
                Text(model.displayTime)
                    .font(PmdrFont.timerHero)
                    .contentTransition(.numericText(countsDown: true))
                Text(model.displayProject ?? "No project")
                    .font(PmdrFont.subtitle)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, Spacing.xl)
            }
        }
        .frame(width: 168, height: 168)
        // Keyed on the discontinuity, not on time: ticks change neither value,
        // so they render without animation.
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.primaryAction)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.activeSession?.phase)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(model.phaseLabel), \(model.displayTime)")
        .accessibilityValue(model.displayProject ?? "No project")
    }
}

// MARK: - Link row

/// A full-width plain row with an icon, title, optional ⌘-shortcut hint and a
/// hover highlight — the popover's stand-in for menu items.
private struct LinkRow: View {
    let title: String
    let systemImage: String
    var shortcut: KeyEquivalent?
    var tint: Color = .primary
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Label(title, systemImage: systemImage)
                    .foregroundStyle(tint)
                Spacer()
                if let shortcut {
                    Text("⌘\(String(shortcut.character).uppercased())")
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, Spacing.sm)
            .padding(.vertical, Spacing.xs)
            .background(
                isHovering ? PmdrColor.rowHighlight : .clear,
                in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(Motion.hover) { isHovering = hovering }
        }
        .modifier(OptionalShortcut(shortcut: shortcut))
    }
}

private struct OptionalShortcut: ViewModifier {
    let shortcut: KeyEquivalent?

    func body(content: Content) -> some View {
        if let shortcut {
            content.keyboardShortcut(shortcut, modifiers: .command)
        } else {
            content
        }
    }
}
