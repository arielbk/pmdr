import PmdrMenubarCore
import SwiftUI

/// Manage projects window content: list with inline rename, archive /
/// unarchive, a show-archived toggle and an add field. Thin — state and
/// validation live in `ProjectsViewModel`.
struct ManageProjectsView: View {
    @Bindable var model: ProjectsViewModel
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field: Hashable {
        case rename
        case newProject
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
                .padding(.horizontal, Spacing.lg)
                .padding(.vertical, Spacing.md)

            if let message = model.errorMessage {
                ErrorBanner(message: message, dismiss: model.dismissError)
                    .padding(.horizontal, Spacing.lg)
                    .padding(.bottom, Spacing.sm)
                    .transition(.reveal(reduceMotion: reduceMotion))
            }

            list

            Divider()
            addRow
                .padding(Spacing.lg)
        }
        .frame(minWidth: 380, minHeight: 320)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.errorMessage)
        .onChange(of: focus) { old, new in
            // Clicking elsewhere commits, like Return. Escape already cleared
            // the edit, so this is then a no-op.
            if old == .rename, new != .rename {
                Task { await model.commitRename() }
            }
        }
    }

    // MARK: Header

    private var header: some View {
        HStack {
            Toggle(isOn: $model.showArchived) {
                Text(model.archivedCount > 0 ? "Show archived (\(model.archivedCount))" : "Show archived")
            }
            .toggleStyle(.checkbox)
            Spacer()
            if model.isLoading, model.hasLoaded {
                ProgressView().controlSize(.small)
            }
        }
    }

    // MARK: List

    private var list: some View {
        List {
            ForEach(model.visibleProjects, id: \.name) { project in
                row(project)
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.visibleProjects)
        .overlay {
            if let message = model.emptyMessage {
                Text(message)
                    .foregroundStyle(.secondary)
                    .transition(.opacity)
            } else if !model.hasLoaded {
                ProgressView().controlSize(.small)
            }
        }
    }

    private func row(_ project: ProjectRecord) -> some View {
        HStack(spacing: Spacing.sm) {
            if model.renamingProject == project.name {
                TextField("Project name", text: $model.renameDraft)
                    .textFieldStyle(.plain)
                    .focused($focus, equals: .rename)
                    .onSubmit { Task { await model.commitRename() } }
                    .onExitCommand { model.cancelRename() }
                    .onAppear { focus = .rename }
            } else {
                Text(project.name)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .foregroundStyle(project.archived ? .tertiary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) { model.beginRename(project.name) }
                    .help("Double-click to rename")
                if project.archived {
                    Text("Archived")
                        .font(PmdrFont.badge)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Spacing.xs + 2)
                        .padding(.vertical, 1)
                        .background(PmdrColor.track, in: Capsule())
                }
            }

            if model.isBusy(project.name) {
                ProgressView().controlSize(.small)
            }

            Button(model.archiveActionTitle(for: project)) {
                Task { await model.toggleArchived(project) }
            }
            .controlSize(.small)
            .disabled(model.isBusy(project.name))
        }
        .padding(.vertical, Spacing.xxs)
        .contextMenu {
            Button("Rename") { model.beginRename(project.name) }
            Button(model.archiveActionTitle(for: project)) {
                Task { await model.toggleArchived(project) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(project.archived ? "\(project.name), archived" : project.name)
    }

    // MARK: Add

    private var addRow: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            HStack(spacing: Spacing.sm) {
                TextField("New project", text: $model.newProjectName)
                    .textFieldStyle(.roundedBorder)
                    .focused($focus, equals: .newProject)
                    .onSubmit { Task { await model.addProject() } }
                Button("Add") {
                    Task { await model.addProject() }
                }
                .disabled(!model.canAdd)
            }
            if let validation = model.addValidationMessage {
                Text(validation)
                    .font(.caption)
                    .foregroundStyle(PmdrColor.warning)
                    .transition(.opacity)
            }
        }
        .animation(Motion.hover, value: model.addValidationMessage)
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
                .font(.callout)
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
