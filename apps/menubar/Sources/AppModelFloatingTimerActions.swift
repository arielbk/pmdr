import Foundation
import PmdrMenubarCore

/// Routes the (still AppKit) floating timer's buttons to `AppModel` intents
/// and the app router. Goes away when the floating timer is ported to SwiftUI
/// and calls the model directly.
final class AppModelFloatingTimerActions: FloatingTimerActions {
    private let model: AppModel
    private weak var router: AppRouting?

    init(model: AppModel, router: AppRouting) {
        self.model = model
        self.router = router
    }

    // AppKit invokes these on the main thread.
    func start(project: String?) { MainActor.assumeIsolated { _ = model.start(project: project) } }
    func pause() { MainActor.assumeIsolated { _ = model.pause() } }
    func resume() { MainActor.assumeIsolated { _ = model.resume() } }
    func stop() { MainActor.assumeIsolated { _ = model.stop() } }
    func setProject(_ project: String?) { MainActor.assumeIsolated { _ = model.setProject(project) } }
    /// The panel's "New project…" switches the block's project, as before.
    func addProject(_ name: String) { MainActor.assumeIsolated { _ = model.setProject(name) } }
    func listProjects() -> [ProjectRecord] { MainActor.assumeIsolated { model.visibleProjects } }
    func openSettings() { MainActor.assumeIsolated { router?.open(.settings) } }
    func openInsights() { MainActor.assumeIsolated { router?.open(.insights) } }
    func openManageProjects() { MainActor.assumeIsolated { router?.open(.manageProjects) } }
    func quit() { MainActor.assumeIsolated { router?.quit() } }
}
