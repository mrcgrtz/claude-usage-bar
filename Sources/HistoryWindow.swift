import AppKit
import Charts
import SwiftUI

// MARK: - History window

@MainActor
enum HistoryWindow {
    static func make(store: HistoryStore) -> NSWindow {
        let controller = NSHostingController(rootView: HistoryView(store: store))
        controller.sizingOptions = .preferredContentSize
        let window = NSWindow(contentViewController: controller)
        window.title = String(localized: "Usage History")
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        return window
    }
}

/// One small chart for each limit, so that the lines of different limits never cross.
struct HistoryView: View {
    enum Range: Int, CaseIterable, Identifiable {
        case day = 1, week = 7, month = 30

        var id: Self { self }

        /// The 24 hours show each sample. The longer ranges show the highest value of each hour or 4 hours,
        /// because their samples are too close together for a smooth line.
        var bucket: TimeInterval? {
            switch self {
            case .day: nil
            case .week: 60 * 60
            case .month: 4 * 60 * 60
            }
        }

        var name: String {
            switch self {
            case .day: String(localized: "24 Hours")
            case .week: String(localized: "7 Days")
            case .month: String(localized: "30 Days")
            }
        }
    }

    @ObservedObject var store: HistoryStore
    @State private var range = Range.week

    var body: some View {
        let start = Date().addingTimeInterval(-Double(range.rawValue) * 24 * 60 * 60)
        let charts = Rule.Limit.allCases
            .map { (limit: $0, points: store.points($0, since: start, bucket: range.bucket)) }
            .filter { !$0.points.isEmpty }
        VStack(alignment: .leading, spacing: 20) {
            Picker("Range", selection: $range) {
                ForEach(Range.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .frame(maxWidth: .infinity)

            if charts.isEmpty {
                ContentUnavailableView(
                    "No History Yet", systemImage: "chart.xyaxis.line",
                    description: Text("The app saves the usage at each update, for 30 days.")
                )
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                ForEach(charts, id: \.limit) { chart in
                    LimitChart(name: chart.limit.name, points: chart.points, start: start)
                }
                Text("The app saves the usage only while it runs, so the history can have gaps.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 560)
    }
}

/// The used percentage of one limit over time, with a crosshair and the value under the pointer.
private struct LimitChart: View {
    let name: String
    let points: [HistoryStore.Point]
    let start: Date
    @State private var selection: Date?
    @AppStorage(MenuBar.colorsKey) private var colors = true

    /// The point nearest to the pointer.
    private var selected: HistoryStore.Point? {
        guard let selection else { return nil }
        return points.min { abs($0.date.timeIntervalSince(selection)) < abs($1.date.timeIntervalSince(selection)) }
    }

    /// With Color Values by Usage on, the line turns orange and red at the same values as the menu bar.
    /// Swift Charts stretches a gradient over the height of each segment, so the gradient of a segment
    /// starts and ends at the values 0 and 100, and its colors change at the same height in each segment.
    private func lineStyle(segment: Int) -> AnyShapeStyle {
        let percents = points.filter { $0.segment == segment }.map(\.percent)
        guard colors, let low = percents.min(), let high = percents.max(),
              let ends = UsageGradient.ends(low: low, high: high)
        else { return AnyShapeStyle(color(percents.first ?? 0)) }
        return AnyShapeStyle(LinearGradient(stops: UsageGradient.stops, startPoint: ends.start, endPoint: ends.end))
    }

    private func color(_ percent: Double) -> Color {
        colors ? UsageGradient.color(MenuBar.Severity(percentUsed: percent)) : .accentColor
    }

    /// A segment with one point has no line, so it shows as a dot.
    private var singlePoints: [HistoryStore.Point] {
        Dictionary(grouping: points, by: \.segment).values.filter { $0.count == 1 }.flatMap { $0 }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(name).font(.headline)
                Spacer()
                if let last = points.last {
                    Text("Now \(last.percent.percentText)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            Chart {
                ForEach(points) { point in
                    LineMark(
                        x: .value("Time", point.date),
                        y: .value("Used", point.percent),
                        series: .value("Segment", point.segment)
                    )
                    // Monotone curves are smooth, but never go above or below the values themselves.
                    .interpolationMethod(.monotone)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .foregroundStyle(lineStyle(segment: point.segment))
                }
                ForEach(singlePoints) { point in
                    PointMark(x: .value("Time", point.date), y: .value("Used", point.percent))
                        .symbolSize(30)
                        .foregroundStyle(color(point.percent))
                }
                if let selected {
                    RuleMark(x: .value("Time", selected.date))
                        .lineStyle(StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color.secondary.opacity(0.6))
                    PointMark(x: .value("Time", selected.date), y: .value("Used", selected.percent))
                        .symbolSize(70)
                        .foregroundStyle(color(selected.percent))
                        .annotation(
                            position: .top, spacing: 4,
                            overflowResolution: .init(x: .fit(to: .chart), y: .disabled)
                        ) {
                            Tooltip(point: selected)
                        }
                }
            }
            .chartXScale(domain: start...Date())
            .chartYScale(domain: 0...100)
            .chartYAxis {
                AxisMarks(position: .leading, values: [0, 50, 100]) { value in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color(nsColor: .separatorColor))
                    AxisValueLabel { Text((value.as(Double.self) ?? 0).percentText) }
                }
            }
            .chartXAxis {
                AxisMarks { _ in
                    // Solid, thin and in the separator color, so that the grid stays behind the line.
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1))
                        .foregroundStyle(Color(nsColor: .separatorColor))
                    AxisValueLabel()
                }
            }
            .chartXSelection(value: $selection)
            .frame(height: 110)
            .accessibilityLabel(name)
            .accessibilityChartDescriptor(HistoryChartDescriptor(name: name, points: points, start: start))
        }
    }
}

/// The colors of a line in the charts, from the accent color to orange and red.
enum UsageGradient {
    /// The color changes in the percentage point below each threshold, so that it reaches orange at 80 % and
    /// red at 95 %. Blue and orange are almost opposite colors, so a longer blend shows gray in the middle.
    static let blend: Double = 1

    static let stops: [Gradient.Stop] = [
        .init(color: .accentColor, location: (MenuBar.Severity.highPercent - blend) / 100),
        .init(color: color(.high), location: MenuBar.Severity.highPercent / 100),
        .init(color: color(.high), location: (MenuBar.Severity.criticalPercent - blend) / 100),
        .init(color: color(.critical), location: MenuBar.Severity.criticalPercent / 100)
    ]

    /// The same colors as the values in the menu bar.
    static func color(_ severity: MenuBar.Severity) -> Color {
        switch severity {
        case .normal: .accentColor
        case .high: .orange
        case .critical: .red
        }
    }

    /// Where the values 0 and 100 are, in the unit space of a segment that goes from `low` to `high`.
    /// The y axis of the unit space points down. A flat segment has no height, so it has no gradient.
    static func ends(low: Double, high: Double) -> (start: UnitPoint, end: UnitPoint)? {
        guard high > low else { return nil }
        return (UnitPoint(x: 0.5, y: high / (high - low)), UnitPoint(x: 0.5, y: (high - 100) / (high - low)))
    }
}

private struct Tooltip: View {
    let point: HistoryStore.Point

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(point.percent.percentText).font(.callout.bold()).monospacedDigit()
            Text(point.date.formatted(.dateTime.weekday(.abbreviated).hour().minute()))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// Lets VoiceOver describe a chart and play it as an audio graph.
private struct HistoryChartDescriptor: AXChartDescriptorRepresentable {
    let name: String
    let points: [HistoryStore.Point]
    let start: Date

    func makeChartDescriptor() -> AXChartDescriptor {
        let percents = points.map(\.percent)
        let summary = String(localized: """
            From \((percents.min() ?? 0).percentText) to \((percents.max() ?? 0).percentText) used, \
            now \((percents.last ?? 0).percentText).
            """)
        let time = AXNumericDataAxisDescriptor(
            title: String(localized: "Time"),
            range: start.timeIntervalSince1970...Date().timeIntervalSince1970,
            gridlinePositions: []
        ) { Date(timeIntervalSince1970: $0).formatted(.dateTime.weekday(.abbreviated).hour().minute()) }
        let used = AXNumericDataAxisDescriptor(
            title: String(localized: "Used"), range: 0...100, gridlinePositions: [0, 50, 100]
        ) { $0.percentText }
        let series = AXDataSeriesDescriptor(
            name: name, isContinuous: true,
            dataPoints: points.map { AXDataPoint(x: $0.date.timeIntervalSince1970, y: $0.percent) }
        )
        return AXChartDescriptor(
            title: name, summary: summary, xAxis: time, yAxis: used, additionalAxes: [], series: [series]
        )
    }
}
