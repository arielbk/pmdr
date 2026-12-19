import PmdrMenubarCore
import SwiftUI

/// Projects window (Paper: Bezel · Windows, "Projects · v2"): a sidebar of
/// active and archived projects, and a detail pane to rename, recolour and
/// archive the selected one. Thin — state and validation live in
/// `ProjectsViewModel`.
struct ManageProjectsView: View {
    @Bindable var model: ProjectsViewModel
    var openInsights: () -> Void = {}

    @FocusState private var focus: Field?
    @State private var isAddingProject = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field: Hashable {
        case name
        case newProject
    }

    /// Room for the window's traffic lights above the sidebar list.
    static let titlebarInset: CGFloat = 59

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .frame(minWidth: 560, minHeight: 360)
        .background(WindowPalette.detailGround)
        .ignoresSafeArea(edges: .top)
        .environment(\.colorScheme, .dark)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.errorMessage)
        .onChange(of: focus) { old, new in
            // Clicking elsewhere commits, like Return. Escape already reset
            // the draft, so this is then a no-op.
            if old == .name, new != .name {
                Task { await model.commitSelectedName() }
            }
            if old == .newProject, new != .newProject, model.newProjectName.isEmpty {
                isAddingProject = false
            }
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    sectionLabel("Active")
                    ForEach(model.activeProjects, id: \.name) { sidebarRow($0) }
                    if !model.archivedProjects.isEmpty {
                        sectionLabel("Archived")
                            .padding(.top, 20)
                        ForEach(model.archivedProjects, id: \.name) { sidebarRow($0) }
                    }
                }
            }
            .scrollIndicators(.never)
            Spacer(minLength: 0)
            newProjectRow
        }
        .padding(.horizontal, 12)
        .padding(.top, Self.titlebarInset)
        .padding(.bottom, 14)
        .frame(width: 208)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(WindowPalette.sidebar)
        .overlay(alignment: .trailing) {
            WindowPalette.divider.frame(width: 1)
        }
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title)
            .sectionLabelStyle(WindowPalette.quietInk)
            .frame(height: 16)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func sidebarRow(_ project: ProjectRecord) -> some View {
        let selected = project.name == model.selectedProjectName
        return Button {
            Task { await model.select(project.name) }
        } label: {
            HStack(spacing: 10) {
                if project.archived {
                    Circle()
                        .strokeBorder(WindowPalette.quietInk, lineWidth: 1.5)
                        .frame(width: 8, height: 8)
                } else {
                    ProjectDot(color: project.colorID)
                }
                Text(project.name)
                    .font(selected ? WindowFont.rowSelected : WindowFont.row)
                    .foregroundStyle(rowInk(project, selected: selected))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                if model.isBusy(project.name) {
                    ProgressView().controlSize(.mini)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 32)
            .background(
                selected ? WindowPalette.selectedRow : .clear,
                in: RoundedRectangle(cornerRadius: WindowRadius.row, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(project.archived ? "\(project.name), archived" : project.name)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .contextMenu {
            Button(model.archiveActionTitle(for: project)) {
                Task { await model.toggleArchived(project) }
            }
        }
    }

    private func rowInk(_ project: ProjectRecord, selected: Bool) -> Color {
        if selected { return project.archived ? WindowPalette.secondaryInk : WindowPalette.ink }
        return project.archived ? WindowPalette.quietInk : WindowPalette.secondaryInk
    }

    @ViewBuilder private var newProjectRow: some View {
        if isAddingProject {
            VStack(alignment: .leading, spacing: Spacing.xs) {
                TextField("Project name", text: $model.newProjectName)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .newProject)
                    .onSubmit(addProject)
                    .onExitCommand(perform: cancelAdding)
                    .onAppear { focus = .newProject }
                if let validation = model.addValidationMessage {
                    Text(validation)
                        .font(WindowFont.caption)
                        .foregroundStyle(PmdrColor.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 4)
            .frame(minHeight: 32)
        } else {
            Button {
                isAddingProject = true
            } label: {
                HStack(spacing: 8) {
                    Text("+").font(.system(size: 15))
                    Text("New project").font(WindowFont.row)
                }
                .foregroundStyle(WindowPalette.tertiaryInk)
                .padding(.horizontal, 8)
                .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.isAdding)
        }
    }

    private func addProject() {
        Task {
            await model.addProject()
            if model.newProjectName.isEmpty { isAddingProject = false }
        }
    }

    private func cancelAdding() {
        model.newProjectName = ""
        isAddingProject = false
    }

    // MARK: Detail

    private var detail: some View {
        VStack(alignment: .leading, spacing: 26) {
            if let message = model.errorMessage {
                ErrorBanner(message: message, dismiss: model.dismissError)
                    .transition(.reveal(reduceMotion: reduceMotion))
            }
            if let project = model.selectedProject {
                nameSection(project)
                colourSection(project)
                Spacer(minLength: 0)
                actions(project)
            } else {
                emptyState
            }
        }
        .padding(.horizontal, 32)
        .padding(.top, 52)
        .padding(.bottom, 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var emptyState: some View {
        VStack(spacing: Spacing.sm) {
            if model.hasLoaded {
                Text("No projects yet").font(WindowFont.heading).foregroundStyle(WindowPalette.ink)
                Text("Add one with New project.").font(WindowFont.body).foregroundStyle(WindowPalette.tertiaryInk)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func nameSection(_ project: ProjectRecord) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Name").sectionLabelStyle(WindowPalette.tertiaryInk)
            HStack(spacing: 9) {
                ProjectDot(color: project.colorID, size: 9)
                TextField("Project name", text: nameBinding(project.name))
                    .textFieldStyle(.plain)
                    .font(WindowFont.nameField)
                    .foregroundStyle(WindowPalette.ink)
                    .focused($focus, equals: .name)
                    .onSubmit { Task { await model.commitSelectedName() } }
                    .onExitCommand {
                        model.beginRename(project.name)
                        focus = nil
                    }
                    .disabled(model.isBusy(project.name))
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(WindowPalette.field, in: RoundedRectangle(cornerRadius: WindowRadius.field, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: WindowRadius.field, style: .continuous)
                    .strokeBorder(focus == .name ? WindowPalette.secondaryInk : WindowPalette.hairline, lineWidth: 1)
            }
            HStack(spacing: 0) {
                Text("\(model.monthSummary(for: project.name)) · ")
                    .foregroundStyle(WindowPalette.tertiaryInk)
                Button(action: openInsights) {
                    Text("See in Insights")
                        .foregroundStyle(WindowPalette.secondaryInk)
                        .underline(true, color: WindowPalette.linkUnderline)
                }
                .buttonStyle(.plain)
                .help("Open Insights")
            }
            .font(WindowFont.body)
        }
    }

    private func nameBinding(_ name: String) -> Binding<String> {
        Binding {
            model.nameDraft(for: name)
        } set: { value in
            if model.renamingProject != name { model.beginRename(name) }
            model.renameDraft = value
        }
    }

    private func colourSection(_ project: ProjectRecord) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Colour").sectionLabelStyle(WindowPalette.tertiaryInk)
            HStack(spacing: 10) {
                ForEach(ProjectColorID.swatchOrder) { color in
                    ColourSwatch(color: color, isSelected: project.colorID == color) {
                        Task { await model.setColor(color, for: project.name) }
                    }
                }
            }
            .disabled(model.isBusy(project.name))
        }
    }

    private func actions(_ project: ProjectRecord) -> some View {
        HStack {
            Text(project.archived ? "Archived projects stay in Insights." : "Archiving keeps history in Insights.")
                .font(WindowFont.body)
                .foregroundStyle(WindowPalette.tertiaryInk)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 12)
            Button(model.archiveActionTitle(for: project)) {
                Task { await model.toggleArchived(project) }
            }
            .buttonStyle(OutlineButtonStyle())
            .disabled(model.isBusy(project.name))
        }
        .padding(.top, 16)
        .overlay(alignment: .top) {
            WindowPalette.divider.frame(height: 1)
        }
    }
}

/// One of the eight colour choices. The selected swatch wears a ring.
private struct ColourSwatch: View {
    let color: ProjectColorID
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color.color)
                .frame(width: 22, height: 22)
                .overlay {
                    if isSelected {
                        // 2pt gap, then a 1.5pt ring.
                        Circle()
                            .stroke(WindowPalette.ink, lineWidth: 1.5)
                            .frame(width: 27.5, height: 27.5)
                    }
                }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(color.title)
        .accessibilityLabel(color.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Hairline-outlined button, as drawn for Archive in Paper.
private struct OutlineButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(WindowFont.bodyEmphasis)
            .foregroundStyle(WindowPalette.ink)
            .padding(.horizontal, 12)
            .frame(height: 28)
            .background(
                configuration.isPressed ? PmdrColor.rowHighlight : .clear,
                in: RoundedRectangle(cornerRadius: WindowRadius.row, style: .continuous)
            )
            .overlay {
                RoundedRectangle(cornerRadius: WindowRadius.row, style: .continuous)
                    .strokeBorder(WindowPalette.buttonBorder, lineWidth: 1)
            }
            .contentShape(Rectangle())
            .opacity(isEnabled ? 1 : 0.5)
    }
}

private struct ErrorBanner: View {
    let message: String
    let dismiss: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
            Text(message)
                .font(WindowFont.body)
                .foregroundStyle(WindowPalette.ink)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button(action: dismiss) {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Dismiss error")
        }
        .padding(Spacing.sm)
        .background(
            PmdrColor.warning.opacity(0.12),
            in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
        )
    }
}
