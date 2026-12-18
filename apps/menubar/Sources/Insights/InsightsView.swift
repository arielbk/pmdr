import Charts
import PmdrMenubarCore
import SwiftUI

/// Insights window content: range presets, summary cards, stacked daily bars
/// and the project mix donut. Thin — all state and formatting live in
/// `InsightsViewModel`.
struct InsightsView: View {
    @Bindable var model: InsightsViewModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xl) {
            rangeBar
            summaryCards
            DailyFocusSection(model: model)
            ProjectMixSection(model: model)
        }
        .padding(Spacing.xl)
        .frame(minWidth: 720, minHeight: 620, alignment: .top)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.preset)
    }

    // MARK: Range

    private var rangeBar: some View {
        HStack(spacing: Spacing.lg) {
            Picker("Range", selection: $model.preset) {
                ForEach(InsightsViewModel.RangePreset.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()

            if model.preset == .custom {
                HStack(spacing: Spacing.sm) {
                    DatePicker("From", selection: $model.customFrom, displayedComponents: .date)
                    DatePicker("to", selection: $model.customTo, displayedComponents: .date)
                }
                .datePickerStyle(.field)
                .transition(.reveal(reduceMotion: reduceMotion))
            }

            Spacer()

            if model.isRefreshing {
                ProgressView()
                    .controlSize(.small)
                    .transition(.opacity)
                    .accessibilityLabel("Refreshing")
            }
        }
        .animation(Motion.hover, value: model.isRefreshing)
    }

    // MARK: Summary

    private var summaryCards: some View {
        HStack(spacing: Spacing.md) {
            ForEach(Array(zip(model.summaryValues, InsightsViewModel.summaryCaptions)), id: \.1) { value, caption in
                VStack(alignment: .leading, spacing: Spacing.xxs) {
                    Text(value)
                        .font(InsightsFont.summaryValue)
                        .contentTransition(.numericText())
                    Text(caption)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .windowCard(padding: Spacing.md)
                .accessibilityElement(children: .combine)
            }
        }
        // Values change on range/filter changes only (discontinuous), so a
        // numeric roll is feedback, not noise.
        .animation(Motion.unlessReduced(Motion.snappy, reduceMotion), value: model.summaryValues)
    }
}

/// Type styles specific to Insights.
enum InsightsFont {
    static let summaryValue = Font.system(size: 22, weight: .semibold, design: .rounded).monospacedDigit()
    static let donutTotal = Font.system(size: 18, weight: .semibold, design: .rounded).monospacedDigit()
}

// MARK: - Daily focus

private struct DailyFocusSection: View {
    @Bindable var model: InsightsViewModel
    @State private var hoveredDate: Date?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Daily focus").font(.headline)
                Spacer()
                Picker("Project", selection: $model.selectedProject) {
                    Text("All projects").tag(String?.none)
                    if !model.projectOrder.isEmpty { Divider() }
                    ForEach(model.projectOrder, id: \.self) { project in
                        Label {
                            Text(project)
                        } icon: {
                            Image(systemName: "circle.fill")
                                .foregroundStyle(ProjectPalette.color(at: model.colorIndex(for: project)))
                        }
                        .tag(String?.some(project))
                    }
                }
                .labelsHidden()
                .fixedSize()
                .disabled(model.projectOrder.isEmpty)
            }

            ZStack {
                if let message = model.statusMessage {
                    StatusPlaceholder(
                        message: message,
                        isLoading: model.phase == .loading || model.phase == .idle,
                        retry: model.canRetry ? { model.load() } : nil
                    )
                    .transition(.opacity)
                } else {
                    chart
                        .opacity(model.isRefreshing ? 0.5 : 1)
                        .transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 190)
            .windowCard(padding: Spacing.md)
            .animation(Motion.hover, value: model.statusMessage)
            .animation(Motion.hover, value: model.isRefreshing)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(model.barSegments) { segment in
                BarMark(
                    x: .value("Day", segment.day, unit: .day),
                    y: .value("Minutes", segment.minutes)
                )
                .foregroundStyle(ProjectPalette.color(at: segment.colorIndex))
                .cornerRadius(2)
                .opacity(hoveredDetail == nil || hoveredDetail?.day == segment.day ? 1 : 0.45)
            }
            if let detail = hoveredDetail {
                RuleMark(x: .value("Day", detail.day, unit: .day))
                    .foregroundStyle(Color.primary.opacity(0.12))
                    .zIndex(-1)
                    .annotation(
                        position: .top,
                        overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                    ) {
                        DayDetailCallout(detail: detail)
                    }
            }
        }
        .chartXScale(domain: model.dayDomain ?? Date.now...Date.now)
        .chartXSelection(value: $hoveredDate)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 7)) { _ in
                AxisGridLine().foregroundStyle(Color.clear)
                AxisValueLabel(format: .dateTime.month(.abbreviated).day(), centered: true)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let minutes = value.as(Double.self) {
                        Text(InsightsViewModel.duration(Int(minutes * 60_000)))
                    }
                }
            }
        }
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.barSegments)
        .accessibilityLabel("Daily focus")
        .accessibilityValue(model.dailyChartAccessibilityValue)
    }

    private var hoveredDetail: InsightsViewModel.DayDetail? {
        hoveredDate.flatMap(model.dayDetail(at:))
    }
}

