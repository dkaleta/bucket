#if os(macOS)
import SwiftData
import SwiftUI

private enum SectionPage: String, CaseIterable {
    case overview = "Overview", socket = "Eve socket", settings = "Settings", diagnostics = "Diagnostics"
    var symbol: String {
        switch self { case .overview: "house"; case .socket: "powerplug"; case .settings: "gearshape"; case .diagnostics: "waveform.path.ecg" }
    }
}

struct DashboardView: View {
    @Environment(\.modelContext) private var context
    @State private var model = DashboardViewModel()
    @State private var portal = TinetzPortal()
    @State private var page: SectionPage? = .overview
    @State private var range: ChartRange = .week
    @State private var selectedDate: Date?
    @AppStorage("priceEURPerKWh") private var price = ""
    @AppStorage("lastSync") private var lastSync: Date?
    private let accent = Color.teal
    #if !SWIFT_PACKAGE
    @State private var share = EnergyShare()
    private func publish() { share.publish(model: model, price: price) }
    #endif

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                ForEach(SectionPage.allCases, id: \.self) { item in Label(item.rawValue, systemImage: item.symbol).tag(item) }
            }
            .navigationTitle("Eve Energy")
            .navigationSplitViewColumnWidth(min: 155, ideal: 175, max: 215)
        } detail: {
            Group {
                switch page ?? .overview {
                case .overview:
                    HouseholdView(portal: portal, model: model, price: tariff,
                                  openSocket: { page = model.paired || !model.rows.isEmpty ? .socket : .settings },
                                  settings: { page = .settings })
                case .socket: socket
                case .settings: settings
                case .diagnostics: diagnostics
                }
            }
            .navigationTitle((page ?? .overview).rawValue)
            .toolbar {
                if model.busy || portal.busy { ProgressView().controlSize(.small) }
                Button("Synchronize history", systemImage: "arrow.clockwise") {
                    if page == .overview { portal.sync() }
                    if model.paired { sync() }
                }.disabled((model.busy || !model.paired) && (page != .overview || portal.busy || portal.archive == nil))
            }
        }
        .frame(minWidth: 880, minHeight: 610)
        .sheet(isPresented: $portal.presenting) { TinetzConnection(portal: portal) }
        .task {
            while !Task.isCancelled {
                if !portal.presenting { portal.sync() }
                do { try await Task.sleep(for: .seconds(21600)) } catch { return }
                if model.paired && model.routeIssue == nil { sync() }
            }
        }
        .task {
            do {
                try model.refresh(context)
                #if !SWIFT_PACKAGE
                NSUbiquitousKeyValueStore.default.synchronize()
                publish()
                #endif
                await model.prepare(context)
            } catch { model.failure(error); page = .diagnostics }
        }
        .task(id: model.routeIssue != nil) { await model.reconnect(context) }
        #if !SWIFT_PACKAGE
        .onChange(of: model.busy) { if !model.busy { publish() } }
        .task {
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                portal.checkLoginChange()
            }
        }
        .onChange(of: price) { publish() }
        #endif
        .onChange(of: range) { selectedDate = nil }
    }

    private func sync() { Task { await model.run(pair: false, context: context) } }

    @ViewBuilder private var connectionNotice: some View {
        if let issue = model.routeIssue {
            HStack(spacing: 14) {
                Image(systemName: "wifi.exclamationmark").font(.title2).foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 4) {
                    Text(issue.title).font(.headline)
                    Text(issue.message).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if let lastSync { Text("Last socket sync " + lastSync.formatted()).font(.caption) }
                }
                Spacer()
                Button("Retry now") { sync() }.disabled(model.busy)
            }.padding(14).background(.orange.opacity(0.09), in: .rect(cornerRadius: 12))
        }
    }

    private var socket: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                connectionNotice
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 5) {
                        Label("Eve socket · current power", systemImage: "bolt.fill").foregroundStyle(accent)
                        Text(measure(.power, unit: "W")).font(.system(size: 48, weight: .medium, design: .rounded)).monospacedDigit()
                        Text(liveDetail).font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 5) {
                        Text("Socket cumulative energy").foregroundStyle(.secondary)
                        Text(measure(.total, unit: "kWh")).font(.title3.monospacedDigit())
                        if model.routeIssue == nil, let on = model.live.value(.state) { Label(on == 0 ? "Socket off" : "Socket on", systemImage: "power").font(.caption) }
                    }
                }
                if !model.paired {
                    Button("Set up Eve socket") { page = .settings }
                }
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    ForEach([ChartRange.today, .yesterday, .week, .fortnight], id: \.self) { period in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(period.rawValue).font(.subheadline).foregroundStyle(.secondary)
                            let wh = total(period)
                            Text(wh.map(EnergyText.amount) ?? "—").font(.headline.monospacedDigit())
                            if let wh, let tariff {
                                Text(tariff.estimate(forWh: wh)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Socket consumption").font(.title3.weight(.semibold))
                            Picker("Time range", selection: $range) {
                                ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
                            }.labelsHidden().pickerStyle(.segmented)
                        }
                        ConsumptionChart(buckets: model.buckets[range] ?? [], price: tariff, range: range, selected: $selectedDate)
                        let buckets = model.buckets[range] ?? []
                        let coverage = buckets.reduce(0) { $0 + $1.covered }
                        HStack {
                            Text("Estimated from \(EnergyText.duration(coverage)) of power readings")
                            Spacer()
                            Button(price.isEmpty ? "Aschau tariff estimate" : "Electricity price") { page = .settings }
                        }.font(.caption).foregroundStyle(.secondary)
                        if let selected = selectedBucket { inspection(selected) }
                    }.padding(10)
                }
                HStack {
                    Label(lastSync.map { "Last sync " + $0.formatted() } ?? "History has not synced yet", systemImage: "clock")
                    Spacer()
                    if model.approvalsRemaining > 0 { Button("Finish fabric import") { page = .settings } }
                    if model.summary == "Diagnostic stopped" { Button("View connection error") { page = .diagnostics } }
                }.font(.caption).foregroundStyle(.secondary)
            }.padding(24)
        }
    }

    private var selectedBucket: EnergyBucket? {
        guard let date = selectedDate else { return nil }
        return model.buckets[range]?.first { $0.interval.start <= date && date < $0.interval.end }
    }

    private func inspection(_ bucket: EnergyBucket) -> some View {
        let samples = model.rows.filter { bucket.interval.start <= $0.date && $0.date < bucket.interval.end && !$0.marker }
        return VStack(alignment: .leading, spacing: 6) {
            Divider()
            DisclosureGroup("Measurements (\(samples.count))") {
                ScrollView {
                    LazyVStack(alignment: .leading) {
                        ForEach(samples) { row in
                            Text("#\(row.entry)  \(row.date.formatted(date: .omitted, time: .standard))  " + [(row.watts, "W"), (row.volts, "V"), (row.amps, "A")].compactMap { value, unit in value.map { "\($0) \(unit)" } }.joined(separator: "   "))
                        }
                    }
                }.frame(maxHeight: 140)
            }
        }.font(.caption.monospacedDigit())
    }

    private var settings: some View {
        Form {
            TinetzSettings(portal: portal)
            #if !SWIFT_PACKAGE
            MacSharingSettings(share: share, send: publish)
            #endif
            Section("Socket") {
                if model.approvalsRemaining > 0 {
                    LabeledContent("Diagnostic fabric", value: "\(model.approvalsRemaining) Keychain items awaiting import")
                    Button("Approve one item") { Task { await model.prepare(context, approveOne: true) } }
                } else if !model.paired {
                    Text("In Apple Home, open the socket’s settings and turn on pairing mode.")
                    SecureField("Secondary pairing code", text: $model.code)
                    Button("Pair and read history") { Task { await model.run(pair: true, context: context) } }
                        .disabled(model.code.isEmpty || model.busy)
                }
                LabeledContent("Firmware", value: model.firmware)
                LabeledContent("Connection", value: model.routeIssue?.title ?? model.historyEndpoint.map { "Matter · fabric 1 · node 2 · history endpoint \($0)" } ?? model.summary)
                LabeledContent("Last live report", value: model.live.lastReport?.formatted() ?? "—")
            }
            Section("Electricity price") {
                LabeledContent("Aschau im Zillertal · Dec 2026", value: "21.15 ct/kWh")
                Text("Reference estimate using TIWAG comfort privat, standard Tirol household network charges, usage-based levies and VAT. Fixed fees and any municipal surcharge are excluded.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Link("Energy price", destination: URL(string: "https://www.tiwag.at/uploads/tx_bh/3076/2611_tiwag_comfort_privat_produkt_und_preisblatt.pdf")!)
                    Link("Network charges", destination: URL(string: "https://www.tinetz.at/uploads/tx_bh/769/preisblatt-netz-01012026.pdf")!)
                    Link("Electricity tax", destination: URL(string: "https://www.bmf.gv.at/services/startseite-budget/monatliche_berichterstattung/energiekrise.html")!)
                }.font(.caption)
                TextField("Your rate in EUR/kWh", text: $price, prompt: Text("Use local estimate"))
                if tariff == nil { Text("Enter a nonnegative price, or clear the field for the local estimate.").foregroundStyle(.red) }
                Text("The selected rate applies to covered consumption in every period.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Socket history") {
                Button("Synchronize now") { sync() }.disabled(model.busy || !model.paired)
                Button("Export measurements as CSV") { model.export(context) }
                Button("View protocol diagnostics") { page = .diagnostics }
                Text(model.details).foregroundStyle(.secondary)
            }
        }.formStyle(.grouped)
    }

    private var diagnostics: some View {
        VStack(alignment: .leading) {
            HStack {
                Text(model.summary).font(.headline)
                Spacer()
                Button("Copy log") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.lines.joined(separator: "\n"), forType: .string)
                }
            }
            connectionNotice
            Divider()
            ScrollView([.vertical, .horizontal]) {
                LazyVStack(alignment: .leading) {
                    ForEach(model.lines.indices, id: \.self) { Text(model.lines[$0]).textSelection(.enabled) }
                }.font(.system(.caption, design: .monospaced))
            }.defaultScrollAnchor(.topLeading, for: .alignment)
        }.padding(20)
    }

    private var tariff: ElectricityPrice? { ElectricityPrice.configured(price) }
    private var liveDetail: String { measure(.voltage, unit: "V") + "   ·   " + measure(.current, unit: "A") }
    private func measure(_ metric: LiveMetric, unit: String) -> String {
        guard model.routeIssue == nil else { return "— " + unit }
        return model.live.value(metric).map { $0.formatted(.number.precision(.fractionLength(0...3))) + " " + unit } ?? "— " + unit
    }
    private func total(_ range: ChartRange) -> Double? {
        let values = model.buckets[range]?.compactMap(\.wh) ?? []
        return values.isEmpty ? nil : values.reduce(0, +)
    }
}

#endif
