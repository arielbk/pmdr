import Foundation

/// Palette ids a project colour may take. Mirrors `PROJECT_COLORS` in
/// `apps/cli/src/projects.ts`; the CLI stores the id, the Design layer maps
/// each case to an actual colour.
public enum ProjectColorID: String, CaseIterable, Identifiable, Sendable {
    case amber
    case moon
    case sage
    case rose
    case violet
    case clay
    case teal
    case slate

    public var id: String { rawValue }

    /// The colour to draw a project in: its stored id when valid, otherwise a
    /// stable pick derived from the name, so uncoloured projects never
    /// reshuffle between launches (Swift's `hashValue` is per-process).
    public static func resolved(stored: String?, projectName: String) -> ProjectColorID {
        if let stored, let id = ProjectColorID(rawValue: stored.lowercased()) {
            return id
        }
        let seed = projectName.lowercased().unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0x7fff_ffff }
        return allCases[seed % allCases.count]
    }
}

extension ProjectRecord {
    /// The project's colour, falling back to a stable pick when unset.
    public var colorID: ProjectColorID {
        ProjectColorID.resolved(stored: color, projectName: name)
    }
}
