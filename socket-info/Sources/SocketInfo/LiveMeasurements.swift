import Foundation
@preconcurrency import Matter

struct AttributeAddress: Hashable {
    let endpoint, cluster, attribute: Int
    var requestPath: MTRAttributeRequestPath {
        MTRAttributeRequestPath(endpointID: NSNumber(value: endpoint), clusterID: NSNumber(value: cluster), attributeID: NSNumber(value: attribute))
    }
}
struct DeviceInventory {
    let endpoint: Int
    let firmware: String
    let paths: Set<AttributeAddress>
}

enum LiveMetric: String, CaseIterable {
    case power, voltage, current, total, state

    var standard: (Int, Int) {
        switch self {
        case .voltage: (0x90, 4)
        case .current: (0x90, 5)
        case .power: (0x90, 8)
        case .total: (0x91, 1)
        case .state: (6, 0)
        }
    }

    var vendor: Int? {
        switch self {
        case .voltage: 0x130a0008
        case .current: 0x130a0009
        case .power: 0x130a000a
        case .total: 0x130a000b
        case .state: nil
        }
    }

    func decode(_ data: [String: Any], standard: Bool) -> Double? {
        if standard && self == .total {
            let fields = data[MTRValueKey] as? [[String: Any]]
            let energy = fields?.first { ($0[MTRContextTagKey] as? NSNumber)?.intValue == 0 }
            let value = (energy?[MTRDataKey] as? [String: Any])?[MTRValueKey] as? NSNumber
            return value.map { $0.doubleValue / 1_000_000 } // mWh to kWh
        }
        let number = data[MTRValueKey] as? NSNumber
        return number.map { (standard && self != .state) ? $0.doubleValue / 1000 : $0.doubleValue }
    }
}

@MainActor @Observable final class LiveMeasurements {
    private var device: MTRBaseDevice?
    private var readings: [AttributeAddress: Double] = [:]
    private var addresses: [LiveMetric: [AttributeAddress]] = [:]
    var lastReport: Date?
    func value(_ metric: LiveMetric) -> Double? {
        addresses[metric]?.compactMap { readings[$0] }.first
    }

    func subscribe(_ device: MTRBaseDevice, inventory: DeviceInventory, log: @escaping (String) -> Void) {
        guard self.device == nil else { return }
        self.device = device
        var sources: [AttributeAddress: LiveMetric] = [:]
        for metric in LiveMetric.allCases {
            let (cluster, id) = metric.standard
            let standard = inventory.paths.filter { $0.cluster == cluster && $0.attribute == id }
                .sorted { $0.endpoint < $1.endpoint }
            let fallback = inventory.paths.filter { $0.endpoint == inventory.endpoint && $0.cluster == EveAttribute.cluster && $0.attribute == metric.vendor }
            let paths = standard + fallback
            addresses[metric] = paths
            for path in paths { sources[path] = metric }
        }
        let ordered = sources.keys.sorted { ($0.cluster, $0.endpoint, $0.attribute) < ($1.cluster, $1.endpoint, $1.attribute) }
        // Three concrete paths per subscription work with the Matter minimum path limit.
        for start in stride(from: 0, to: ordered.count, by: 3) {
            let group = Array(ordered[start..<min(start + 3, ordered.count)])
            let params = MTRSubscribeParams(minInterval: 2, maxInterval: 60)
            params.shouldReplaceExistingSubscriptions = false
            params.shouldResubscribeAutomatically = true
            let metrics = sources
            device.subscribe(toAttributePaths: group.map(\.requestPath), eventPaths: nil, params: params, queue: .main, reportHandler: { [weak self] reports, error in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    if let error {
                        for path in group { self.readings[path] = nil }
                        log("Live reports · \(error as NSError)")
                    }
                    for report in reports ?? [] {
                        guard let path = report[MTRAttributePathKey] as? MTRAttributePath else { continue }
                        let address = AttributeAddress(endpoint: path.endpoint.intValue, cluster: path.cluster.intValue, attribute: path.attribute.intValue)
                        guard let metric = metrics[address] else { continue }
                        self.readings[address] = (report[MTRDataKey] as? [String: Any]).flatMap { metric.decode($0, standard: address.cluster != EveAttribute.cluster) }
                        if let failure = report[MTRErrorKey] { log("Live \(path) · \(failure)") }
                        self.lastReport = .now
                    }
                }
            }, subscriptionEstablished: {
                MainActor.assumeIsolated { log("Live subscription active · \(group.map { String(format: "%d/%x/%x", $0.endpoint, $0.cluster, $0.attribute) }.joined(separator: ", "))") }
            }, resubscriptionScheduled: { [weak self] error, delay in
                MainActor.assumeIsolated {
                    group.forEach { self?.readings[$0] = nil }
                    log("Live reconnect in \(delay) ms · \(error as NSError)")
                }
            })
        }
    }
}
