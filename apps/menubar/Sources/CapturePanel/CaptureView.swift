import AppKit
import PmdrMenubarCore
import SwiftUI

/// Quick capture with the phase ring and a disclosure for today's notes.
/// Each summon has fresh focus and a collapsed history.
struct CaptureView: View {
    @Bindable var state: CapturePanelState
    let model: AppModel

    @State private var hoveringHistory = false
    @FocusState private var isFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Choreography stages, driven from `state.isHistoryExpanded`: the
    /// container opens before the rows fade in, and the rows fade out before
    /// the container closes.
    @State private var isContainerOpen = false
    @State private var isContentVisible = false

    init(state: CapturePanelState, model: AppModel) {
        self.state = state
        self.model = model
        _isContainerOpen = State(initialValue: state.isHistoryExpanded)
        _isContentVisible = State(initialValue: state.isHistoryExpanded)
    }

    var body: some View {
        let surface = RoundedRectangle(cornerRadius: 14, style: .continuous)
        VStack(spacing: 0) {
            inputRow
            historyContainer
        }
        .frame(width: CapturePanelLayout.width, alignment: .top)
        .background(CaptureDragArea())
        .overlay(alignment: .top) { historyMeasurement }
        .clipShape(surface)
        .background {
            ZStack {
                VisualEffectBackground(material: .popover, appearanceName: .darkAqua)
                BezelGlassTint()
            }
            .clipShape(surface)
            .allowsHitTesting(false)
            .shadow(color: .black.opacity(0.35), radius: 2, y: 1)
            .shadow(color: .black.opacity(0.52), radius: 11, y: 5)
        }
        .overlay { surface.strokeBorder(CaptureColor.border, lineWidth: 1).allowsHitTesting(false) }
        .environment(\.colorScheme, .dark)
        .onAppear { isFieldFocused = true }
        .onChange(of: state.isHistoryExpanded) { _, expanded in
            choreographHistory(expanded: expanded)
        }
    }

    // MARK: Input row

    private var inputRow: some View {
        HStack(spacing: Spacing.md) {
            CapturePhaseRing(model: model)
            TextField(
                "Note",
                text: $state.text,
                prompt: Text("Anything on your mind…").foregroundColor(CaptureColor.placeholder)
            )
            .textFieldStyle(.plain)
            .font(CaptureFont.input)
            .foregroundStyle(Bezel.ink)
            .tint(Bezel.amber)
            .focused($isFieldFocused)
            .onSubmit(state.submit)
            historyToggle
        }
        .padding(.horizontal, Spacing.lg)
        .frame(height: CapturePanelLayout.rowHeight)
    }

    private var disclosureColor: Color {
        if hoveringHistory || state.isHistoryExpanded { return CaptureColor.active }
        return state.notes?.isEmpty == true ? CaptureColor.hint : CaptureColor.placeholder
    }

