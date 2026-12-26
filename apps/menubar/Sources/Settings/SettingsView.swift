import AppKit
import PmdrMenubarCore
import SwiftUI

/// The sidebar's sections, in order.
enum SettingsPane: CaseIterable, Hashable {
    case general, timer, shortcuts

    var title: String {
        switch self {
        case .general: "General"
        case .timer: "Timer"
        case .shortcuts: "Shortcuts"
        }
    }

    var symbol: String {
        switch self {
        case .general: "slider.horizontal.3"
        case .timer: "stopwatch"
        case .shortcuts: "keyboard"
        }
    }
}

/// The Settings window (Paper: Settings · Directions, "B · Sidebar"): a
/// sidebar of sections beside one pane of native controls. Every change
/// applies live.
///
/// Thin by design — reads `SettingsModel` and calls its intents. Clamping,
/// debouncing, CLI writes and failure handling all live in the model.
struct SettingsView: View {
    let model: SettingsModel

    @AppStorage("autoStartBreaks") private var autoStartBreaks = false
    @State private var pane: SettingsPane
    @State private var isConfirmingRestore = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Opens on Timer, the section people come here for.
    init(model: SettingsModel, pane: SettingsPane = .timer) {
        self.model = model
        _pane = State(initialValue: pane)
    }