private struct DayDetailCallout: View {
    let detail: InsightsViewModel.DayDetail

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xxs) {
            Text(detail.title).font(.caption).foregroundStyle(.secondary)
            Text(detail.total).font(.callout.weight(.semibold).monospacedDigit())
            Text(detail.sessions).font(.caption).foregroundStyle(.secondary)
        }
        .padding(.horizontal, Spacing.sm)
        .padding(.vertical, Spacing.xs)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
    }
}

private struct StatusPlaceholder: View {
    let message: String
    let isLoading: Bool
    let retry: (() -> Void)?

    var body: some View {
        VStack(spacing: Spacing.sm) {
            if isLoading {
                ProgressView().controlSize(.small)
            }
            Text(message).foregroundStyle(.secondary)
            if let retry {
                Button("Try Again", action: retry)
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Project mix

private struct ProjectMixSection: View {
    let model: InsightsViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.sm) {
            HStack {
                Text("Project mix").font(.headline)
                Spacer()
                Text("All projects in selected range")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack(spacing: 28) {
                donut
                    .frame(width: 150, height: 150)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Project mix")
                    .accessibilityValue(model.projectMixAccessibilityValue)
                allocationList
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .windowCard(padding: 18)
        }
    }

    private var projects: [InsightsProjectSummary] { model.allProjectsReport?.projects ?? [] }

    private var donut: some View {
        ZStack {
            if model.hasProjectMix {
                Chart(projects, id: \.project) { project in
                    SectorMark(
                        angle: .value("Share", project.share),
                        innerRadius: .ratio(0.64),
                        angularInset: 1.5
                    )
                    .cornerRadius(3)
                    .foregroundStyle(ProjectPalette.color(at: model.colorIndex(for: project.project)))
                    .opacity(isDimmed(project.project) ? 0.3 : 1)
                }
                .chartLegend(.hidden)
            } else {
                Circle()
                    .strokeBorder(PmdrColor.track, lineWidth: 150 * 0.18)
            }
            VStack(spacing: Spacing.xxs) {
                Text(model.projectMixTotal)
                    .font(InsightsFont.donutTotal)
                    .contentTransition(.numericText())
                Text("total focus").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Echo the Daily focus filter in the donut without recoloring it.
    private func isDimmed(_ project: String) -> Bool {
        guard let selected = model.selectedProject else { return false }
        return selected != project
    }

    @ViewBuilder
    private var allocationList: some View {
        if projects.isEmpty {
            Text(model.phase == .failed ? "—" : "No projects in this range")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                VStack(spacing: 9) {
                    ForEach(projects, id: \.project) { project in
                        HStack(spacing: 9) {
                            Circle()
                                .fill(ProjectPalette.color(at: model.colorIndex(for: project.project)))
                                .frame(width: 10, height: 10)
                            Text(project.project)
                                .fontWeight(.medium)
                                .lineLimit(1)
                                .truncationMode(.tail)
                            Spacer()
                            Text(InsightsViewModel.duration(project.totalMs))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 70, alignment: .trailing)
                            Text(InsightsViewModel.percent(project.share))
                                .font(.system(size: 12, weight: .semibold).monospacedDigit())
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }
                        .opacity(isDimmed(project.project) ? 0.45 : 1)
                        .accessibilityElement(children: .combine)
                    }
                }
                .padding(.vertical, Spacing.xs)
            }
            .scrollIndicators(.automatic)
        }
    }
}
