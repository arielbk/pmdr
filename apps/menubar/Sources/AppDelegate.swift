import AppKit
import Foundation
import os.log
import PmdrMenubarCore
import SwiftUI

/// Wiring only: builds the CLI client and `AppModel`, the status item +
/// popover, the overlay panels, the AppKit windows and the global hotkeys.
/// State lives in `AppModel`; surfaces observe it.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, AppRouting {
    private var client: PmdrClient!
    private var model: AppModel!
    private var focusMode: FocusModeController?
    private var statusItemController: StatusItemController?
    private var floatingTimerPanelController: FloatingTimerPanelController?
    private var capturePanelController: CapturePanelController?
    private var manageProjectsController: ManageProjectsWindowController?
    private var insightsController: InsightsWindowController?
    private var settingsController: SettingsWindowController?
    private var loginItemToggle: LoginItemToggle?
    private var observations: [ObservationLoop] = []
    private var hotkeyManager: HotkeyManager?
    private let hotkeySettingsStore = HotkeySettingsStore()
    private var hotkeySettings = HotkeySettings.defaults
    private var didShowBinaryAlert = false
    private var didShowHotkeyAlert = false
    private let log = OSLog(subsystem: "dev.pmdr.menubar", category: "app")

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Re-derive the login-shell PATH if `pmdr` ever stops resolving: version
        // managers hand out per-shell shim directories that vanish when that
        // shell exits, and the app can outlive the shell it inherited PATH from.
        let client = PmdrClient(
            environment: LoginShellEnvironment.resolve(),
            environmentRefresh: { LoginShellEnvironment.resolve() }
        )
        self.client = client
        let presenter = UserNotificationsPresenter()
        let focusMode = FocusModeController(
            runner: CommandLineShortcutRunner(),
            focusStatus: SystemFocusStatusReader(),
            shortcuts: { FocusModeShortcuts.fromUserDefaults() }
        )
        self.focusMode = focusMode
        let model = AppModel(
            commands: client,
            notifier: PhaseNotifier(presenter: presenter, soundPlayer: NSSoundPlayer()),
            focusMode: focusMode,
            autoStartBreaks: { UserDefaults.standard.bool(forKey: "autoStartBreaks") },
            lastProjectReader: AppModel.lastProjectFileReader(
                home: client.environment["HOME"] ?? NSHomeDirectory()
            )
        )
        self.model = model
        loginItemToggle = LoginItemToggle(commands: client)

        let statusItem = StatusItemController(model: model, router: self)
        // The LaunchAgent plist can change outside the app (`pmdr app login`),
        // so keep the Settings cache fresh whenever the popover opens.
        statusItem.onPopoverWillShow = { [weak self] in
            Task { await self?.loginItemToggle?.refresh() }
        }
        statusItemController = statusItem

        makePanels(model: model, client: client)
        observeErrors(model)

        hotkeySettings = hotkeySettingsStore.load()
        registerHotkeys(hotkeySettings)

        model.startPolling()
        Task { await model.requestNotificationAuthorization(presenter) }
        Task { try? await model.refresh() }
        Task { await loginItemToggle?.refresh() }
    }

    /// Give the Focus off Shortcut a moment to run so pmdr's Focus doesn't
    /// outlive the app.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let focusMode else { return .terminateNow }
        Task { @MainActor in
            await withTaskGroup(of: Void.self) { group in
                group.addTask { await focusMode.release() }
                group.addTask { try? await Task.sleep(nanoseconds: 3_000_000_000) }
                await group.next()
                group.cancelAll()
            }
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func applicationWillTerminate(_ notification: Notification) {
        floatingTimerPanelController?.saveCurrentPosition()
        model?.shutdown()
    }

    // MARK: Panels

    private func makePanels(model: AppModel, client: PmdrClient) {
        let floatingTimerState = FloatingTimerState(model: model)
        floatingTimerPanelController = FloatingTimerPanelController(state: floatingTimerState) { [weak self] hide in
            AnyView(FloatingTimerView(
                state: floatingTimerState,
                actions: FloatingTimerViewActions(
                    hide: hide,
                    open: { self?.open($0) },
                    quit: { self?.quit() }
                )
            ))
        }

        capturePanelController = CapturePanelController(state: CapturePanelState(
            onSubmit: { text in model.writeNote(text) },
            // nil means "count unavailable" — a failed CLI read must not be shown
            // as zero notes.
            notesProvider: { try? await client.todayNotes() }
        ), model: model)
    }

    /// A missing `pmdr` binary makes the app useless, so it gets a one-time
    /// modal; other failures show inline in the popover.
    private func observeErrors(_ model: AppModel) {
        observations.append(ObservationLoop { [weak self] in
            guard model.lastError?.isBinaryMissing == true else { return }
            // Don't run a modal inside observation tracking.
            Task { @MainActor in self?.showBinaryAlertIfNeeded() }
        })
    }

    // MARK: AppRouting

    func open(_ destination: AppDestination) {
        NSApp.activate()
        switch destination {
        case .insights: showInsights()
        case .settings: showSettings()
        case .manageProjects: showManageProjects()
        case .notificationSettings: openNotificationSettings()
        }
    }

    func quit() {
        NSApp.terminate(nil)
    }

    private func showManageProjects() {
        if manageProjectsController == nil {
            let client = self.client!
            manageProjectsController = ManageProjectsWindowController(
                client: client,
                loadLog: { range in try await client.log(from: range.from, to: range.to) },
                openInsights: { [weak self] in self?.open(.insights) }
            ) { [weak self] projects in
                self?.model.replaceProjects(projects)
            }
        }
        manageProjectsController?.show()
    }

    private func showInsights() {
        if insightsController == nil {
            let client = self.client!
            let model = self.model!
            insightsController = InsightsWindowController(
                loadLog: { range in try await client.log(from: range.from, to: range.to) },
                colorFor: { model.colorID(for: $0) }
            )
        }
        insightsController?.show()
    }

    private func showSettings() {
        let controller = settingsController ?? makeSettingsController()
        settingsController = controller
        // Already open: just bring it forward, keeping any in-progress edit.
        guard !controller.isVisible else {
            controller.show()
            return
        }
        Task {
            // Let writes flushed on the last close land before re-reading.
            await controller.model.pendingWrites?.value
            await loginItemToggle?.refresh()
            // Falls back to the last known config if the CLI read fails.
            try? await model.refresh()
            controller.model.load(
                config: model.config,
                launchAtLogin: loginItemToggle?.isEnabled ?? false,
                shortcuts: hotkeySettings
            )
            controller.show()
        }
    }

    private func makeSettingsController() -> SettingsWindowController {
        let settings = SettingsModel(
            writer: client,
            loginItem: loginItemToggle,
            previewSound: { NSSound(named: NSSound.Name($0))?.play() },
            onConfigCommitted: { [weak self] config in self?.model.applyConfig(config) },
            applyShortcuts: { [weak self] shortcuts in self?.applyHotkeySettings(shortcuts) ?? false },
            onRecordingChanged: { [weak self] isRecording in self?.setHotkeysSuspended(isRecording) }
        )
        return SettingsWindowController(model: settings)
    }

    private func openNotificationSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") else {
            return
        }
        NSWorkspace.shared.open(url)
    }

    // MARK: Hotkeys

    private func makeHotkeyManager(_ settings: HotkeySettings) -> HotkeyManager {
        HotkeyManager(bindings: [
            HotkeyBinding(
                keyCode: settings.timer.keyCode,
                modifiers: settings.timer.modifiers,
                handler: { [weak self] in self?.handleTimerHotkey() }
            ),
            HotkeyBinding(
                keyCode: settings.floatingTimer.keyCode,
                modifiers: settings.floatingTimer.modifiers,
                handler: { [weak self] in self?.floatingTimerPanelController?.toggle() }
            ),
            HotkeyBinding(
                keyCode: settings.captureNote.keyCode,
                modifiers: settings.captureNote.modifiers,
                handler: { [weak self] in self?.capturePanelController?.toggle() }
            ),
        ])
    }

    /// Start/pause/resume. Idle with nothing to resume opens the popover so
    /// the user can pick a project.
    private func handleTimerHotkey() {
        if !model.togglePrimary() {
            statusItemController?.showPopover()
        }
    }

    @discardableResult
    private func registerHotkeys(_ settings: HotkeySettings, surfaceFailure: Bool = true) -> Bool {
        let manager = makeHotkeyManager(settings)
        do {
            try manager.register()
            hotkeyManager = manager
            return true
        } catch {
            os_log("Failed to register global pmdr hotkey: %{public}@", log: log, type: .error, String(describing: error))
            if surfaceFailure { showHotkeyAlertIfNeeded() }
            return false
        }
    }

    /// Global hotkeys are torn down while a recorder is armed: Carbon eats its
    /// key combination before AppKit sees it, so the currently-bound shortcut
    /// (⌥⌘↩ by default) would fire the timer instead of being recorded.
    private func setHotkeysSuspended(_ suspended: Bool) {
        if suspended {
            hotkeyManager?.unregisterAll()
        } else if hotkeyManager?.isRegistered != true {
            // A shortcut recorded during the suspension already re-registered.
            _ = registerHotkeys(hotkeySettings, surfaceFailure: false)
        }
    }

    /// Registers and persists new shortcuts (Settings live-apply). On failure
    /// the previous ones are restored and Settings shows the error inline.
    private func applyHotkeySettings(_ settings: HotkeySettings) -> Bool {
        guard settings != hotkeySettings else { return true }
        let previous = hotkeySettings
        hotkeyManager = nil
        if registerHotkeys(settings, surfaceFailure: false) {
            hotkeySettings = settings
            hotkeySettingsStore.save(settings)
            didShowHotkeyAlert = false
            return true
        }
        _ = registerHotkeys(previous, surfaceFailure: false)
        return false
    }

    // MARK: Alerts

    private func showBinaryAlertIfNeeded() {
        guard !didShowBinaryAlert else { return }
        didShowBinaryAlert = true
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "pmdr not found"
        alert.informativeText = "Install the CLI and make sure pmdr is available from your login shell PATH."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    private func showHotkeyAlertIfNeeded() {
        guard !didShowHotkeyAlert else { return }
        didShowHotkeyAlert = true
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Hotkey unavailable"
        alert.informativeText = "One of the configured shortcuts is already used by another app. Choose a different shortcut in Settings."
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}
