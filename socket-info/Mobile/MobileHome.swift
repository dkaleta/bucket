#if os(iOS)
import SwiftUI
import Charts

struct MobileHome: View {
    let data: MobileData
    let price: ElectricityPrice?
    @State private var range = HomeRange.week
    @State private var anchor: Date?
    @State private var socketOnly = false
    @State private var selected: Date?
    private var latest: Date { data.archive?.days.keys.max() ?? Vienna.add(.day, -1, to: .now) }
    private var date: Date { anchor ?? latest }

    var body: some View {
        EnergyScreen(title: "Whole home", data: data) {
            if let archive = data.archive, let earliest = archive.days.keys.min() {
                Picker("Period", selection: $range) {
                    ForEach(HomeRange.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                HStack {
                    Button("Previous", systemImage: "chevron.left") { anchor = range.shifted(date, by: -1) }
                        .disabled(range.interval(at: date).start <= earliest)
                    Spacer()
                    Button { anchor = nil } label: { Text(range.title(date)).font(.headline).foregroundStyle(Color.primary) }
                        .accessibilityHint("Show latest readings")
                    Spacer()
                    Button("Next", systemImage: "chevron.right") { anchor = min(latest, range.shifted(date, by: 1)) }
                        .disabled(range.interval(at: date).end > latest)
                }.labelStyle(.iconOnly).buttonStyle(.borderless).padding(.horizontal, 6)
                let report = HomeReport(archive: archive, rows: data.rows, range: range, date: date, hourlyDay: true)
                if let home = report.total.home {
                    breakdown(report.total, home)
                    if range != .day || report.detailed {
                        history(report)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Hourly usage", systemImage: "chart.bar.xaxis").font(.headline)
                            Button("Load this day") { data.portal.sync(day: date) }.disabled(data.portal.busy)
                        }.panel()
                    }
                } else {
                    ContentUnavailableView("No readings for this period", systemImage: "calendar.badge.clock",
                                           description: Text("Try a more recent period."))
                    Button("Latest week") { range = .week; anchor = nil }
                }
                if let error = data.portal.error { Text(error).font(.footnote).foregroundStyle(.orange) }
                HStack {
                    Label("TINETZ through " + Vienna.label(latest, .dateTime.month().day()), systemImage: "calendar")
                    Spacer()
                    Label("Direct", systemImage: "arrow.triangle.2.circlepath")
                }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "house.and.flag.fill").font(.largeTitle).foregroundStyle(Color.energy)
                    Text("Connect your meter").font(.title2.bold())
                    Text("This device downloads your whole-home readings directly from TINETZ using your Keychain login.").foregroundStyle(.secondary)
                    if data.portal.busy { ProgressView(data.portal.status) }
                    if let error = data.portal.error { Text(error).foregroundStyle(.orange) }
                    Button("Sign in to TINETZ", action: data.connectMeter).buttonStyle(.borderedProminent).disabled(data.portal.busy)

                }.panel()
            }
        }
        .onChange(of: range) { selected = nil }
        .onChange(of: date) { selected = nil }
    }

    private func breakdown(_ total: HomeSlice, _ home: Double) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            EnergyHero(title: "Grid imports · \(total.count) of \(total.expected) days", symbol: "house.fill",
                       amount: mobileAmount(home), secondary: price?.estimate(forWh: home) ?? "") {
                if let socket = total.socket, let balance = total.remainder {
                    if let share = total.share {
                        GeometryReader { geo in
                            Capsule().fill(.white.opacity(0.26)).overlay(alignment: .leading) {
                                Rectangle().fill(Color.mintLight).frame(width: geo.size.width * share)
                            }.clipShape(Capsule())
                        }.frame(height: 8).accessibilityHidden(true)
                    }
                    HStack(alignment: .top, spacing: 14) {
                        split("Eve socket", color: .mintLight, wh: socket, part: total.share)
                        split(total.complete ? "Rest of home" : "Unattributed", color: .white.opacity(0.7),
                              wh: balance, part: total.share.map { 1 - $0 })
                    }
                } else {
                    Text(total.conflict ? "Socket use exceeded grid imports on at least one day. The split is unavailable." :
                            "No overlapping socket history for this period.").font(.subheadline)
                }
            }
            if total.socket != nil && !total.conflict {
                Label(total.complete ? "The meter total includes the socket. Costs are estimates." :
                        "Socket coverage: \(EnergyText.duration(total.covered)) of \(EnergyText.duration(total.duration)). Unattributed includes gaps and other devices.",
                      systemImage: "info.circle").font(.caption).foregroundStyle(.secondary).padding(.horizontal, 5)
            }
        }
    }

    private func split(_ name: String, color: Color, wh: Double, part: Double?) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 8, height: 8)
                Text(name).font(.subheadline.weight(.medium))
            }
            Text(mobileAmount(wh)).font(.headline).minimumScaleFactor(0.65).lineLimit(1)
            if let part {
                Text(part.formatted(.percent.precision(.fractionLength(0...3)))).foregroundStyle(color).font(.caption.bold())
            }
            if let price { Text(price.estimate(forWh: wh)).font(.caption).foregroundStyle(.white.opacity(0.8)) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func history(_ report: HomeReport) -> some View {
        let hasSocket = report.bars.contains { $0.socket != nil }
        let focus = hasSocket && socketOnly
        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(report.detailed ? "Hourly usage" : range == .year ? "Monthly usage" : "Daily usage").font(.headline)
                Spacer()
                if hasSocket {
                    Picker("Chart scale", selection: $socketOnly) {
                        Text("Home").tag(false)
                        Text("Socket").tag(true)
                    }.pickerStyle(.segmented).frame(maxWidth: 158)
                }
            }
            EnergyBars(points: report.bars.map {
                .init(id: $0.id, wh: focus ? $0.socket : $0.home, portion: !focus && $0.remainder != nil ? $0.socket : nil)
            }, focus: focus, range: range, selected: $selected)
            if let item = report.bars.first(where: { $0.id == selected }) ?? report.bars.last(where: { $0.home != nil }) {
                Divider()
                HStack {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(range == .day ? Vienna.label(item.id, .dateTime.hour().minute().timeZone()) :
                                range == .year ? HomeRange.month.title(item.id) : Vienna.label(item.id, .dateTime.weekday().month().day()))
                            .font(.subheadline.bold())
                        if let wh = item.home {
                            Text("Home  " + mobileAmount(wh)).font(.subheadline)
                            if let plug = item.socket { Text("Socket  " + mobileAmount(plug)).font(.subheadline).foregroundStyle(Color.socket) }
                        } else { Text("No readings").foregroundStyle(.secondary) }
                    }.monospacedDigit()
                    Spacer()
                    if range != .day && item.home != nil {
                        Button(range == .year ? "View month" : "View day") {
                            anchor = item.id
                            range = range == .year ? .month : .day
                        }.buttonStyle(.bordered).font(.subheadline)
                    }
                }
            }
        }.panel()
    }
}

