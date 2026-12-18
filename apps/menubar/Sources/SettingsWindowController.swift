import AppKit
import PmdrMenubarCore

@MainActor
final class SettingsWindowController: NSObject, NSTextFieldDelegate {
    private static let soundNames = [
        "Basso",
        "Blow",
        "Bottle",
        "Frog",
        "Funk",
        "Glass",
        "Hero",
        "Morse",
        "Ping",
        "Pop",
        "Purr",
        "Sosumi",
        "Submarine",
        "Tink",
    ]

    private let client: PmdrClient
    private let onSaved: (HotkeySettings) -> Void
    private let onShortcutRecordingChanged: (Bool) -> Void
    private let window: NSWindow
    private let focusField = NSTextField()
    private let focusStepper = NSStepper()
    private let shortBreakField = NSTextField()
    private let shortBreakStepper = NSStepper()
    private let longBreakField = NSTextField()
    private let longBreakStepper = NSStepper()
    private let longBreakEveryField = NSTextField()
    private let longBreakEveryStepper = NSStepper()
    private let dailyGoalField = NSTextField()
    private let dailyGoalStepper = NSStepper()
    private let focusSoundPopup = NSPopUpButton()
    private let breakSoundPopup = NSPopUpButton()
    private let launchAtLoginSwitch = NSSwitch()
    private let timerShortcutButton = ShortcutRecorderButton(shortcut: HotkeySettings.defaults.timer)
    private let floatingTimerShortcutButton = ShortcutRecorderButton(shortcut: HotkeySettings.defaults.floatingTimer)
    private let captureNoteShortcutButton = ShortcutRecorderButton(shortcut: HotkeySettings.defaults.captureNote)
    private let restoreDefaultsButton = NSButton(title: "Restore Defaults", target: nil, action: nil)
    private let saveButton = NSButton(title: "Save", target: nil, action: nil)
    private let cancelButton = NSButton(title: "Cancel", target: nil, action: nil)
    private var representedConfig = PmdrConfig.defaults
    private var representedLoginItemEnabled = false
    private var representedHotkeySettings = HotkeySettings.defaults

