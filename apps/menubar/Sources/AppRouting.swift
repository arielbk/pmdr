import Foundation

/// App-level places a surface can send the user. Window slices wire their
/// controllers into `AppRouting.open(_:)`; surfaces never construct windows.
enum AppDestination: Equatable {
    case insights
    case settings
    case manageProjects
    /// System Settings → Notifications, for when permission is off.
    case notificationSettings
}

/// Opens app-level destinations. `AppDelegate` is the production router: it
/// activates the app and shows the matching window controller.
@MainActor
protocol AppRouting: AnyObject {
    func open(_ destination: AppDestination)
    func quit()
}