    private var historyToggle: some View {
        Button(action: state.toggleHistory) {
            Text(state.historyTitle)
                .font(CaptureFont.control)
                .foregroundStyle(disclosureColor)
                .fixedSize()
                .frame(minHeight: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringHistory = $0 }
        .animation(Motion.hover, value: hoveringHistory)
        // ⌘/ rather than a bare key: the field has focus the whole time, so
        // any unmodified key belongs to the note being typed.
        .keyboardShortcut("/", modifiers: .command)
        .disabled(!state.isHistoryAvailable)
        .help(state.isHistoryExpanded ? "Hide today's notes (⌘/)" : "Show today's notes (⌘/)")
        .accessibilityLabel(state.historyAccessibilityLabel)
        .accessibilityValue(state.isHistoryExpanded ? "expanded" : "collapsed")
    }

    // MARK: History

    private var historyContainer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(CaptureColor.divider)
                .frame(height: CapturePanelLayout.dividerHeight)
            ScrollView(.vertical) {
                historyRows
            }
            .scrollDisabled(!state.isHistoryScrollable)
            .scrollIndicators(state.isHistoryScrollable ? .automatic : .hidden)
            .frame(height: state.historyHeight)
            .opacity(isContentVisible ? 1 : 0)
            .offset(y: isContentVisible || reduceMotion ? 0 : -Spacing.xs)
        }
        // The container: a top-anchored clip whose height animates. Content is
        // laid out at full size inside it, so rows never reflow mid-motion.
        .frame(
            height: isContainerOpen ? state.expandedSurfaceHeight - CapturePanelLayout.rowHeight : 0,
            alignment: .top
        )
        .clipped()
        .accessibilityHidden(!state.isHistoryExpanded)
    }

    private var historyRows: some View {
        // A shared time column grows to fit localized times such as "11:32 PM".
        Grid(alignment: .leading, horizontalSpacing: Spacing.md, verticalSpacing: 10) {
            if let placeholder = state.historyPlaceholder {
                Text(placeholder)
                    .font(CaptureFont.control)
                    .foregroundStyle(CaptureColor.placeholder)
            }
            ForEach(state.rows) { row in
                GridRow(alignment: .firstTextBaseline) {
                    Text(row.time)
                        .font(CaptureFont.control)
                        .foregroundStyle(CaptureColor.time)
                        .fixedSize()
                        .frame(minWidth: 40, alignment: .leading)
                    Text(row.text)
                        .font(CaptureFont.note)
                        .foregroundStyle(CaptureColor.note)
                        .lineLimit(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.accessibilityLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.leading, Spacing.lg + 14 + Spacing.md)
        .padding(.trailing, Spacing.lg)
        .padding(.top, Spacing.md)
        .padding(.bottom, 15)
    }

    /// Invisible copy of the rows at their natural height, so the state knows
    /// how tall the history wants to be before it opens and the window can be
    /// sized exactly instead of to the worst case.
    private var historyMeasurement: some View {
        historyRows
            .fixedSize(horizontal: false, vertical: true)
            .hidden()
            .accessibilityHidden(true)
            .allowsHitTesting(false)
            .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { height in
                state.historyContentHeight = height
            }
    }

    // MARK: Motion

    private func choreographHistory(expanded: Bool) {
        let container = Motion.unlessReduced(Motion.captureContainer, reduceMotion)
        let stagger = reduceMotion ? 0 : Motion.captureStagger
        if expanded {
            // The window has already grown (see `onWillExpandHistory`).
            withAnimation(container) { isContainerOpen = true }
            withAnimation(Motion.captureContentIn.delay(stagger)) { isContentVisible = true }
        } else {
            withAnimation(Motion.captureContentOut) { isContentVisible = false }
            withAnimation(container?.delay(stagger), completionCriteria: .logicallyComplete) {
                isContainerOpen = false
            } completion: {
                state.historyCollapseDidFinish()
            }
        }
    }
}

/// Keep per-second countdown observation local to the mark.
private struct CapturePhaseRing: View {
    let model: AppModel

    var body: some View {
        let phase = BezelPhase(model: model)
        ZStack {
            Circle().stroke(CaptureColor.track, lineWidth: 1.5)
            if !model.isIdle {
                Circle()
                    .trim(from: 0, to: 1 - model.progress)
                    .stroke(phase.accent, style: StrokeStyle(lineWidth: 1.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 11, height: 11)
        .frame(width: 14, height: 14)
        .accessibilityHidden(true)
    }
}

/// Lets empty parts of the surface drag the panel. Placed as a background, so
/// the field and the disclosure control keep their clicks; only misses fall
/// through to this view, which hands the event to the window server's drag.
/// Dragging never changes first responder, so the caret and draft survive it.
private struct CaptureDragArea: NSViewRepresentable {
    final class DragView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }

    func makeNSView(context: Context) -> DragView { DragView() }
    func updateNSView(_ nsView: DragView, context: Context) {}
}
