import SwiftUI
import SwiftData
import Matter
import MatterSupport
import UniformTypeIdentifiers

@MainActor @Observable final class DashboardViewModel {
    let controller = MatterController()
    let commissioner = MatterDeviceCommissioner()
    let live = LiveMeasurements()
    var firmware = "—"
    var historyEndpoint: Int?
    var buckets: [ChartRange: [EnergyBucket]] = [:]
    var rows: [EnergyMeasurement] = []
    var code = ""
    var busy = false
    var approvalsRemaining = 0
    var paired = false
    var routeIssue: SocketRouteIssue?

    // Retry the complete sync from the last committed cursor. Repeating a single
    // HistoryEntries read could silently advance the device's history cursor.
    func reconnect(_ context: ModelContext) async {
        var delay = 3
        while routeIssue != nil && paired {
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            guard !Task.isCancelled, routeIssue != nil, paired else { return }
            guard !busy else { continue }
            let current = SocketRouteIssue.current
            if current == .missingIPv6 {
                routeIssue = current
                summary = current.title
                delay = 5
                continue
            }
            await run(pair: false, context: context)
            delay = min(delay * 2, 60)
        }
    }

    func prepare(_ context: ModelContext, approveOne: Bool = false) async {
        do {
            approvalsRemaining = try controller.storage.prepare(approveOne: approveOne)
            if approvalsRemaining > 0 {
                summary = "Fabric import pending"
                return
            }
            paired = try controller.storage.read("commissioned") != nil
            guard paired else { return }
            // Matter can spend a full session timeout retransmitting before
            // reporting a missing route. Keep the manual retry available.
            if SocketRouteIssue.current == .missingIPv6 {
                routeIssue = .missingIPv6
                summary = SocketRouteIssue.missingIPv6.title
                log(SocketRouteIssue.missingIPv6.message)
                return
            }
            await run(pair: false, context: context)
        } catch { failure(error) }
    }
    var summary = "Ready to connect"
    var details = ""
    var lines: [String] = []

    func log(_ text: String) {
        lines.append(text)
        print(text)
    }

    func run(pair: Bool, context: ModelContext) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        lines = []
        do {
            let fabric = try controller.start()
            if pair {
                summary = "Commissioning socket…"
                let payload = code
                code = ""
                try await commissioner.pair(payload, controller: fabric, node: controller.socket)
                try controller.storage.put(Data([1]), key: "commissioned")
                paired = true
            }
            summary = "Reading socket history…"
            let client = MatterAttributeClient(device: MTRBaseDevice(nodeID: controller.socket, controller: fabric), log: log)
            log("Fabric 1 · node \(controller.socket) · local Matter controller · system setup support \(MatterAddDeviceRequest.isSupported)")
            let inventory = try await client.discover()
            firmware = inventory.firmware
            let endpoint = inventory.endpoint
            historyEndpoint = endpoint
            live.subscribe(client.device, inventory: inventory, log: { [weak self] in self?.log($0) })
            let status = try await client.bytes(EveAttribute.status, endpoint: endpoint)
            let service = EveHistoryService(repository: .init(context: context), log: log)
            try await service.download(device: deviceID(endpoint), statusData: status, request: {
                try await client.request($0, endpoint: endpoint)
            }, readPage: { try await client.bytes(EveAttribute.entries, endpoint: endpoint) })
            UserDefaults.standard.set(Date.now, forKey: "lastSync")
            try refresh(context)
            routeIssue = nil
            summary = "Synchronization complete"
        } catch { failure(error) }
    }

    private func deviceID(_ endpoint: Int) -> String { "fabric-1/node-2/ep-\(endpoint)" }

    func refresh(_ context: ModelContext) throws {
        let archive = try context.fetch(FetchDescriptor<EnergyMeasurement>(sortBy: [SortDescriptor(\.date), SortDescriptor(\.entry)]))
        let rows = EnergyAggregationService.chartSamples(archive, positions: try context.fetch(FetchDescriptor<HistoryPosition>()))
        self.rows = rows
        buckets = EnergyAggregationService.allBuckets(rows, now: .now, calendar: .current)
        guard let first = rows.first, let last = rows.last else { details = "No history downloaded"; return }
        let calendar = Calendar.current
        let yesterday = calendar.date(byAdding: .day, value: -1, to: .now)!
        let day = calendar.dateInterval(of: .day, for: yesterday)!
        let estimate = EnergyAggregationService.estimate(rows, during: day)
        let energy = estimate.wh.map { String(format: "%.3f kWh · %.1f of %.1f h covered", $0 / 1000, estimate.covered / 3600, day.duration / 3600) } ?? "insufficient paired power samples"
        details = "\(rows.count) stored records · \(first.date.formatted()) – \(last.date.formatted())\nYesterday (estimated) · \(energy)"
        if rows.contains(where: { $0.estimatedTime }) { details += "\nIncludes estimated timestamps from an unset device clock." }
        if let last = UserDefaults.standard.object(forKey: "lastSync") as? Date { details += "\nLast sync · \(last.formatted())" }
        log(details)
    }

    func failure(_ error: Error) {
        let ns = error as NSError
        if error is SocketRouteError && paired {
            let issue = SocketRouteIssue.current
            routeIssue = issue
            summary = issue.title
            log("No route to the socket · " + issue.message)
        } else {
            routeIssue = nil
            summary = "Diagnostic stopped"
        }
        log("\(ns.domain) \(ns.code) · \(ns.localizedDescription)")
    }

    #if os(macOS)
    func export(_ context: ModelContext) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "Eve Energy history.csv"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let rows = try context.fetch(FetchDescriptor<EnergyMeasurement>(sortBy: [SortDescriptor(\.date)]))
            let header = "device,generation,entry,timestamp_utc,timestamp_estimated,power_W,voltage_V,current_A,state,tag07_scaled_unit_unknown,reference_record,raw_hex"
            let output = rows.map { row in
                let metrics = [row.watts, row.volts, row.amps].map { $0.map { String($0) } ?? "" }
                let identity = [row.device, row.generation.uuidString, String(row.entry), row.date.ISO8601Format(), String(row.estimatedTime)]
                let other = [row.on.map { String($0) } ?? "", row.unclassifiedConsumption.map { String($0) } ?? "", String(row.marker), row.raw.hex]
                return (identity + metrics + other).joined(separator: ",")
            }
            try ([header] + output).joined(separator: "\r\n").write(to: url, atomically: true, encoding: .utf8)
        } catch { failure(error) }
    }
    #endif
}
