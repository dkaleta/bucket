import Foundation
@preconcurrency import Matter

enum EveAttribute {
    static let cluster = 0x130afc01
    static let status = 0x130a0002
    static let entries = 0x130a0003
    static let request = 0x130a0004
}

private struct AttributeReport: Sendable {
    let endpoint: Int?
    let cluster: Int?
    let bytes: Data?
    let string: String?
    let ids: [Int]?
    let type: String?
    init(_ report: [String: Any]) {
        let path = report[MTRAttributePathKey] as? MTRAttributePath
        endpoint = path?.endpoint.intValue
        cluster = path?.cluster.intValue
        let data = report[MTRDataKey] as? [String: Any]
        type = data?[MTRTypeKey] as? String
        bytes = data?[MTRValueKey] as? Data
        string = data?[MTRValueKey] as? String
        if let list = data?[MTRValueKey] as? [[String: Any]] {
            let values = list.compactMap { (($0[MTRDataKey] as? [String: Any])?[MTRValueKey] as? NSNumber)?.intValue }
            ids = values.count == list.count ? values : nil
        } else { ids = nil }
    }
}

@MainActor struct MatterAttributeClient {
    let device: MTRBaseDevice
    let log: (String) -> Void

    private func reports(_ endpoint: NSNumber?, _ cluster: NSNumber?, _ attribute: NSNumber, write: Data? = nil) async throws -> [AttributeReport] {
        let path = [endpoint, cluster, attribute].map { $0.map { String(format: "0x%x", $0.uint32Value) } ?? "*" }.joined(separator: "/")
        let operation = write == nil ? "Read" : "Write"
        do {
            return try await withCheckedThrowingContinuation { continuation in
                let callback: @Sendable ([[String: Any]]?, Error?) -> Void = { reports, error in
                    if let error { continuation.resume(throwing: error); return }
                    for report in reports ?? [] {
                        if let error = report[MTRErrorKey] as? NSError {
                            let failedPath = String(describing: report[MTRAttributePathKey])
                            continuation.resume(throwing: DiagnosticError("\(failedPath) \(error.domain) \(error.code) \(error)"))
                            return
                        }
                    }
                    guard let reports, !reports.isEmpty else {
                        continuation.resume(throwing: DiagnosticError("Device returned no matching paths.")); return
                    }
                    continuation.resume(returning: reports.map(AttributeReport.init))
                }
                if let write, let endpoint, let cluster {
                    device.writeAttribute(withEndpointID: endpoint, clusterID: cluster, attributeID: attribute,
                                          value: [MTRTypeKey: MTROctetStringValueType, MTRValueKey: write],
                                          timedWriteTimeout: nil, queue: .main, completion: callback)
                } else {
                    device.readAttributes(withEndpointID: endpoint, clusterID: cluster, attributeID: attribute,
                                          params: nil, queue: .main, completion: callback)
                }
            }
        } catch {
            let ns = error as NSError
            let detail = "\(operation) \(path) · \(ns.domain) \(ns.code) · \(ns.localizedDescription)"
            if SocketRouteError.matches(ns) { throw SocketRouteError(diagnostic: detail) }
            throw DiagnosticError(detail)
        }
    }

    func discover() async throws -> DeviceInventory {
        let firmware = try await reports(0, 0x28, 0x0a)
        let version = firmware[0].string ?? "unknown"
        log("Firmware  " + version)
        // Global AttributeList on all endpoints and clusters. Avoid wildcard reads
        // of attribute values, which would consume the first HistoryEntries page.
        let lists = try await reports(nil, nil, 0xfffb)
        var matches: [Int] = []
        var paths = Set<AttributeAddress>()
        for report in lists {
            guard let endpoint = report.endpoint, let cluster = report.cluster, let ids = report.ids else {
                throw DiagnosticError("Malformed AttributeList report.")
            }
            log("EP \(endpoint)  " + String(format: "0x%08x", cluster) + "  " + ids.map { String(format: "%x", $0) }.joined(separator: " "))
            for id in ids { paths.insert(.init(endpoint: endpoint, cluster: cluster, attribute: id)) }
            if cluster == EveAttribute.cluster && Set(ids).isSuperset(of: [EveAttribute.status, EveAttribute.entries, EveAttribute.request]) {
                matches.append(endpoint)
            }
        }
        guard matches.count == 1 else { throw DiagnosticError("Expected one endpoint advertising Eve history status, entries and request. Found \(matches). See AttributeList above.") }
        return DeviceInventory(endpoint: matches[0], firmware: version, paths: paths)
    }

    func bytes(_ attribute: Int, endpoint: Int) async throws -> Data {
        let result = try await reports(NSNumber(value: endpoint), NSNumber(value: EveAttribute.cluster), NSNumber(value: attribute))
        guard result[0].type == MTROctetStringValueType, let data = result[0].bytes else {
            throw DiagnosticError("Expected octet string at endpoint \(endpoint), attribute \(String(attribute, radix: 16)). Received \(result[0].type ?? "no type").")
        }
        return data
    }

    func request(_ id: Int, endpoint: Int) async throws {
        _ = try await reports(NSNumber(value: endpoint), NSNumber(value: EveAttribute.cluster), NSNumber(value: EveAttribute.request), write: EveHistoryDecoder.request(UInt32(id)))
    }
}
