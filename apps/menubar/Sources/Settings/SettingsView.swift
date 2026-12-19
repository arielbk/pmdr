import AppKit
import PmdrMenubarCore
import SwiftUI

/// The Settings window: a grouped form that applies every change live.
///
/// Thin by design — reads `SettingsModel` and calls its intents. Clamping,
/// debouncing, CLI writes and failure handling all live in the model.
struct SettingsView: View {
    let model: SettingsModel

    @AppStorage("autoStartBreaks") private var autoStartBreaks = false
    @State private var isConfirmingRestore = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isAtDefaults: Bool { model.isAtDefaults && !autoStartBreaks }

    var body: some View {
        Form {
            if let message = model.errorMessage {
                Section {
                    errorRow(message)
                }
                .transition(.reveal(reduceMotion: reduceMotion))
            }

            Section("General") {
                Toggle(SettingsModel.loginItemTitle, isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .toggleStyle(.switch)
            }

            Section("Timer") {
                ForEach(SettingsNumber.allCases, id: \.self) { number in
                    numberRow(number)
                }
                Toggle("Start breaks automatically", isOn: $autoStartBreaks)
                    .toggleStyle(.switch)
                    .help("Start a break when focus ends while the menu bar app is running.")
            }

            Section("Sounds") {
                ForEach(SettingsSound.allCases, id: \.self) { sound in
                    soundPicker(sound)
                }
            }

            Section {
                ForEach(ShortcutSlot.allCases, id: \.self) { slot in
                    LabeledContent(slot.title) {
                        ShortcutRecorderField(model: model, slot: slot, shortcut: model.shortcuts[slot])
                            .fixedSize()
                    }
                }
            } header: {
                Text("Keyboard Shortcuts")
            } footer: {
                shortcutFooter
            }

            Section {
                HStack {
                    Spacer()
                    Button("Restore Defaults…") { isConfirmingRestore = true }
                        .disabled(isAtDefaults)
                        .help("Reset every setting in this window to its default.")
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.errorMessage)
        .animation(Motion.snappy, value: model.shortcutConflict)
        .confirmationDialog(
            "Restore default settings?",
            isPresented: $isConfirmingRestore
        ) {
            Button("Restore Defaults", role: .destructive) {
                autoStartBreaks = false
                model.restoreDefaults()
            }
        } message: {
            Text("Timer lengths, sounds and keyboard shortcuts return to their defaults. Automatic breaks turn off. \(SettingsModel.loginItemTitle) is left as it is. Changes apply immediately.")
        }
    }

    // MARK: Rows

    private func numberRow(_ number: SettingsNumber) -> some View {
        // The model clamps, so neither the field nor the stepper can hold an
        // out-of-range value.
        let value = Binding(
            get: { model.values[number] },
            set: { model.set(number, to: $0) }
        )
        return LabeledContent(number.title) {
            HStack(spacing: Spacing.xs) {
                SettingsNumberField(number: number, value: value)
                Text(number.unit)
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)
                Stepper(number.title, value: value, in: number.range)
                    .labelsHidden()
            }
        }
    }

    private func soundPicker(_ sound: SettingsSound) -> some View {
        // Picker only calls the setter on a user choice, so loading or
        // restoring defaults never plays a sound.
        Picker(sound.title, selection: Binding(
            get: { model.values[sound] },
            set: { model.chooseSound($0, for: sound) }
        )) {
            ForEach(model.values.soundOptions(for: sound), id: \.self) { name in
                Text(name).tag(name)
            }
        }
    }

    @ViewBuilder
    private var shortcutFooter: some View {
        if let conflict = model.shortcutConflict {
            Label(conflict.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
                .font(.caption)
                .transition(.opacity)
        } else {
            Text("Click a shortcut, then press the new combination. Esc cancels.")
                .foregroundStyle(.secondary)
                .font(.caption)
                .transition(.opacity)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
            Text(message)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button {
                model.dismissError()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss error")
        }
    }
}

/// Keep the editable string separate from the live integer so clearing a
/// field to type its replacement never sends a zero to the CLI.
private struct SettingsNumberField: View {
    let number: SettingsNumber
    @Binding var value: Int
    @State private var draft = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(number.title, text: $draft)
            .labelsHidden()
            .multilineTextAlignment(.trailing)
            .monospacedDigit()
            .frame(width: 48)
            .focused($focused)
            .onChange(of: value, initial: true) { _, current in
                // Follow steppers, restored defaults and failed-write rollback.
                draft = String(current)
            }
            .onChange(of: draft) { previous, proposed in
                let accepted = number.editingText(proposed, replacing: previous)
                if accepted != proposed { draft = accepted }
                if let next = Int(accepted), next != value { value = next }
            }
            .onSubmit { draft = String(value) }
            .onChange(of: focused) { _, editing in
                if !editing { draft = String(value) }
            }
    }
}

/// Wraps the AppKit `ShortcutRecorderButton`. Recording needs first-responder
/// status plus a local event monitor (to see modifier-only presses and beat
/// key-equivalent dispatch), which SwiftUI has no equivalent for.
struct ShortcutRecorderField: NSViewRepresentable {
    let model: SettingsModel
    let slot: ShortcutSlot
    /// Read in the parent's body so a change re-runs `updateNSView`.
    let shortcut: HotkeyShortcut

    func makeNSView(context: Context) -> ShortcutRecorderButton {
        let button = ShortcutRecorderButton(shortcut: shortcut)
        let model = self.model
        let slot = self.slot
        button.onShortcutRecorded = { [weak button] recorded in
            model.record(recorded, for: slot)
            // Refused (duplicate or failed registration): show the old value.
            button?.setShortcut(model.shortcuts[slot])
        }
        button.onRecordingChanged = { model.setRecordingShortcut($0) }
        return button
    }

    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        if button.shortcut != shortcut { button.setShortcut(shortcut) }
    }
}