    private var isAtDefaults: Bool { model.isAtDefaults && !autoStartBreaks }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            detail
        }
        .frame(width: SettingsMetrics.windowSize.width, height: SettingsMetrics.windowSize.height)
        .foregroundStyle(SettingsPalette.text)
        .background(SettingsPalette.ground)
        .ignoresSafeArea(edges: .top)
        .environment(\.colorScheme, .dark)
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
            Text("Timer lengths, sounds and keyboard shortcuts return to their defaults. Automatic breaks turn off. \(SettingsModel.loginItemTitle) and \(SettingsModel.updateCheckTitle) are left as they are. Changes apply immediately.")
        }
    }

    // MARK: Sidebar

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(SettingsPane.allCases, id: \.self) { sidebarRow($0) }
            Spacer(minLength: 0)
            Button {
                isConfirmingRestore = true
            } label: {
                Text("Restore Defaults…").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .disabled(isAtDefaults)
            .help("Reset timer, sound and shortcut settings to their defaults.")
        }
        .padding(.horizontal, 12)
        .padding(.top, SettingsMetrics.sidebarTopInset)
        .padding(.bottom, 16)
        .frame(width: SettingsMetrics.sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(SettingsPalette.sidebar)
        .overlay(alignment: .trailing) {
            SettingsPalette.divider.frame(width: 1)
        }
    }

    private func sidebarRow(_ item: SettingsPane) -> some View {
        let selected = item == pane
        return Button {
            pane = item
        } label: {
            HStack(spacing: 10) {
                Image(systemName: item.symbol)
                    .font(.system(size: 13))
                    .foregroundStyle(selected ? SettingsPalette.focus : SettingsPalette.secondaryText)
                    .frame(width: 18)
                    .accessibilityHidden(true)
                Text(item.title)
                    .font(selected ? SettingsFont.value : SettingsFont.row)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(
                selected ? SettingsPalette.hairline : .clear,
                in: RoundedRectangle(cornerRadius: Radius.control, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Detail

    private var detail: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(pane.title)
                    .font(SettingsFont.title)
                    .frame(height: 26)
                    .accessibilityAddTraits(.isHeader)
                if pane == .shortcuts { shortcutHint }
            }
            .padding(.horizontal, SettingsMetrics.paneInset)
            .padding(.top, 24)

            // Everything fits; this only scrolls if a long error pushes it down.
            ScrollView {
                VStack(alignment: .leading, spacing: SettingsMetrics.groupSpacing) {
                    if let message = model.errorMessage {
                        SettingsCard {
                            errorRow(message)
                                .padding(.vertical, Spacing.md)
                        }
                        .transition(.reveal(reduceMotion: reduceMotion))
                    }
                    paneContent
                }
                .padding(.horizontal, SettingsMetrics.paneInset)
                .padding(.top, SettingsMetrics.groupSpacing)
                .padding(.bottom, 24)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private var paneContent: some View {
        switch pane {
        case .general:
            SettingsCard {
                SettingsRow(SettingsModel.loginItemTitle) {
                    settingsSwitch(SettingsModel.loginItemTitle, isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    ))
                }
                SettingsRow(SettingsModel.updateCheckTitle,
                            detail: "Once a day, and counted anonymously", divided: true) {
                    settingsSwitch(SettingsModel.updateCheckTitle, isOn: Binding(
                        get: { model.values.updateCheck },
                        set: { model.setUpdateCheck($0) }
                    ))
                }
                .help("Sends the pmdr version, that this is a Mac, and whether it's the first check this week or month. Nothing that identifies you.")
            }
            VStack(alignment: .leading, spacing: 10) {
                Text("Sounds")
                    .font(SettingsFont.header)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: Spacing.md) {
                    ForEach(SettingsSound.allCases, id: \.self) { sound in
                        SoundCard(model: model, sound: sound)
                    }
                }
            }
        case .timer:
            // The strip explains the whole cycle at a glance, so it gets more
            // air than the groups below it.
            CycleStrip(cycle: CyclePreview(values: model.values))
                .padding(.vertical, SettingsMetrics.stripMargin)
            SettingsCard {
                numberRow(.focusMinutes)
                numberRow(.shortBreakMinutes, divided: true)
                numberRow(.longBreakMinutes, divided: true)
                numberRow(.longBreakEvery, divided: true)
            }
            SettingsCard {
                numberRow(.dailyGoal)
                SettingsRow("Start breaks automatically", divided: true) {
                    settingsSwitch("Start breaks automatically", isOn: $autoStartBreaks)
                }
                .help("Start a break when focus ends while the menu bar app is running.")
            }
        case .shortcuts:
            SettingsCard {
                ForEach(Array(ShortcutSlot.allCases.enumerated()), id: \.element) { index, slot in
                    SettingsRow(slot.title, detail: slot.detail, divided: index > 0) {
                        ShortcutRecorderField(model: model, slot: slot, shortcut: model.shortcuts[slot])
                            .fixedSize()
                    }
                }
            }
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

    private func numberRow(_ number: SettingsNumber, divided: Bool = false) -> some View {
        // The model clamps, so neither the field nor the stepper can hold an
        // out-of-range value.
        let value = Binding(
            get: { model.values[number] },
            set: { model.set(number, to: $0) }
        )
        return SettingsRow(number.title, swatch: swatch(number), divided: divided) {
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

    /// Ties a length to its segments in the cycle strip. "Long break every"
    /// has no segment of its own but keeps the lane, so the labels line up.
    private func swatch(_ number: SettingsNumber) -> Color? {
        switch number {
        case .focusMinutes: SettingsPalette.focus
        case .shortBreakMinutes: SettingsPalette.shortBreak
        case .longBreakMinutes: SettingsPalette.longBreak
        case .longBreakEvery: .clear
        case .dailyGoal: nil
        }
    }

    /// How to record, replaced by the reason when a shortcut is refused.
    @ViewBuilder
    private var shortcutHint: some View {
        if let conflict = model.shortcutConflict {
            Label(conflict.message, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(PmdrColor.warning)
                .font(SettingsFont.row)
                .transition(.opacity)
        } else {
            Text("Click a shortcut, then press the new combination. Esc cancels.")
                .foregroundStyle(SettingsPalette.secondaryText)
                .font(SettingsFont.row)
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

private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) { content }
            .padding(.horizontal, SettingsMetrics.cardInset)
            .background(SettingsPalette.card,
                        in: RoundedRectangle(cornerRadius: Radius.card, style: .continuous))
    }
}

/// A label on the left (with an optional colour key and second line), a
/// control on the right, and an optional hairline above.
private struct SettingsRow<Control: View>: View {
    let title: String
    let detail: String?
    let swatch: Color?
    let divided: Bool
    @ViewBuilder let control: Control

    init(_ title: String, detail: String? = nil, swatch: Color? = nil, divided: Bool = false,
         @ViewBuilder control: () -> Control) {
        self.title = title
        self.detail = detail
        self.swatch = swatch
        self.divided = divided
        self.control = control()
    }

    var body: some View {
        HStack {
            if let swatch {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(swatch)
                    .frame(width: SettingsMetrics.swatch, height: SettingsMetrics.swatch)
                    .padding(.trailing, 2)
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(SettingsFont.row)
                if let detail {
                    Text(detail)
                        .font(SettingsFont.caption)
                        .foregroundStyle(SettingsPalette.secondaryText)
                }
            }
            Spacer(minLength: Spacing.sm)
            control
        }
        .frame(height: detail == nil ? SettingsMetrics.rowHeight : SettingsMetrics.detailRowHeight)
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
        VStack(alignment: .leading, spacing: Spacing.md) {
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
        .padding(14)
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

    /// One width for every row, growing for the recording prompt.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ShortcutRecorderButton, context: Context) -> CGSize? {
        let size = nsView.intrinsicContentSize
        return CGSize(width: max(SettingsMetrics.recorderWidth, size.width), height: size.height)
    }

    func updateNSView(_ button: ShortcutRecorderButton, context: Context) {
        if button.shortcut != shortcut { button.setShortcut(shortcut) }
    }
}