    init(
        client: PmdrClient,
        onSaved: @escaping (HotkeySettings) -> Void,
        onShortcutRecordingChanged: @escaping (Bool) -> Void
    ) {
        self.client = client
        self.onSaved = onSaved
        self.onShortcutRecordingChanged = onShortcutRecordingChanged
        self.window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 350),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        super.init()
        buildWindow()
    }

    func show(
        config: PmdrConfig,
        loginItemEnabled: Bool,
        hotkeySettings: HotkeySettings
    ) {
        representedConfig = config
        representedLoginItemEnabled = loginItemEnabled
        representedHotkeySettings = hotkeySettings
        apply(config)
        apply(loginItemEnabled: loginItemEnabled, hotkeySettings: hotkeySettings)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func buildWindow() {
        window.title = "Settings"
        window.isReleasedWhenClosed = false

        let content = NSStackView()
        content.orientation = .vertical
        content.alignment = .leading
        content.spacing = 12
        content.translatesAutoresizingMaskIntoConstraints = false

        let numericPairs: [(NSTextField, NSStepper, Int, Int)] = [
            (focusField, focusStepper, 1, 240),
            (shortBreakField, shortBreakStepper, 1, 60),
            (longBreakField, longBreakStepper, 1, 120),
            (longBreakEveryField, longBreakEveryStepper, 1, 20),
            (dailyGoalField, dailyGoalStepper, 1, 99),
        ]
        for (field, stepper, minVal, maxVal) in numericPairs {
            configureNumericField(field, stepper: stepper, min: minVal, max: maxVal)
        }

        configureSoundPopup(focusSoundPopup)
        configureSoundPopup(breakSoundPopup)
        configureShortcutRecorders()

        content.addArrangedSubview(sectionHeader("General"))
        let launchAtLoginRow = row(label: LoginItemSetting.title, control: launchAtLoginSwitch)
        content.addArrangedSubview(launchAtLoginRow)
        content.addArrangedSubview(sectionHeader("Timer"))
        content.addArrangedSubview(row(label: "Focus minutes", control: numericControl(focusField, focusStepper)))
        content.addArrangedSubview(row(label: "Short break minutes", control: numericControl(shortBreakField, shortBreakStepper)))
        content.addArrangedSubview(row(label: "Long break minutes", control: numericControl(longBreakField, longBreakStepper)))
        content.addArrangedSubview(row(label: "Long break cadence", control: numericControl(longBreakEveryField, longBreakEveryStepper)))
        content.addArrangedSubview(row(label: "Daily goal", control: numericControl(dailyGoalField, dailyGoalStepper)))
        content.addArrangedSubview(row(label: "Focus end sound", control: focusSoundPopup))
        let breakSoundRow = row(label: "Break end sound", control: breakSoundPopup)
        content.addArrangedSubview(breakSoundRow)
        content.addArrangedSubview(sectionHeader("Keyboard Shortcuts"))
        content.addArrangedSubview(row(label: "Timer", control: timerShortcutButton))
        content.addArrangedSubview(row(label: "Floating timer", control: floatingTimerShortcutButton))
        let lastShortcutRow = row(label: "Capture note", control: captureNoteShortcutButton)
        content.addArrangedSubview(lastShortcutRow)

        content.addArrangedSubview(footerRow())

        // Sections are separated by whitespace alone — rules between every group
        // crowd a window this dense. The footer gets a wider gap still, so it
        // reads as window-wide rather than part of Keyboard Shortcuts.
        let sectionGap: CGFloat = 24
        content.setCustomSpacing(sectionGap, after: launchAtLoginRow)
        content.setCustomSpacing(sectionGap, after: breakSoundRow)
        content.setCustomSpacing(36, after: lastShortcutRow)

        // Use the stack's natural (fitting) size to drive the window height so
        // there is no dead space below the button row.
        let inset: CGFloat = 24
        let stackFit = content.fittingSize
        let contentWidth = window.contentRect(forFrameRect: window.frame).width
        let contentHeight = stackFit.height + inset * 2
        window.setContentSize(NSSize(width: contentWidth, height: contentHeight))

        let root = window.contentView!
        root.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: inset),
            content.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -inset),
            content.topAnchor.constraint(equalTo: root.topAnchor, constant: inset),
            content.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -inset),
        ])
    }

    /// Returns a fixed-width container holding a right-aligned text field and an NSStepper.
    /// Total width matches the sound popup buttons (180 pt) so all rows align uniformly.
    private func numericControl(_ field: NSTextField, _ stepper: NSStepper) -> NSView {
        let container = NSView()
        container.translatesAutoresizingMaskIntoConstraints = false
        field.translatesAutoresizingMaskIntoConstraints = false
        stepper.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(field)
        container.addSubview(stepper)

        // Stepper sits on the right; text field fills the remaining space.
        let stepperWidth: CGFloat = 19
        let gap: CGFloat = 4
        let totalWidth: CGFloat = 180

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: totalWidth),
            container.heightAnchor.constraint(equalToConstant: 22),

            stepper.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            stepper.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            stepper.widthAnchor.constraint(equalToConstant: stepperWidth),

            field.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            field.trailingAnchor.constraint(equalTo: stepper.leadingAnchor, constant: -gap),
            field.centerYAnchor.constraint(equalTo: container.centerYAnchor),
        ])
        return container
    }

    private func configureNumericField(_ field: NSTextField, stepper: NSStepper, min: Int, max: Int) {
        let formatter = NumberFormatter()
        formatter.allowsFloats = false
        formatter.minimum = NSNumber(value: min)
        formatter.maximum = NSNumber(value: max)
        formatter.numberStyle = .none
        field.alignment = .right
        field.formatter = formatter
        field.delegate = self

        stepper.minValue = Double(min)
        stepper.maxValue = Double(max)
        stepper.increment = 1
        stepper.valueWraps = false
        stepper.target = self
        stepper.action = #selector(stepperChanged(_:))
        // Tag both views with the same tag so the stepper handler can find the paired field.
        field.tag = ObjectIdentifier(field).hashValue & 0xFFFF
        stepper.tag = field.tag
    }

    @objc private func stepperChanged(_ sender: NSStepper) {
        // Find the text field that shares this stepper's tag and update it.
        for field in [focusField, shortBreakField, longBreakField, longBreakEveryField, dailyGoalField] {
            if field.tag == sender.tag {
                field.integerValue = sender.integerValue
                break
            }
        }
    }

    private func configureSoundPopup(_ popup: NSPopUpButton) {
        popup.removeAllItems()
        popup.addItems(withTitles: Self.soundNames)
        popup.target = self
        popup.action = #selector(playSelectedSound(_:))
        popup.translatesAutoresizingMaskIntoConstraints = false
        popup.widthAnchor.constraint(equalToConstant: 180).isActive = true
    }

    private func configureShortcutRecorders() {
        for recorder in [timerShortcutButton, floatingTimerShortcutButton, captureNoteShortcutButton] {
            recorder.onRecordingChanged = { [weak self] isRecording in
                self?.saveButton.keyEquivalent = isRecording ? "" : "\r"
                self?.onShortcutRecordingChanged(isRecording)
            }
            recorder.widthAnchor.constraint(greaterThanOrEqualToConstant: 92).isActive = true
        }
    }

    private func row(label: String, control: NSView) -> NSStackView {
        let labelView = NSTextField(labelWithString: label)
        labelView.alignment = .right
        labelView.translatesAutoresizingMaskIntoConstraints = false
        labelView.widthAnchor.constraint(equalToConstant: 156).isActive = true

        let stack = NSStackView(views: [labelView, control])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 20
        return stack
    }

    private func sectionHeader(_ title: String) -> NSTextField {
        let header = NSTextField(labelWithString: title)
        header.font = .systemFont(ofSize: 13, weight: .semibold)
        return header
    }

    /// Resets every section, not just the shortcuts — the button sits in the
    /// window-wide footer, so it restores the window-wide defaults. Nothing is
    /// written until Save.
    @objc private func restoreDefaults(_ sender: NSButton) {
        apply(PmdrConfig.defaults)
        apply(loginItemEnabled: false, hotkeySettings: .defaults)
    }

    private func footerRow() -> NSStackView {
        restoreDefaultsButton.target = self
        restoreDefaultsButton.action = #selector(restoreDefaults(_:))
        restoreDefaultsButton.bezelStyle = .rounded
        restoreDefaultsButton.toolTip = "Reset every setting in this window to its default."

        saveButton.target = self
        saveButton.action = #selector(save(_:))
        saveButton.keyEquivalent = "\r"
        cancelButton.target = self
        cancelButton.action = #selector(cancel(_:))
        cancelButton.keyEquivalent = "\u{1b}"

        let spacer = NSView()
        spacer.translatesAutoresizingMaskIntoConstraints = false
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let stack = NSStackView(views: [restoreDefaultsButton, spacer, cancelButton, saveButton])
        stack.orientation = .horizontal
        stack.alignment = .centerY
        stack.spacing = 8
        // Width matches the full content area (window 420pt − 24pt × 2 padding).
        stack.widthAnchor.constraint(equalToConstant: 372).isActive = true
        return stack
    }

    private func apply(_ config: PmdrConfig) {
        focusField.integerValue = config.focusMinutes
        focusStepper.integerValue = config.focusMinutes
        shortBreakField.integerValue = config.shortBreakMinutes
        shortBreakStepper.integerValue = config.shortBreakMinutes
        longBreakField.integerValue = config.longBreakMinutes
        longBreakStepper.integerValue = config.longBreakMinutes
        longBreakEveryField.integerValue = config.longBreakEvery
        longBreakEveryStepper.integerValue = config.longBreakEvery
        dailyGoalField.integerValue = config.dailyGoal
        dailyGoalStepper.integerValue = config.dailyGoal
        selectSound(config.focusEndSound, in: focusSoundPopup)
        selectSound(config.breakEndSound, in: breakSoundPopup)
    }

    private func apply(loginItemEnabled: Bool, hotkeySettings: HotkeySettings) {
        launchAtLoginSwitch.state = loginItemEnabled ? .on : .off
        timerShortcutButton.setShortcut(hotkeySettings.timer)
        floatingTimerShortcutButton.setShortcut(hotkeySettings.floatingTimer)
        captureNoteShortcutButton.setShortcut(hotkeySettings.captureNote)
    }

    func controlTextDidChange(_ obj: Notification) {
        guard let field = obj.object as? NSTextField else { return }
        // Keep the stepper in sync when the user edits the text field directly.
        let pairs: [(NSTextField, NSStepper)] = [
            (focusField, focusStepper),
            (shortBreakField, shortBreakStepper),
            (longBreakField, longBreakStepper),
            (longBreakEveryField, longBreakEveryStepper),
            (dailyGoalField, dailyGoalStepper),
        ]
        for (f, s) in pairs where f === field {
            s.integerValue = field.integerValue
            break
        }
    }

    func control(
        _ control: NSControl,
        textView: NSTextView,
        doCommandBy commandSelector: Selector
    ) -> Bool {
        guard let field = control as? NSTextField else { return false }
        let pairs: [(NSTextField, NSStepper)] = [
            (focusField, focusStepper),
            (shortBreakField, shortBreakStepper),
            (longBreakField, longBreakStepper),
            (longBreakEveryField, longBreakEveryStepper),
            (dailyGoalField, dailyGoalStepper),
        ]
        guard let (_, stepper) = pairs.first(where: { $0.0 === field }) else { return false }
        let delta: Int
        if commandSelector == #selector(NSResponder.moveUp(_:)) {
            delta = 1
        } else if commandSelector == #selector(NSResponder.moveDown(_:)) {
            delta = -1
        } else {
            return false
        }
        let newValue = min(Int(stepper.maxValue), max(Int(stepper.minValue), field.integerValue + delta))
        field.integerValue = newValue
        stepper.integerValue = newValue
        return true
    }

    private func selectSound(_ sound: String, in popup: NSPopUpButton) {
        if !Self.soundNames.contains(sound) {
            popup.addItem(withTitle: sound)
        }
        popup.selectItem(withTitle: sound)
    }

    @objc private func playSelectedSound(_ sender: NSPopUpButton) {
        guard let sound = sender.titleOfSelectedItem else { return }
        NSSound(named: NSSound.Name(sound))?.play()
    }

    @objc private func cancel(_ sender: NSButton) {
        apply(representedConfig)
        apply(
            loginItemEnabled: representedLoginItemEnabled,
            hotkeySettings: representedHotkeySettings
        )
        window.close()
    }

    @objc private func save(_ sender: NSButton) {
        guard
            focusField.integerValue > 0,
            shortBreakField.integerValue > 0,
            longBreakField.integerValue > 0,
            longBreakEveryField.integerValue > 0,
            dailyGoalField.integerValue > 0,
            let focusSound = focusSoundPopup.titleOfSelectedItem,
            let breakSound = breakSoundPopup.titleOfSelectedItem
        else {
            showValidationAlert()
            return
        }

        let shortcuts = HotkeySettings(
            timer: timerShortcutButton.shortcut,
            floatingTimer: floatingTimerShortcutButton.shortcut,
            captureNote: captureNoteShortcutButton.shortcut
        )
        let shortcutIdentities = shortcuts.all.map { "\($0.keyCode):\($0.modifiers)" }
        guard Set(shortcutIdentities).count == shortcutIdentities.count else {
            showShortcutValidationAlert()
            return
        }

        saveButton.isEnabled = false
        let updates = [
            ("focusMinutes", "\(focusField.integerValue)"),
            ("shortBreakMinutes", "\(shortBreakField.integerValue)"),
            ("longBreakMinutes", "\(longBreakField.integerValue)"),
            ("longBreakEvery", "\(longBreakEveryField.integerValue)"),
            ("dailyGoal", "\(dailyGoalField.integerValue)"),
            ("focusEndSound", focusSound),
            ("breakEndSound", breakSound),
        ]
        let loginItemEnabled = launchAtLoginSwitch.state == .on
        let loginItemChanged = representedLoginItemEnabled != loginItemEnabled

        Task { [client, onSaved, weak self] in
            do {
                for update in updates {
                    try await client.setConfigValue(key: update.0, value: update.1)
                }
                if loginItemChanged {
                    try await client.setAppLoginItem(enabled: loginItemEnabled)
                }
                await MainActor.run {
                    self?.saveButton.isEnabled = true
                    self?.window.close()
                    onSaved(shortcuts)
                }
            } catch {
                await MainActor.run {
                    self?.saveButton.isEnabled = true
                    self?.showSaveError(error)
                }
            }
        }
    }

    private func showValidationAlert() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Invalid settings"
        alert.informativeText = "Durations and cadence must be positive whole numbers."
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }

    private func showShortcutValidationAlert() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Shortcuts must be unique"
        alert.informativeText = "Choose a different shortcut for each action."
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }

    private func showSaveError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Could not save settings"
        alert.informativeText = String(describing: error)
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: window)
    }
}
