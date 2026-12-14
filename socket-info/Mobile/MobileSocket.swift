#if os(iOS)
import SwiftUI

struct MobileSocket: View {
    let data: MobileData
    let price: ElectricityPrice?
    @State private var range = ChartRange.week
    @State private var selected: Date?
    private var reading: String {
        if data.socket.paired, data.socket.routeIssue == nil, let power = data.socket.live.value(.power) {
            return power.formatted(.number.precision(.fractionLength(0...2))) + " W"
        }
        if data.usesMacSocket, let watts = data.rows.last(where: { $0.watts != nil })?.watts {
            return watts.formatted(.number.precision(.fractionLength(0...2))) + " W"
        }
        return "— W"
    }

    var body: some View {
        EnergyScreen(title: "Eve socket", data: data) {
            if data.usesMacSocket || data.socket.paired {
                let last = data.usesMacSocket ? data.rows.last(where: { $0.watts != nil }) : nil
                EnergyHero(title: data.usesMacSocket ? "Last sample from Mac" : "Direct · Matter", symbol: "powerplug.fill",
                           amount: reading, secondary: "") {
                    HStack {
                        metric("Voltage", data.usesMacSocket ? last?.volts : data.socket.live.value(.voltage), "V")
                        metric("Current", data.usesMacSocket ? last?.amps : data.socket.live.value(.current), "A")
                    }
                    if let stamp = last?.date ?? data.socket.live.lastReport {
                        Text(stamp.formatted(date: .abbreviated, time: .standard)).font(.caption).foregroundStyle(.white.opacity(0.8))
                    }
                }
                if let issue = data.socket.routeIssue { Text(issue.message).font(.footnote).foregroundStyle(.secondary) }
                if data.socket.summary == "Diagnostic stopped" { Text(data.socket.lines.last ?? data.socket.summary).font(.footnote).foregroundStyle(.orange) }
                let bars = data.buckets[range] ?? []
                let wh = bars.compactMap(\.wh).reduce(0, +)
                VStack(alignment: .leading, spacing: 15) {
                    Picker("Range", selection: $range) {
                        ForEach([ChartRange.today, .yesterday, .week, .fortnight], id: \.self) { Text($0.rawValue).tag($0) }
                    }.pickerStyle(.segmented)
                    if bars.contains(where: { $0.wh != nil }) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(mobileAmount(wh)).font(.title2.bold())
                            if let price { Text(price.estimate(forWh: wh)).foregroundStyle(.secondary) }
                        }.monospacedDigit()
                        EnergyBars(points: bars.map { .init(id: $0.id, wh: $0.wh) }, focus: true,
                                   range: range.hourly ? .day : range == .week ? .week : .month, selected: $selected)
                        if let item = bars.first(where: { $0.id == selected }) {
                            HStack {
                                Text(Vienna.label(item.id, range.hourly ? .dateTime.hour().minute() : .dateTime.month().day()))
                                Spacer()
                                Text(item.wh.map(mobileAmount) ?? "No data").bold()
                            }
                        }
                        Text("Estimated from " + EnergyText.duration(bars.reduce(0) { $0 + $1.covered }) + " of readings")
                            .font(.footnote).foregroundStyle(.secondary)
                    } else { Text("No consecutive socket readings for this period.").foregroundStyle(.secondary) }
                }.panel().onChange(of: range) { selected = nil }
            }
            if !data.socket.paired {
                VStack(alignment: .leading, spacing: 9) {
                    Label("Direct connection", systemImage: "wave.3.right").font(.headline)
                    Text(data.usesMacSocket ? "You’re viewing saved measurements. Pair this device separately for live power at home." :
                            "Pair your Eve Energy here or receive saved readings from your Mac.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Socket setup") { data.tab = .settings }.buttonStyle(.bordered)
                }.panel()
            }
        }
    }

    private func metric(_ title: String, _ value: Double?, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.white.opacity(0.8))
            Text(value.map { $0.formatted(.number.precision(.fractionLength(0...3))) + " " + unit } ?? "—").font(.headline)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