struct EnergyBars: View {
    struct Point: Identifiable {
        let id: Date
        let wh: Double?
        var portion: Double?
    }
    let points: [Point]
    let focus: Bool
    let range: HomeRange
    @Binding var selected: Date?
    @State private var position: Double?

    var body: some View {
        let peak = max(1, points.compactMap(\.wh).max() ?? 1)
        let unit = peak >= 1000 ? 1000.0 : 1.0
        let tick = max(1, Int(ceil(Double(points.count) / (range == .week ? 7 : 4))))
        let ticks = points.indices.compactMap { $0.isMultiple(of: tick) ? Double($0) + 0.5 : nil }
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(unit == 1000 ? "kWh" : "Wh")
                Spacer()
                if points.contains(where: { $0.wh == nil }) { Label("Missing", systemImage: "square.dashed") }
                Text("Drag to inspect")
            }.font(.caption).foregroundStyle(.secondary)
            Chart {
                ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                    let x = Double(index) + 0.5
                    if let wh = point.wh {
                        let socket = point.portion ?? 0
                        let color = focus ? Color.socket : Color.energy
                        RectangleMark(xStart: .value("From", x - 0.35), xEnd: .value("To", x + 0.35),
                                      yStart: .value("Base", socket / unit), yEnd: .value("Use", wh / unit))
                            .foregroundStyle(color.opacity(selected == nil || selected == point.id ? 1 : 0.38))
                            .cornerRadius(4)
                            .accessibilityLabel(label(point.id)).accessibilityValue(mobileAmount(wh))
                        if socket > 0 {
                            RectangleMark(xStart: .value("From", x - 0.35), xEnd: .value("To", x + 0.35),
                                          yStart: .value("Base", 0), yEnd: .value("Socket", socket / unit))
                                .foregroundStyle(Color.socket)
                        }
                        if wh == 0 { PointMark(x: .value("Time", x), y: .value("Use", 0)).foregroundStyle(color) }
                    } else {
                        RectangleMark(xStart: .value("From", x - 0.35), xEnd: .value("To", x + 0.35),
                                      yStart: .value("Base", 0), yEnd: .value("Missing", peak / unit))
                            .foregroundStyle(Color.secondary.opacity(0.10))
                    }
                }
            }
            .chartXScale(domain: 0...Double(max(1, points.count)))
            .chartXAxis {
                AxisMarks(values: ticks) { value in
                    if let x = value.as(Double.self), points.indices.contains(Int(x)) {
                        AxisValueLabel { Text(label(points[Int(x)].id)).font(.caption2) }
                    }
                }
            }
            .chartXSelection(value: $position)
            .onChange(of: position) {
                if let position, points.indices.contains(Int(position)) { selected = points[Int(position)].id }
            }
            .frame(height: 163)
        }
    }

    private func label(_ date: Date) -> String {
        switch range {
        case .day: Vienna.label(date, .dateTime.hour().minute())
        case .week: Vienna.label(date, .dateTime.weekday(.abbreviated))
        case .month: Vienna.label(date, .dateTime.month(.abbreviated).day())
        case .year: Vienna.label(date, .dateTime.month(.abbreviated))
        }
    }
}
#endif
