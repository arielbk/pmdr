import AppKit
import PmdrMenubarCore
import SwiftUI

/// Content of the quick-note capture panel: brand mark, note field and the
/// `Today · N` disclosure, with today's notes unfolding beneath.
///
/// Thin by design — reads `CapturePanelState` and calls its intents. The
/// panel shell keys this view's identity on `state.presentationID`, so every
/// summon starts with fresh focus and a collapsed history.
struct CaptureView: View {
    @Bindable var state: CapturePanelState
    var icon: NSImage?

    /// Point size of the leading brand mark. The asset's bottom two units are
    /// padding (see `BrandIcon`), so the fruit reads slightly smaller than this.
    nonisolated static let iconSize = CGSize(width: 18, height: 20.25)

    @FocusState private var isFieldFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Choreography stages, driven from `state.isHistoryExpanded`: the
    /// container opens before the rows fade in, and the rows fade out before
    /// the container closes.
    @State private var isContainerOpen = false
    @State private var isContentVisible = false

    var body: some View {
        VStack(spacing: 0) {
            inputRow
            historyContainer
        }
        .frame(width: CapturePanelLayout.width, alignment: .top)
        .background(CaptureDragArea())
        .overlay(alignment: .top) { historyMeasurement }
        .overlaySurface()
        .onAppear { isFieldFocused = true }
        .onChange(of: state.isHistoryExpanded) { _, expanded in
            choreographHistory(expanded: expanded)
        }
    }

    // MARK: Input row

    private var inputRow: some View {
        HStack(spacing: Spacing.sm + Spacing.xxs) {
            if let icon {
                Image(nsImage: icon)
                    .renderingMode(.template)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: Self.iconSize.width, height: Self.iconSize.height)
                    .foregroundStyle(.primary)
                    // Decorative identity: VoiceOver lands on the input instead.
                    .accessibilityHidden(true)
            }
            TextField("Add a pmdr note…", text: $state.text)
                .textFieldStyle(.plain)
                .font(CaptureFont.input)
                .focused($isFieldFocused)
                .onSubmit(state.submit)
            historyToggle
        }
        .padding(.horizontal, Spacing.md)
        .frame(height: CapturePanelLayout.rowHeight)
    }

    private var historyToggle: some View {
        Button(action: state.toggleHistory) {
            HStack(spacing: Spacing.xs) {
                Text(state.historyTitle)
                    .contentTransition(.numericText())
                Image(systemName: "chevron.down")
                    .imageScale(.small)
                    .rotationEffect(.degrees(state.isHistoryExpanded ? 180 : 0))
            }
            .font(CaptureFont.control)
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // ⌘/ rather than a bare key: the field has focus the whole time, so
        // any unmodified key belongs to the note being typed.
        .keyboardShortcut("/", modifiers: .command)
        .disabled(!state.isHistoryAvailable)
        .help(state.isHistoryExpanded ? "Hide today's notes (⌘/)" : "Show today's notes (⌘/)")
        .accessibilityLabel(state.historyAccessibilityLabel)
        .accessibilityValue(state.isHistoryExpanded ? "expanded" : "collapsed")
        .animation(Motion.unlessReduced(Motion.snappy, reduceMotion), value: state.isHistoryExpanded)
        .animation(Motion.snappy, value: state.historyTitle)
    }

    // MARK: History

    private var historyContainer: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(.separator)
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
        VStack(alignment: .leading, spacing: 0) {
            if let placeholder = state.historyPlaceholder {
                Text(placeholder)
                    .font(CaptureFont.placeholder)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, Spacing.md)
                    .padding(.vertical, Spacing.sm - 1)
            }
            ForEach(state.rows) { row in
                HStack(alignment: .firstTextBaseline, spacing: Spacing.sm + Spacing.xxs) {
                    Text(row.time)
                        .font(CaptureFont.noteTime)
                        .foregroundStyle(.secondary)
                        .frame(width: 58, alignment: .leading)
                    Text(row.text)
                        .font(CaptureFont.note)
                        .lineLimit(6)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, Spacing.md)
                .padding(.vertical, Spacing.sm - 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.accessibilityLabel)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
