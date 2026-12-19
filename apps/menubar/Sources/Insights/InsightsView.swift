import PmdrMenubarCore
import SwiftUI

/// Insights window (Paper: Bezel · Windows, "Insights · v2"): a casual,
/// glanceable look at how projects trend week to week. Thin — data and
/// formatting live in `InsightsViewModel` / `WeeklyInsights`.
struct InsightsView: View {
    @Bindable var model: InsightsViewModel
    /// Each project's colour (production: `AppModel.colorID(for:)`).
    let colorFor: (String) -> ProjectColorID
    /// Snapshot tests pin a hovered week; the window passes nil.
    var hoveredWeek: Int?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let titlebarHeight: CGFloat = 52

    var body: some View {
        // The title band and the range controls stay put; only the cards
        // scroll, so nothing slides under the transparent titlebar.
        VStack(spacing: 0) {
            title
            toolbar
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 18)
            ScrollView {
                VStack(spacing: 18) {
                    WeeklyChartCard(model: model, colorFor: colorFor, initialHover: hoveredWeek)
                    if let weekly = model.weekly, !weekly.projects.isEmpty {
                        ProjectTrendsCard(projects: weekly.projects, colorFor: colorFor)
                            .transition(.opacity)
                    }
                    agentHint
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
            }
            .scrollIndicators(.automatic)
        }
        .background(WindowPalette.ground)
        .ignoresSafeArea(edges: .top)
        .frame(minWidth: 680, minHeight: 480)
        .environment(\.colorScheme, .dark)
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.weekly)
    }

    /// Centred like Paper's window title; the native title stays hidden.
    private var title: some View {
        Text("Insights")
            .font(WindowFont.heading)
            .foregroundStyle(WindowPalette.ink)
            .frame(maxWidth: .infinity)
            .frame(height: Self.titlebarHeight)
            .allowsHitTesting(false)
            .accessibilityAddTraits(.isHeader)
    }

    private var toolbar: some View {
        HStack {
            BezelSegmentedPicker(label: "Range", options: InsightsWeekRange.allCases,
                                 title: \.rawValue, selection: $model.weekRange)
                .fixedSize()
            Spacer()
            BezelSegmentedPicker(label: "Show", options: InsightsValueMode.allCases,
                                 title: \.rawValue, selection: $model.valueMode)
                .fixedSize()
        }
    }

    private var agentHint: some View {
        HStack(spacing: 6) {
            Text("Got a specific question? Ask your agent. It can read")
                .font(WindowFont.body)
                .foregroundStyle(WindowPalette.tertiaryInk)
            Text("pmdr log --json")
                .font(WindowFont.smallValue)
                .foregroundStyle(WindowPalette.secondaryInk)
                .textSelection(.enabled)
                .padding(.horizontal, 6)
                .frame(height: 16)
                .background(WindowPalette.card, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
        .padding(.top, 2)
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Focus by week

private struct WeeklyChartCard: View {
    let model: InsightsViewModel
    let colorFor: (String) -> ProjectColorID

    @State private var hovered: Int?

    init(model: InsightsViewModel, colorFor: @escaping (String) -> ProjectColorID, initialHover: Int?) {
        self.model = model
        self.colorFor = colorFor
        _hovered = State(initialValue: initialHover)
    }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Bar area height (Paper: 168 with 8 of headroom).
    private let barsHeight: CGFloat = 160
    private let headroom: CGFloat = 8

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Focus by week")
                    .font(WindowFont.heading)
                    .foregroundStyle(WindowPalette.ink)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if model.isRefreshingWeekly {
                    ProgressView().controlSize(.mini).accessibilityLabel("Refreshing")
                }
            }
            .frame(height: 17)

            if let weekly = model.weekly, model.weeklyStatusMessage == nil {
                chart(weekly)
                    .opacity(model.isRefreshingWeekly ? 0.5 : 1)
            } else {
                placeholder
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 12)
        .windowCard()
        .onChange(of: model.weekRange) { hovered = nil }
    }

    private var placeholder: some View {
        VStack(spacing: Spacing.sm) {
            if model.weeklyPhase == .loading || model.weeklyPhase == .idle {
                ProgressView().controlSize(.small)
            }
            Text(model.weeklyStatusMessage ?? "")
                .font(WindowFont.body)
                .foregroundStyle(WindowPalette.secondaryInk)
            if model.weeklyPhase == .failed {
                Button("Try Again") { model.loadWeekly() }
                    .controlSize(.small)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: headroom + barsHeight + 10 + 22)
    }

    private func gap(_ count: Int) -> CGFloat { count > 12 ? 6 : 14 }

    private func chart(_ weekly: WeeklyInsights) -> some View {
        let weeks = weekly.weeks
        let spacing = gap(weeks.count)
        let labels = model.weekAxisLabels(hovered: hovered)
        return VStack(spacing: 10) {
            GeometryReader { proxy in
                let width = proxy.size.width
                let count = CGFloat(weeks.count)
                let columnWidth = max(0, (width - spacing * (count - 1)) / count)
                ZStack(alignment: .topLeading) {
                    // One highlight and one tooltip that glide between weeks,
                    // rather than a fresh pair popping in for every column.
                    if let hovered, hovered < weeks.count {
                        highlight(columnWidth: columnWidth)
                            .offset(x: CGFloat(hovered) * (columnWidth + spacing) - 6, y: -6)
                            .transition(.opacity)
                    }
                    HStack(alignment: .bottom, spacing: spacing) {
                        ForEach(weeks) { week in
                            column(week, in: weekly)
                        }
                    }
                    .frame(height: barsHeight)
                    if let hovered, hovered < weeks.count, weeks[hovered].totalMs > 0 {
                        let minX = CGFloat(hovered) * (columnWidth + spacing)
                        tooltip(for: weeks[hovered], column: minX ... minX + columnWidth, width: width)
                    }
                }
                // The highlight bleeds 6pt past the bars; keep it from
                // growing the stack (and stretching the columns with it).
                .frame(width: width, height: barsHeight, alignment: .topLeading)
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    let next: Int?
                    switch phase {
                    case .active(let location):
                        let pitch = columnWidth + spacing
                        next = pitch > 0 ? min(weeks.count - 1, max(0, Int(location.x / pitch))) : nil
                    case .ended:
                        next = nil
                    }
                    guard next != hovered else { return }
                    // Entering or leaving the chart fades; moving between
                    // weeks glides (no movement under Reduce Motion).
                    let moving = hovered != nil && next != nil
                    withAnimation(moving ? Motion.unlessReduced(Motion.snappy, reduceMotion) : Motion.hover) {
                        hovered = next
                    }
                }
            }
            .frame(height: barsHeight)
            .padding(.top, headroom)

            HStack(spacing: spacing) {
                ForEach(Array(weeks.enumerated()), id: \.element.id) { index, _ in
                    Color.clear
                        .frame(height: 14)
                        .overlay {
                            if index < labels.count, let label = labels[index] {
                                Text(label.text)
                                    .font(WindowFont.caption)
                                    .foregroundStyle(label.isEmphasized ? WindowPalette.ink : WindowPalette.tertiaryInk)
                                    .fixedSize()
                            }
                        }
                }
            }
            .padding(.top, 7)
            .overlay(alignment: .top) { WindowPalette.hairline.frame(height: 1) }
            .accessibilityHidden(true)
        }
        .animation(Motion.unlessReduced(Motion.smooth, reduceMotion), value: model.valueMode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Focus by week")
    }

    /// Paper: 3pt corners with a 6pt outline of the same fill around the column.
    private func highlight(columnWidth: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(WindowPalette.hoveredWeek)
            .frame(width: columnWidth + 12, height: barsHeight + 12)
            .allowsHitTesting(false)
    }

    private func column(_ week: InsightsWeek, in weekly: WeeklyInsights) -> some View {
        let heights = segmentHeights(week, in: weekly)
        return VStack(spacing: 2) {
            Spacer(minLength: 0)
            ForEach(Array(zip(week.projects, heights)), id: \.0.project) { project, height in
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(colorFor(project.project).color)
                    .frame(height: height)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(week.isCurrent ? 0.6 : 1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(week))
    }

    /// Hours: the busiest week fills the bar area. Share: every week does.
    /// Segments keep 2pt gaps and never shrink below 2pt.
    private func segmentHeights(_ week: InsightsWeek, in weekly: WeeklyInsights) -> [CGFloat] {
        guard week.totalMs > 0, weekly.maxWeekMs > 0 else { return week.projects.map { _ in 0 } }
        let total = model.valueMode == .share
            ? barsHeight
            : barsHeight * CGFloat(week.totalMs) / CGFloat(weekly.maxWeekMs)
        let gaps = CGFloat(max(0, week.projects.count - 1)) * 2
        let available = max(0, total - gaps)
        return week.projects.map { max(2, available * CGFloat($0.share)) }
    }

    /// Beside the hovered column: to its left when there's room (as in Paper),
    /// otherwise to its right.
    private func tooltip(for week: InsightsWeek, column: ClosedRange<CGFloat>, width: CGFloat) -> some View {
        let tooltipWidth: CGFloat = 168
        let inset: CGFloat = 9 // the hover highlight's 6pt bleed plus air
        let leftX = column.lowerBound - inset - tooltipWidth
        let x = leftX >= 0 ? leftX : min(column.upperBound + inset, width - tooltipWidth)
        return WeekTooltip(title: model.weekTitle(week), week: week, colorFor: colorFor)
            .frame(width: tooltipWidth)
            .offset(x: x, y: 1)
            .allowsHitTesting(false)
            .transition(.asymmetric(
                insertion: reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.97, anchor: .top)),
                removal: .opacity
            ))
    }

    private func accessibilityLabel(_ week: InsightsWeek) -> String {
        let shares = week.projectsByShare
            .map { "\($0.project) \(InsightsViewModel.percent($0.share))" }
            .joined(separator: ", ")
        let title = week.isCurrent ? "This week" : model.weekTitle(week)
        return week.totalMs == 0 ? "\(title), no focus" : "\(title), \(InsightsViewModel.hours(week.totalHours)), \(shares)"
    }
}

private struct WeekTooltip: View {
    let title: String
    let week: InsightsWeek
    let colorFor: (String) -> ProjectColorID

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title)
                    .font(.system(size: 12, weight: .semibold))
                Spacer(minLength: Spacing.sm)
                Text(InsightsViewModel.hours(week.totalHours))
                    .font(WindowFont.value)
            }
            .foregroundStyle(WindowPalette.ink)
            ForEach(week.projectsByShare, id: \.project) { project in
                HStack(spacing: 7) {
                    ProjectDot(color: colorFor(project.project), size: 7)
                    Text(project.project)
                        .font(WindowFont.body)
                        .foregroundStyle(WindowPalette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                    Spacer(minLength: Spacing.xs)
                    Text(InsightsViewModel.percent(project.share))
                        .font(WindowFont.smallValue)
                        .foregroundStyle(WindowPalette.ink)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(WindowPalette.tooltip, in: RoundedRectangle(cornerRadius: WindowRadius.tooltip, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: WindowRadius.tooltip, style: .continuous)
                .strokeBorder(WindowPalette.tooltipBorder, lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.4), radius: 12, y: 8)
    }
}

// MARK: - Project rows

private struct ProjectTrendsCard: View {
    let projects: [InsightsProjectTrend]
    let colorFor: (String) -> ProjectColorID

    private enum Column {
        static let sparkline: CGFloat = 132
        static let lastWeek: CGFloat = 64
        static let change: CGFloat = 96
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Text("Project").frame(maxWidth: .infinity, alignment: .leading)
                Text("\(InsightsProjectTrend.sparklineWeekCount) weeks")
                    .frame(width: Column.sparkline, alignment: .leading)
                Text("Last week").frame(width: Column.lastWeek, alignment: .trailing)
                Text("vs week before").frame(width: Column.change, alignment: .trailing)
            }
            .font(WindowFont.caption)
            .foregroundStyle(WindowPalette.tertiaryInk)
            .frame(height: 34)
            .accessibilityHidden(true)

            ForEach(projects) { row($0, peak: sparklinePeak) }
        }
        .padding(.horizontal, 16)
        .windowCard()
    }

    /// One scale for every row, so sparklines compare across projects.
    private var sparklinePeak: Double {
        projects.flatMap(\.sparkline).max() ?? 0
    }

    private func row(_ trend: InsightsProjectTrend, peak: Double) -> some View {
        let color = colorFor(trend.project)
        let change = trend.changeHours
        return HStack(spacing: 14) {
            HStack(spacing: 10) {
                ProjectDot(color: color, size: 10)
                Text(trend.project)
                    .font(WindowFont.row)
                    .foregroundStyle(WindowPalette.ink)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Sparkline(values: trend.sparkline, peak: peak, color: color.color)
                .frame(width: Column.sparkline, height: 22)
            Text(InsightsViewModel.hours(trend.lastWeekHours))
                .font(WindowFont.value)
                .foregroundStyle(WindowPalette.ink)
                .frame(width: Column.lastWeek, alignment: .trailing)
            Text(InsightsViewModel.hoursChange(change))
                .font(WindowFont.body)
                .foregroundStyle((change * 10).rounded() > 0 ? WindowPalette.ink : WindowPalette.tertiaryInk)
                .frame(width: Column.change, alignment: .trailing)
        }
        .frame(height: 44)
        .overlay(alignment: .top) { WindowPalette.hairline.frame(height: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(trend.project)
        .accessibilityValue(
            "Last week \(InsightsViewModel.hours(trend.lastWeekHours)), \(InsightsViewModel.hoursChange(change)) versus the week before"
        )
    }
}

/// Twelve weekly bars on a scale shared by all rows (`peak` fills the
/// height); the current (incomplete) week is faded.
private struct Sparkline: View {
    let values: [Double]
    let peak: Double
    let color: Color

    var body: some View {
        GeometryReader { proxy in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(color)
                        .frame(height: peak > 0 && value > 0 ? max(2, proxy.size.height * value / peak) : 0)
                        .frame(maxWidth: .infinity)
                        .opacity(index == values.count - 1 ? 0.6 : 1)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityHidden(true)
    }
}
