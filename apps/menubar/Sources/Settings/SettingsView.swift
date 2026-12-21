import AppKit
import PmdrMenubarCore
import SwiftUI

/// The Settings window (Paper: Settings · v2): grouped cards of native
/// controls on the dark Bezel ground. Every change applies live.
///
/// Thin by design — reads `SettingsModel` and calls its intents. Clamping,
/// debouncing, CLI writes and failure handling all live in the model.
struct SettingsView: View {
    let model: SettingsModel

    @AppStorage("autoStartBreaks") private var autoStartBreaks = false
    @AppStorage(FocusModeShortcuts.userDefaultsEnabledKey) private var focusModeEnabled = false
    /// Bundled Shortcuts not yet added; nil until `shortcuts list` answers.
    @State private var missingShortcuts: [String]?
    @State private var isConfirmingRestore = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isAtDefaults: Bool {
        model.isAtDefaults && !autoStartBreaks && !focusModeEnabled
    }

    var body: some View {
        VStack(spacing: SettingsMetrics.sectionSpacing) {
            if let message = model.errorMessage {
                SettingsCard {
                    errorRow(message)
                        .padding(.vertical, Spacing.md)
                }
                .transition(.reveal(reduceMotion: reduceMotion))
            }

            SettingsSection("General") {
                SettingsCard {
                    SettingsRow(SettingsModel.loginItemTitle) {
                        settingsSwitch(SettingsModel.loginItemTitle, isOn: Binding(
                            get: { model.launchAtLogin },
                            set: { model.setLaunchAtLogin($0) }
                        ))
                    }
                }
            }

            SettingsSection("Timer") {
                SettingsCard {
                    CycleStrip(cycle: CyclePreview(values: model.values))
                    ForEach(Array(SettingsNumber.allCases.enumerated()), id: \.element) { index, number in
                        numberRow(number, divided: index > 0)
                    }
                    SettingsRow("Start breaks automatically", divided: true) {
                        settingsSwitch("Start breaks automatically", isOn: $autoStartBreaks)
                    }
                    .help("Start a break when focus ends while the menu bar app is running.")
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SettingsSection("Focus") {
                    SettingsCard {
                        SettingsRow("Do Not Disturb during focus") {
                            settingsSwitch("Do Not Disturb during focus", isOn: $focusModeEnabled)
                        }
                    }
                }
                focusFooter
                    .padding(.leading, SettingsMetrics.headerInset)
            }
            .task { await refreshMissingShortcuts() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await refreshMissingShortcuts() }
            }
            .onChange(of: focusModeEnabled) { _, enabled in
                guard enabled else { return }
                Task {
                    await refreshMissingShortcuts()
                    addMissingShortcuts()
                    // Lets pmdr leave a Focus the user set themselves alone.
                    _ = await SystemFocusStatusReader.requestAuthorization()
                }
            }

            SettingsSection("Sounds") {
                HStack(spacing: Spacing.sm) {
                    ForEach(SettingsSound.allCases, id: \.self) { sound in
                        SoundCard(model: model, sound: sound)
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                SettingsSection("Keyboard Shortcuts") {
                    SettingsCard {
                        ForEach(Array(ShortcutSlot.allCases.enumerated()), id: \.element) { index, slot in
                            SettingsRow(slot.title, divided: index > 0) {
                                ShortcutRecorderField(model: model, slot: slot, shortcut: model.shortcuts[slot])
                                    .fixedSize()
                            }
                        }
                    }
                }
                VStack(alignment: .leading, spacing: 0) {
                    shortcutFooter
                    HStack {
                        Spacer()
                        Button("Restore Defaults…") { isConfirmingRestore = true }
                            .disabled(isAtDefaults)
                            .help("Reset every setting in this window to its default.")
                    }
                    .frame(height: 60)
                }
                .padding(.leading, SettingsMetrics.headerInset)
            }
        }
        .frame(width: SettingsMetrics.contentWidth)
        // The native title bar is shorter than the design's 52 pt band.
        .padding(.top, Spacing.md)
        .padding(.bottom, Spacing.sm)
        .frame(width: SettingsMetrics.windowWidth)
        .fixedSize(horizontal: false, vertical: true)
        .foregroundStyle(SettingsPalette.text)
        .background(SettingsPalette.ground)
        .environment(\.colorScheme, .dark)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.errorMessage)
        .animation(Motion.snappy, value: model.shortcutConflict)
        .confirmationDialog(
            "Restore default settings?",
            isPresented: $isConfirmingRestore
        ) {
            Button("Restore Defaults", role: .destructive) {
                autoStartBreaks = false
                focusModeEnabled = false
                model.restoreDefaults()
            }
        } message: {
            Text("Timer lengths, sounds and keyboard shortcuts return to their defaults. Automatic breaks and Do Not Disturb during focus turn off. \(SettingsModel.loginItemTitle) is left as it is. Changes apply immediately.")
        }
    }

    // MARK: Rows

    private func settingsSwitch(_ title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
            // The explicit style tint is honored on macOS 14; `.tint` isn't
            // reliably applied to switches there.
            .toggleStyle(SwitchToggleStyle(tint: SettingsPalette.focus))
            .controlSize(.small)
            .labelsHidden()
    }

    @ViewBuilder
    private var focusFooter: some View {
        if focusModeEnabled, let missing = missingShortcuts, !missing.isEmpty {
            HStack(spacing: Spacing.sm) {
                Label("Click Add Shortcut when Shortcuts asks.", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(PmdrColor.warning)
                Button("Add Again") { addMissingShortcuts() }
                    .controlSize(.small)
            }
            .font(SettingsFont.caption)
        } else {
            Text("Turns Do Not Disturb on when focus starts and off when it ends. A Focus you turned on yourself is left alone.")
                .foregroundStyle(SettingsPalette.secondaryText)
                .font(SettingsFont.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func refreshMissingShortcuts() async {
        missingShortcuts = FocusModeShortcuts.missing(from: await CommandLineShortcutRunner.listShortcuts())
    }

    /// macOS only lets the user add a Shortcut, so open each one for them to confirm.
    private func addMissingShortcuts() {
        for name in missingShortcuts ?? [] {
            if let url = Bundle.main.url(forResource: name, withExtension: "shortcut") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    private func numberRow(_ number: SettingsNumber, divided: Bool) -> some View {
        // The model clamps, so neither the field nor the stepper can hold an
        // out-of-range value.
        let value = Binding(
            get: { model.values[number] },
            set: { model.set(number, to: $0) }
        )
        return SettingsRow(number.title, divided: divided) {
            HStack(spacing: 9) {
                HStack(spacing: 5) {
                    SettingsNumberField(number: number, value: value)
                    Text(number.unit)
                        .font(SettingsFont.row)
                        .foregroundStyle(SettingsPalette.secondaryText)
                        .frame(width: SettingsMetrics.unitWidth, alignment: .leading)
                }
                Stepper(number.title, value: value, in: number.range)
                    .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private var shortcutFooter: some View {
        if let conflict = model.shortcutConflict {
            Label(conflict.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
                .font(SettingsFont.caption)
                .transition(.opacity)
        } else {
            Text("Click a shortcut, then press the new combination. Esc cancels.")
                .foregroundStyle(SettingsPalette.secondaryText)
                .font(SettingsFont.caption)
                .transition(.opacity)
        }
    }

    private func errorRow(_ message: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Spacing.sm) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
            Text(message)
                .font(SettingsFont.row)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button {
                model.dismissError()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(SettingsPalette.secondaryText)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
            .accessibilityLabel("Dismiss error")
        }
    }
}

// MARK: - Layout

/// A titled group: a 28 pt header above its card(s).
private struct SettingsSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .font(SettingsFont.header)
                .padding(.leading, SettingsMetrics.headerInset)
                .frame(maxWidth: .infinity, minHeight: SettingsMetrics.headerHeight, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            content
        }
    }
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, SettingsMetrics.cardInset)
            .background(SettingsPalette.card,
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// A label on the left, a control on the right, with an optional hairline
/// above it.
private struct SettingsRow<Control: View>: View {
    let title: String
    var divided = false
    @ViewBuilder let control: Control

    init(_ title: String, divided: Bool = false, @ViewBuilder control: () -> Control) {
        self.title = title
        self.divided = divided
        self.control = control()
    }

    var body: some View {
        HStack {
            Text(title).font(SettingsFont.row)
            Spacer(minLength: Spacing.sm)
            control
        }
        .frame(height: SettingsMetrics.rowHeight)
        .overlay(alignment: .top) {
            if divided { SettingsHairline() }
        }
    }
}

private struct SettingsHairline: View {
    var body: some View {
        Rectangle()
            .fill(SettingsPalette.hairline)
            .frame(height: 1)
            .accessibilityHidden(true)
    }
}

// MARK: - Cycle preview

/// Read-only strip of one cycle, each segment as wide as its minutes.
private struct CycleStrip: View {
    let cycle: CyclePreview
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            GeometryReader { proxy in
                let widths = cycle.widths(in: proxy.size.width, gap: SettingsMetrics.stripGap)
                HStack(spacing: SettingsMetrics.stripGap) {
                    ForEach(Array(zip(cycle.segments, widths).enumerated()), id: \.offset) { _, pair in
                        RoundedRectangle(cornerRadius: SettingsMetrics.stripRadius, style: .continuous)
                            .fill(color(pair.0.kind))
                            .frame(width: pair.1)
                    }
                }
            }
            .frame(height: SettingsMetrics.stripHeight)
            HStack {
                Text(cycle.summary)
                Spacer(minLength: Spacing.sm)
                Text(cycle.totalText)
                    .font(SettingsFont.captionMono)
            }
            .font(SettingsFont.caption)
            .foregroundStyle(SettingsPalette.secondaryText)
        }
        .padding(.top, 14)
        .padding(.bottom, Spacing.md)
        .overlay(alignment: .bottom) { SettingsHairline() }
        .animation(Motion.unlessReduced(Motion.snappy, reduceMotion), value: cycle)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(cycle.summary). \(cycle.totalMinutes) minutes in total.")
    }

    private func color(_ kind: CyclePreview.Kind) -> Color {
        switch kind {
        case .focus: SettingsPalette.focus
        case .shortBreak: SettingsPalette.shortBreak
        case .longBreak: SettingsPalette.longBreak
        }
    }
}

// MARK: - Sounds

/// Play previews the current sound; the rest of the card is a popup for
/// choosing another (which previews it too).
private struct SoundCard: View {
    let model: SettingsModel
    let sound: SettingsSound

    private var accent: Color { sound == .focusEnd ? SettingsPalette.focus : SettingsPalette.longBreak }

    var body: some View {
        let name = model.values[sound]
        HStack(spacing: 10) {
            Button {
                model.previewSound(for: sound)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(accent)
                    .offset(x: 1)
                    .frame(width: SettingsMetrics.playButton, height: SettingsMetrics.playButton)
                    .background(SettingsPalette.control, in: Circle())
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help("Play \(name)")
            .accessibilityLabel("Play \(sound.title.lowercased()) sound")

            Menu {
                // Picker only calls the setter on a user choice, so loading or
                // restoring defaults never plays a sound.
                Picker(sound.title, selection: Binding(
                    get: { model.values[sound] },
                    set: { model.chooseSound($0, for: sound) }
                )) {
                    ForEach(model.values.soundOptions(for: sound), id: \.self) { option in
                        Text(option).tag(option)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } label: {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(sound.title)
                            .font(SettingsFont.caption)
                            .foregroundStyle(SettingsPalette.secondaryText)
                        Text(name)
                            .font(SettingsFont.value)
                            .foregroundStyle(SettingsPalette.text)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(SettingsPalette.tertiaryText)
                }
                .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .accessibilityLabel(sound.title)
            .accessibilityValue(name)
        }
        .padding(SettingsMetrics.cardInset)
        .frame(maxWidth: .infinity)
        .background(SettingsPalette.card,
                    in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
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
            .textFieldStyle(.plain)
            .font(SettingsFont.value)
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
