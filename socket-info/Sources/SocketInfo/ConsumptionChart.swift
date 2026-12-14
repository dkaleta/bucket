import Charts
import SwiftUI

enum EnergyText {
    static func amount(_ wh: Double) -> String {
        let small = abs(wh) < 1000
        let value = small ? wh : wh / 1000
        return value.formatted(.number.precision(.significantDigits(1...3))) + (small ? " Wh" : " kWh")
    }

    static func duration(_ seconds: Double) -> String {
        Duration.seconds(seconds.rounded()).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))
    }
}

#if os(macOS)
struct ConsumptionChart: View {
    let buckets: [EnergyBucket]
    let price: ElectricityPrice?
    let range: ChartRange
    @Binding var selected: Date?
    @State private var hovered: Date?

    private var inspected: EnergyBucket? {
        guard let date = selected ?? hovered else { return nil }
        return bucket(at: date)
    }
    private func bucket(at date: Date) -> EnergyBucket? {
        buckets.first { $0.interval.start <= date && date < $0.interval.end }
    }

    private var tick: Double {
        let peak = buckets.compactMap(\.wh).max() ?? 0
        guard peak > 0 else { return 0.25 }
        let rough = peak / 4
        let magnitude = pow(10.0, floor(log10(rough)))
        let step = [1.0, 2, 2.5, 5, 10].first { $0 * magnitude >= rough } ?? 10
        return step * magnitude
    }

