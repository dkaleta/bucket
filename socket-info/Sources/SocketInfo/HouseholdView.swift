#if os(macOS)
import Charts
import SwiftUI

struct HouseholdView: View {
    let portal: TinetzPortal
    let model: DashboardViewModel
    let price: ElectricityPrice?
    let openSocket: () -> Void
    let settings: () -> Void

    @State private var range = HomeRange.week
    @State private var anchor: Date?
    @State private var selection: Date?
    @State private var focusSocket = false
    private let homeColor = Color.indigo
    private let plugColor = Color.teal
    private var latest: Date {
        portal.archive?.days.keys.max() ?? Vienna.add(.day, -1, to: .now)
    }
    private var date: Date { anchor ?? latest }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if let archive = portal.archive {
                    header(archive)
                    if let error = portal.error { warning(error) }
                    let report = HomeReport(archive: archive, rows: model.rows, range: range, date: date)
                    if let home = report.total.home {
                        breakdown(report.total, home: home)
                        history(report)
                    } else {
                        ContentUnavailableView {
                            Label("No meter readings", systemImage: "calendar.badge.clock")
                        } description: {
                            Text("TINETZ typically publishes readings the next day.")
                        } actions: {
                            Button("Show latest readings") { anchor = nil; range = .week }
                        }.frame(minHeight: 230)
                    }
                } else {
                    invitation
                    if let error = portal.error { warning(error) }
                }
                socketRow
                if portal.archive == nil && !model.rows.isEmpty {
                    GroupBox {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Eve socket · last 7 days").font(.headline)
                            ConsumptionChart(buckets: model.buckets[.week] ?? [], price: price, range: .week, selected: $selection)
                        }.padding(12)
                    }
                }
            }.padding(24)
        }
        .onChange(of: range) { selection = nil }
        .onChange(of: date) { selection = nil }
        .onChange(of: portal.archive?.link) { selection = nil; anchor = nil; range = .week }
    }

    private var invitation: some View {
        HStack(spacing: 22) {
            ZStack {
                Circle().fill(homeColor.opacity(0.12)).frame(width: 84, height: 84)
                Image(systemName: "house.fill").font(.system(size: 40)).foregroundStyle(homeColor)
                Image(systemName: "powerplug.fill").font(.title3).foregroundStyle(.white)
                    .padding(7).background(plugColor, in: Circle()).offset(x: 28, y: 27)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 9) {
                Text("See your socket’s share of home energy use").font(.title2.bold())
                Text("Connect your TINETZ meter to compare electricity use and cost. The whole-home total already includes your Eve socket.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button("Connect TINETZ") { portal.connect() }.buttonStyle(.borderedProminent).tint(homeColor)
                    Text("Updated daily").font(.caption).foregroundStyle(.secondary)
                }.padding(.top, 4)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }.padding(22).background(homeColor.opacity(0.07), in: .rect(cornerRadius: 16))
    }

    private var socketRow: some View {
        Button(action: openSocket) {
            HStack(spacing: 14) {
                Image(systemName: "powerplug.fill").font(.title2).foregroundStyle(plugColor)
                    .frame(width: 42, height: 42).background(plugColor.opacity(0.13), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Eve socket").font(.headline)
                    Text(model.routeIssue?.title ?? model.live.lastReport.map { "Last report " + $0.formatted(date: .omitted, time: .standard) }
                         ?? (model.paired ? "Waiting for a live reading" : "View history and pairing options"))
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.routeIssue == nil, let power = model.live.value(.power) {
                    Text(power.formatted(.number.precision(.fractionLength(0...2))) + " W")
                        .font(.title2.weight(.medium)).monospacedDigit()
                }
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }.padding(14).background(.quaternary.opacity(0.55), in: .rect(cornerRadius: 13))
        }.buttonStyle(.plain).help("Open the socket dashboard")
    }

    private func warning(_ text: String) -> some View {
        HStack {
            Label(text, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            Spacer()
            Button("TINETZ login") { portal.connect() }.disabled(portal.busy)
        }
    }

    private func header(_ archive: HouseholdArchive) -> some View {
        VStack(spacing: 14) {
            HStack {
                Label("Whole home", systemImage: "house.fill").font(.title.bold())
                Spacer()
                if portal.busy { ProgressView().controlSize(.small) }
                Button(portal.busy ? portal.status : "TINETZ through " + Vienna.label(latest, .dateTime.day().month().year()), action: settings)
                    .buttonStyle(.link).font(.callout)
            }
            HStack {
                Picker("Range", selection: $range) {
                    ForEach(HomeRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 310)
                Spacer()
                Button("Previous period", systemImage: "chevron.left") { anchor = range.shifted(date, by: -1) }
                    .labelStyle(.iconOnly)
                    .disabled(range.interval(at: date).start <= (archive.days.keys.min() ?? latest))
                Button(range.title(date)) { anchor = nil }.buttonStyle(.plain).font(.headline)
                    .help("Jump to latest readings")
                Button("Next period", systemImage: "chevron.right") { anchor = min(latest, range.shifted(date, by: 1)) }
                    .labelStyle(.iconOnly).disabled(range.interval(at: date).end > latest)
            }
        }
    }

    private func amount(_ wh: Double) -> String {
        if wh < 1000 { return EnergyText.amount(wh) }
        return (wh / 1000).formatted(.number.precision(.fractionLength(0...3))) + " kWh"
    }

    private func breakdown(_ total: HomeSlice, home: Double) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(amount(home)).font(.system(size: 37, weight: .semibold, design: .rounded))
                if let price { Text(price.estimate(forWh: home)).font(.title3).foregroundStyle(.secondary) }
                Spacer()
                Text(total.count == total.expected ? "\(total.count) metered \(total.count == 1 ? "day" : "days")" : "\(total.count) of \(total.expected) days reported")
                    .font(.callout).foregroundStyle(.secondary)
            }.monospacedDigit()
            if let socket = total.socket, let other = total.remainder {
                if let share = total.share {
                    GeometryReader { geo in
                        HStack(spacing: 0) {
                            plugColor.frame(width: geo.size.width * share)
                            homeColor
                        }.clipShape(Capsule())
                    }.frame(height: 13).accessibilityHidden(true)
                }
                HStack(spacing: 20) {
                    part(total.complete ? "Eve socket" : "Eve socket · recorded", color: plugColor, wh: socket, share: total.share)
                    Divider()
                    part(total.complete ? "Rest of home" : "Unattributed", color: homeColor, wh: other, share: total.share.map { 1 - $0 })
                }.fixedSize(horizontal: false, vertical: true)
                Text(total.complete ? "The meter total includes the socket. Socket energy and costs are estimates."
                     : "Socket readings cover \(EnergyText.duration(total.covered)) of \(EnergyText.duration(total.duration)). Unattributed includes other devices and any socket use during gaps.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else if total.conflict {
                Text("The socket estimate exceeds grid imports on at least one day. Check for solar generation or a different meter. The split is unavailable.")
                    .foregroundStyle(.secondary)
            } else {
                Text("No socket readings overlap these meter days. Open the Eve socket to check its history.")
                    .foregroundStyle(.secondary)
            }
        }.padding(18).background(homeColor.opacity(0.065), in: .rect(cornerRadius: 16))
    }

    private func part(_ name: String, color: Color, wh: Double, share: Double?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Circle().fill(color).frame(width: 10, height: 10)
                Text(name).font(.headline)
                if let share {
                    Text(share.formatted(.percent.precision(.fractionLength(0...3)))).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                Text(amount(wh)).font(.title2.weight(.medium))
                if let price { Text(price.estimate(forWh: wh)).foregroundStyle(.secondary) }
            }.monospacedDigit()
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func history(_ report: HomeReport) -> some View {
        if range == .day && !report.detailed {
            HStack {
                Label("Daily meter total", systemImage: "calendar")
                Spacer()
                Button("Load interval readings") { portal.sync(day: date) }.disabled(portal.busy)
            }
        } else {
            let canCompare = report.bars.contains { $0.socket != nil }
            let socketOnly = focusSocket && canCompare
            GroupBox {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(report.detailed ? "Interval usage" : range == .year ? "Monthly usage" : "Daily usage").font(.headline)
                        Spacer()
                        if canCompare {
                            Picker("Chart scale", selection: $focusSocket) {
                                Text("Whole home").tag(false)
                                Text("Socket only").tag(true)
                            }.pickerStyle(.segmented).labelsHidden().fixedSize()
                        }
                    }
                    MeterChart(bars: report.bars, range: range, socketOnly: socketOnly, selection: $selection)
                    HStack(spacing: 16) {
                        if canCompare { Label("Eve socket", systemImage: "square.fill").foregroundStyle(plugColor) }
                        if !socketOnly {
                            Label(canCompare ? (report.total.complete ? "Rest of home" : "Unattributed") : "Grid imports",
                                  systemImage: "square.fill").foregroundStyle(homeColor)
                        }
                        if report.bars.contains(where: { (socketOnly ? $0.socket : $0.home) == nil }) {
                            Label("Missing", systemImage: "square.dashed")
                        }
                        Spacer()
                        Text("Click a bar to inspect").foregroundStyle(.secondary)
                    }.font(.caption)
                    if let item = report.bars.first(where: { $0.id == selection }) ?? report.bars.last(where: { $0.home != nil }) {
                        HStack {
                            Text(range == .day ? Vienna.label(item.id, .dateTime.hour().minute().timeZone()) :
                                 range == .year ? HomeRange.month.title(item.id) : Vienna.label(item.id, .dateTime.day().month()))
                                .fontWeight(.medium)
                            Text(item.home.map { "Grid " + amount($0) } ?? "No data")
                            if let wh = item.socket { Text("Socket " + EnergyText.amount(wh)).foregroundStyle(plugColor) }
                            if let wh = socketOnly ? item.socket : item.home, let price { Text(price.estimate(forWh: wh)).foregroundStyle(.secondary) }
                            Spacer()
                            if range != .day && item.home != nil {
                                Button(range == .year ? "View month" : "View day") {
                                    anchor = item.id
                                    range = range == .year ? .month : .day
                                }
                            }
                        }.monospacedDigit().font(.callout)
                    }
                }.padding(10)
            }
        }
    }
}

