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
    @State private var copiedUpdateCommand: String?
    @FocusState private var isNewProjectFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var phase: BezelPhase { BezelPhase(model: model) }
    private let secondaryInk = Color(hex: 0x999BA2)

    var body: some View {
        VStack(spacing: 22) {
            header
            countdown
            if isAddingProject {
                newProjectField
                    .transition(.reveal(reduceMotion: reduceMotion))
            }
            controls
            if let error = model.lastError {
                errorRow(error)
                    .transition(.reveal(reduceMotion: reduceMotion))
            }
            if let message = model.notificationAuthorization.problemMessage {
                Button {
                    actions.open(.notificationSettings)
                } label: {
                    Label("Notifications are off…", systemImage: "bell.slash")
                        .foregroundStyle(PmdrColor.warning)
                }
                .buttonStyle(.plain)
                .help(message)
            }
            if let update = model.availableUpdate {
                updateRow(update)
                    .transition(.reveal(reduceMotion: reduceMotion))
            }
            links
        }
        .font(.system(size: 13))
        .padding(.horizontal, 20)
        .padding(.top, 18)
        .padding(.bottom, 16)
        .frame(width: 300)
        // AppKit clips full-size content to the native glass silhouette.
        // Tint the arrow as well, keeping controls within the safe area.
        .background {
            BezelGlassTint().ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: isAddingProject)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.lastError)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.availableUpdate)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.updateProgress)
    }

    // MARK: Header

    private var phaseTitle: String {
        switch phase {
        case .idle: return "Ready"
        case .focus: return "Focus"
        case .paused: return "Paused"
        case .breakTime: return model.isBreakReady ? "Break ready" : "Break"
        }
    }

    private var header: some View {
        HStack(spacing: 7) {
            Group {
                if phase == .idle || phase == .paused {
                    Circle().strokeBorder(secondaryInk, lineWidth: model.isPaused ? 1.5 : 1)
                } else {
                    Circle().fill(phase.accent)
                }
            }
            .frame(width: 6, height: 6)
            Text(phaseTitle)
                .fontWeight(.regular)
                .tracking(0.13)
                .foregroundStyle(phase == .paused ? Color(hex: 0xA3A5AB) : Bezel.ink)
            Spacer()
            sessionMarks
        }
        .frame(height: 16)
    }

    private var sessionMarks: some View {
        let goal = max(1, model.config.dailyGoal)
        let done = model.todayFocusBlocks
        // Settings allow up to 99 blocks. Fall back to the exact count when
        // the marks would crowd the phase label.
        return Group {
            if goal > 20 {
                Text(model.todayLabel).foregroundStyle(secondaryInk)
            } else {
                HStack(spacing: 4) {
                    ForEach(0 ..< goal, id: \.self) { index in
                        Group {
                            if index < done {
                                Circle().fill(secondaryInk)
                            } else if index == done && phase == .paused {
                                Circle().strokeBorder(secondaryInk, lineWidth: 1)
                            } else if index == done && phase == .focus {
                                Circle().fill(phase.accent)
                            } else {
                                Circle().fill(Color(hex: 0x41434A))
                            }
                        }
                        .frame(width: 4, height: 4)
                    }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.todayLabel)
        .help(model.todayLabel)
    }

    // MARK: Countdown

    private var countdown: some View {
        ZStack {
            BezelDial(model: model)
                .accessibilityHidden(true)
            VStack(spacing: 4) {
                Text(model.displayTime)
                    .font(PmdrFont.timerHero)
                    .tracking(-1.08)
                    .foregroundStyle(phase == .paused ? Color(hex: 0x8B8D93) : Bezel.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: 166, height: 58)
                    .contentTransition(.numericText(countsDown: true))
                projectMenu
                    .frame(height: 16)
            }
        }
        .frame(width: 212, height: 212)
        // Animate a phase change, never the per-second tick.
        .animation(Motion.unlessReduced(Motion.snappy, reduceMotion), value: phase)
    }

    // MARK: Controls

    private var controls: some View {
        let highlighted = model.isIdle || model.isPaused
        let accent = model.isBreakReady ? Bezel.moon : Bezel.amber
        let primaryTitle = model.isBreakReady ? "Start break" : model.primaryAction.title
        let stopTitle = model.isBreakReady ? "Skip break" : "Stop"
        return HStack(spacing: 8) {
            Button {
                model.performPrimary()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: model.primaryAction.systemImage)
                        .font(.system(size: 11, weight: .medium))
                        .accessibilityHidden(true)
                    Text(primaryTitle)
                        .fontWeight(.regular)
                }
                .foregroundStyle(highlighted ? Bezel.ground : Bezel.ink)
                .frame(maxWidth: .infinity)
                .frame(height: 36)
                .background(highlighted ? accent : Color(hex: 0x303239), in: Capsule())
                .contentShape(Capsule())
            }
            .help(primaryTitle)
            .keyboardShortcut(isAddingProject ? nil : .defaultAction)

            if model.canStop {
                Button(role: .destructive) {
                    model.stop()
                } label: {
                    RoundedRectangle(cornerRadius: 2)
                        .fill(secondaryInk)
                        .frame(width: 9, height: 9)
                        .frame(width: 36, height: 36)
                        .overlay(Circle().strokeBorder(Color(hex: 0x474950), lineWidth: 1))
                        .contentShape(Circle())
                }
                .accessibilityLabel(stopTitle)
                .help(stopTitle)
                .transition(.opacity)
            }
        }
        .buttonStyle(TimerButtonStyle())
        .animation(Motion.unlessReduced(Motion.snappy, reduceMotion), value: model.primaryAction)
    }

    // MARK: Projects

    /// Idle: picking a project starts a block on it. Active: switches the
    /// running block's project.
    private var projectMenu: some View {
        Menu {
            if model.visibleProjects.isEmpty {
                Text("No projects")
            }
            ForEach(model.visibleProjects, id: \.name) { project in
                Toggle(isOn: Binding(get: { project.name == model.displayProject },
                                     set: { _ in choose(project.name) })) {
                    Label {
                        Text(project.name)
                    } icon: {
                        Image(nsImage: model.colorID(for: project.name).menuImage)
                    }
                }
            }
            Divider()
            Toggle("None", isOn: Binding(get: { model.displayProject == nil },
                                         set: { _ in choose(nil) }))
            Button("New project…") {
                isAddingProject = true
                isNewProjectFocused = true
            }
        } label: {
            HStack(spacing: 4) {
                if phase != .breakTime, let color = model.displayProjectColor {
                    ProjectDot(color: color, size: 6)
                        .padding(.trailing, 2)
                }
                Text(phase == .breakTime ? "Look away for a bit" : model.displayProject ?? "No project")
                    .lineLimit(1)
                    .truncationMode(.tail)
                if model.isIdle {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 9, weight: .medium))
                }
            }
            .foregroundStyle(secondaryInk)
            .frame(maxWidth: 150)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .accessibilityLabel(model.isIdle ? "Choose project" : "Switch project")
        .accessibilityValue(model.displayProject ?? "No project")
        .help(model.isIdle ? "Choose project" : "Switch project")
    }

    private func choose(_ project: String?) {
        model.setProject(project)
    }

    private var newProjectField: some View {
        HStack(spacing: Spacing.sm) {
            TextField("Project name", text: $newProjectName)
                .textFieldStyle(.roundedBorder)
                .focused($isNewProjectFocused)
                .onSubmit(commitNewProject)
                .onExitCommand(perform: cancelNewProject)
            Button(model.isIdle ? "Add" : "Switch", action: commitNewProject)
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

    // MARK: Update

    /// Updating quits and reopens the app. If pmdr can't do it itself, or it
    /// failed, the command is there to paste into a terminal.
    private func updateRow(_ update: AvailableUpdate) -> some View {
        HStack(spacing: Spacing.sm) {
            Text(updateLabel(update))
                .foregroundStyle(secondaryInk)
                .help(updateFailure ?? "")
            Spacer(minLength: 0)
            if model.updateProgress == .updating {
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Updating pmdr")
            } else if update.isAutomatic, updateFailure == nil {
                Button("Update") { model.installUpdate() }
                    .help("Updates pmdr and reopens this app")
            } else {
                Button(copiedUpdateCommand == update.command ? "Copy again" : "Copy command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(update.command, forType: .string)
                    copiedUpdateCommand = update.command
                }
                .help(update.command)
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(Bezel.ink)
        .lineLimit(1)
        .frame(height: 16)
    }

    private var updateFailure: String? {
        if case .failed(let message) = model.updateProgress { return message }
        return nil
    }

    private func updateLabel(_ update: AvailableUpdate) -> String {
        if model.updateProgress == .updating { return "Updating to \(update.version)…" }
        if copiedUpdateCommand == update.command { return "Copied. Paste it in a terminal." }
        return updateFailure == nil ? "pmdr \(update.version) is available" : "Couldn't update pmdr"
    }

    // MARK: Links

    private var links: some View {
        HStack(spacing: 18) {
            Button("Insights") { actions.open(.insights) }
            Button("Projects") { actions.open(.manageProjects) }
            Button("Settings") { actions.open(.settings) }
                .keyboardShortcut(",", modifiers: .command)
            Spacer(minLength: 0)
            Button(action: actions.quit) {
                Image(systemName: "power")
                    .font(.system(size: 11))
                    .foregroundStyle(Color(hex: 0x82858C))
            }
            .accessibilityLabel("Quit pmdr")
            .help("Quit pmdr")
            .keyboardShortcut("q", modifiers: .command)
        }
        .buttonStyle(FooterButtonStyle())
        .foregroundStyle(secondaryInk)
        .frame(height: 16)
        .padding(.top, 15)
        .overlay(alignment: .top) {
            Color(hex: 0x34363C).frame(height: 1)
        }
    }
}

private struct TimerButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .animation(Motion.hover, value: configuration.isPressed)
    }
}

private struct FooterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Item(configuration: configuration)
    }

    private struct Item: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .padding(6)
                .contentShape(Rectangle())
                .background(
                    hovered || configuration.isPressed ? PmdrColor.rowHighlight : .clear,
                    in: RoundedRectangle(cornerRadius: Radius.row)
                )
                .opacity(configuration.isPressed ? 0.7 : 1)
                .onHover { hovered = $0 }
                .animation(Motion.hover, value: hovered)
                .padding(-6)
        }
    }
}
