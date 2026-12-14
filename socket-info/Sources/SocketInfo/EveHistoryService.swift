import Foundation

@MainActor struct EveHistoryService {
    let repository: EnergyRepository
    let log: (String) -> Void

    func download(device: String, statusData: Data, request: (Int) async throws -> Void,
                  readPage: () async throws -> Data) async throws {
        log("HistoryStatus  " + statusData.hex)
        let status = try EveHistoryDecoder.status(statusData)
        let position = try repository.position(device: device, status: status)
        log("Available entries \(status.first)..<\(status.end) · capacity \(status.capacity) · next \(position.next)")
        if status.reference == 0 { log("Unset reference clock. Dates estimated from the Mac time at the status read and device elapsed seconds.") }
        guard position.next < status.end else { return }
        try await request(position.next)
        while position.next < status.end {
            try Task.checkCancellation()
            let data = try await readPage()
            let records: [HistoryRecord]
            do { records = try EveHistoryDecoder.entries(data, status: status) }
            catch { throw DiagnosticError("\(error.localizedDescription) HistoryEntries \(data.hex)") }
            var expected = position.next
            var accepted: [HistoryRecord] = []
            for record in records {
                if record.id < expected { continue }
                if expected == status.end { break }
                guard record.id == expected else {
                    throw DiagnosticError("Requested entry \(expected), received \(record.id). Synchronize again to refresh the buffer window.")
                }
                accepted.append(record)
                expected += 1
            }
            guard !accepted.isEmpty else { throw DiagnosticError("Transfer stopped before entry \(expected). HistoryEntries \(data.hex). Retry to resume.") }
            try repository.append(accepted, position: position)
            for record in accepted {
                let metrics = [(record.watts, "W"), (record.volts, "V"), (record.amps, "A")].compactMap { value, unit in
                    value.map { "\($0) \(unit)" }
                }
                let state = record.on.map { $0 ? " on" : " off" } ?? ""
                log("#\(record.id)  \(record.date.ISO8601Format())  \(metrics.joined(separator: "  "))\(state)  \(record.raw.hex)")
            }
        }
    }
}