    var body: some View {
        if let first = buckets.first, let last = buckets.last, buckets.contains(where: { $0.wh != nil }) {
            let upper = tick * max(2, ceil((buckets.compactMap(\.wh).max() ?? 0) / tick))
            let zero = buckets.contains { $0.wh == 0 }
            let missing = buckets.contains { $0.wh == nil }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(inspected.map { label($0.interval) } ?? (range.hourly ? "Hourly consumption" : "Daily consumption"))
                            .font(.subheadline).foregroundStyle(.secondary)
                        let total = buckets.compactMap(\.wh).reduce(0, +)
                        let amount = inspected.map(\.wh) ?? total
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Text(amount.map(EnergyText.amount) ?? "No data").font(.title2.weight(.semibold))
                            if let amount, let price {
                                Text(price.estimate(forWh: amount)).foregroundStyle(.secondary)
                            }
                        }.monospacedDigit()
                    }
                    Spacer()
                    if selected != nil { Button("Clear selection", systemImage: "xmark.circle") { selected = nil; hovered = nil }.labelStyle(.iconOnly) }
                }
                Chart {
                    ForEach(buckets) { item in
                        let start = item.interval.start
                        let end = item.interval.end
                        let inset = item.interval.duration * 0.12
                        let center = start.addingTimeInterval(item.interval.duration / 2)
                        let highlighted = inspected?.id == item.id
                        if highlighted || item.wh == nil {
                            RectangleMark(xStart: .value("Start", start), xEnd: .value("End", end), yStart: .value("Base", 0), yEnd: .value("Scale", upper))
                                .foregroundStyle(highlighted ? Color.accentColor.opacity(0.13) : Color.secondary.opacity(0.10))
                                .accessibilityHidden(true)
                        }
                        if let wh = item.wh {
                            if wh == 0 {
                                PointMark(x: .value("Period", center), y: .value("Wh", 0))
                                    .symbolSize(24).foregroundStyle(.teal)
                                    .accessibilityLabel(label(item.interval)).accessibilityValue(valueLabel(wh))
                            } else {
                                RectangleMark(xStart: .value("Start", start.addingTimeInterval(inset)),
                                              xEnd: .value("End", end.addingTimeInterval(-inset)),
                                              yStart: .value("Base", 0), yEnd: .value("Wh", wh))
                                    .foregroundStyle(highlighted ? Color.accentColor : Color.teal).cornerRadius(2)
                                    .accessibilityLabel(label(item.interval)).accessibilityValue(valueLabel(wh))
                            }
                        }
                    }
                }
                .chartXScale(domain: first.interval.start...last.interval.end, range: .plotDimension(padding: 6))
                .chartYScale(domain: 0...upper, range: .plotDimension(padding: 4))
                .chartYAxis {
                    AxisMarks(position: .leading, values: .stride(by: tick)) {
                        AxisGridLine(stroke: StrokeStyle(lineWidth: 0.6))
                        AxisValueLabel()
                    }
                }
                .chartXAxis {
                    AxisMarks(values: Array(buckets.enumerated().compactMap { index, bucket in
                        index.isMultiple(of: max(1, Int(ceil(Double(buckets.count) / 6)))) ? bucket.id : nil
                    })) { value in
                        if let date = value.as(Date.self) {
                            AxisValueLabel(anchor: .topLeading, collisionResolution: .greedy) {
                                Text(range.hourly ? date.formatted(.dateTime.hour()) : date.formatted(.dateTime.month(.abbreviated).day()))
                                    .fixedSize()
                            }
                        }
                    }
                }
                .chartOverlay { proxy in
                    GeometryReader { geo in
                        if let frame = proxy.plotFrame {
                            let plot = geo[frame]
                            Rectangle().fill(.clear).contentShape(Rectangle())
                                .onContinuousHover { phase in
                                    if case .active(let point) = phase, plot.contains(point) {
                                        hovered = proxy.value(atX: point.x - plot.minX, as: Date.self)
                                    } else { hovered = nil }
                                }
                                .onTapGesture { point in
                                    guard plot.contains(point), let date = proxy.value(atX: point.x - plot.minX, as: Date.self) else { return }
                                    let id = bucket(at: date)?.id
                                    selected = id == selected ? nil : id
                                }
                        }
                    }
                }
                .frame(height: 200)
                .focusable()
                .onKeyPress(.leftArrow) { stepSelection(-1); return .handled }
                .onKeyPress(.rightArrow) { stepSelection(1); return .handled }
                .onKeyPress(.escape) { selected = nil; hovered = nil; return .handled }
                .accessibilityLabel(range.hourly ? "Hourly energy consumption" : "Daily energy consumption")
                .accessibilityHint("Use the arrow keys to inspect intervals.")
                .help("Hover to inspect an interval. Click to keep its measurements open.")
                HStack(spacing: 16) {
                    Label("Energy (Wh)", systemImage: "square.fill").foregroundStyle(.teal)
                    if zero { Label("Measured zero", systemImage: "circle.fill") }
                    if missing { Label("No data", systemImage: "square.dashed") }
                    Spacer()
                    if let inspected { Text(EnergyText.duration(inspected.covered) + " covered") }
                }.font(.caption).foregroundStyle(.secondary)
            }
            .onChange(of: range) { hovered = nil }
        } else {
            ContentUnavailableView("No energy estimate for this period", systemImage: "chart.bar",
                                   description: Text("There are no consecutive power samples close enough to estimate consumption."))
                .frame(minHeight: 180)
        }
    }

    private func stepSelection(_ direction: Int) {
        guard !buckets.isEmpty else { return }
        let current = inspected.flatMap { item in buckets.firstIndex { $0.id == item.id } }
        let next = current.map { min(max(0, $0 + direction), buckets.count - 1) } ?? (direction > 0 ? 0 : buckets.count - 1)
        selected = buckets[next].id
    }

    private func valueLabel(_ wh: Double) -> String {
        [EnergyText.amount(wh), price?.estimate(forWh: wh)].compactMap { $0 }.joined(separator: ", ")
    }

    private func label(_ interval: DateInterval) -> String {
        if range.hourly {
            return interval.start.formatted(.dateTime.month(.abbreviated).day()) + " · " +
                interval.start.formatted(date: .omitted, time: .shortened) + "–" +
                interval.end.formatted(date: .omitted, time: .shortened)
        }
        return interval.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day())
    }
}

#endif