private struct MeterChart: View {
    let bars: [HomeSlice]
    let range: HomeRange
    let socketOnly: Bool
    @Binding var selection: Date?

    var body: some View {
        let peak = max(1, bars.compactMap { socketOnly ? $0.socket : $0.home }.max() ?? 1)
        let divisor = peak >= 1000 ? 1000.0 : 1.0
        let tick = max(1, Int(ceil(Double(bars.count) / 7)))
        let keys = bars.map(\.id)
        Chart {
            ForEach(Array(bars.enumerated()), id: \.element.id) { index, item in
                let socket = !socketOnly && item.remainder != nil ? item.socket ?? 0 : 0
                let center = Double(index) + 0.5
                let left = center - 0.36
                let right = center + 0.36
                if selection == item.id {
                    RectangleMark(xStart: .value("From", Double(index)), xEnd: .value("To", Double(index + 1)))
                        .foregroundStyle(Color.accentColor.opacity(0.1)).accessibilityHidden(true)
                }
                if let wh = socketOnly ? item.socket : item.home {
                    RectangleMark(xStart: .value("From", left), xEnd: .value("To", right),
                                  yStart: .value("Socket", socket / divisor), yEnd: .value("Total", wh / divisor))
                        .foregroundStyle(socketOnly ? Color.teal : Color.indigo).cornerRadius(3)
                        .accessibilityLabel(label(item.id)).accessibilityValue(EnergyText.amount(wh))
                    if socket > 0 {
                        RectangleMark(xStart: .value("From", left), xEnd: .value("To", right),
                                      yStart: .value("Base", 0), yEnd: .value("Socket", socket / divisor))
                            .foregroundStyle(Color.teal).accessibilityLabel("Eve socket").accessibilityValue(EnergyText.amount(socket))
                    }
                    if wh == 0 { PointMark(x: .value("Time", center), y: .value("Energy", 0)).foregroundStyle(socketOnly ? Color.teal : Color.indigo) }
                } else {
                    RectangleMark(xStart: .value("From", left), xEnd: .value("To", right),
                                  yStart: .value("Base", 0), yEnd: .value("Missing", peak / divisor))
                        .foregroundStyle(Color.secondary.opacity(0.1))
                }
            }
        }
        .chartXScale(domain: 0...Double(max(1, bars.count)))
        .chartYAxisLabel(divisor == 1000 ? "kWh" : "Wh")
        .chartXAxis {
            AxisMarks(values: keys.indices.compactMap { $0.isMultiple(of: tick) ? Double($0) + 0.5 : nil }) { value in
                if let position = value.as(Double.self), keys.indices.contains(Int(position)) {
                    AxisValueLabel { Text(label(keys[Int(position)])) }
                }
            }
        }
        .chartXSelection(value: Binding<Double?>(get: {
            selection.flatMap { keys.firstIndex(of: $0) }.map { Double($0) + 0.5 }
        }, set: { position in
            if let position, keys.indices.contains(Int(position)) { selection = keys[Int(position)] }
        }))
        .frame(height: 175)
        .help("Click or drag to inspect a reading.")
    }

    private func label(_ date: Date) -> String {
        switch range {
        case .week: Vienna.label(date, .dateTime.weekday(.abbreviated))
        case .day: Vienna.label(date, .dateTime.hour().minute())
        case .month: Vienna.label(date, .dateTime.month().day())
        case .year: Vienna.label(date, .dateTime.month(.abbreviated))
        }
    }
}

#endif
