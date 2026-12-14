import Foundation
import SwiftData

@Model final class EnergyMeasurement {
    @Attribute(.unique) var key: String
    var device: String
    var generation: UUID
    var entry: Int
    var date: Date
    var raw: Data
    var watts: Double?
    var volts: Double?
    var amps: Double?
    var unclassifiedConsumption: Double?
    var on: Bool?
    var estimatedTime: Bool
    var marker: Bool

    init(device: String, generation: UUID, record: HistoryRecord) {
        key = "\(device)/\(generation)/\(record.id)"
        self.device = device
        self.generation = generation
        entry = record.id
        date = record.date
        raw = record.raw
        watts = record.watts
        volts = record.volts
        amps = record.amps
        on = record.on
        unclassifiedConsumption = record.unclassifiedConsumption
        estimatedTime = record.estimatedTime
        marker = record.isMarker
    }
}

@Model final class HistoryPosition {
    @Attribute(.unique) var device: String
    var generation: UUID
    var next: Int
    var elapsed: Int
    var reference: Int
    var first: Int
    var end: Int
    init(device: String, status: HistoryStatus) {
        self.device = device
        generation = UUID()
        elapsed = status.elapsed
        reference = status.reference
        first = status.first
        end = status.end
        next = status.first
    }
}

@MainActor struct EnergyRepository {
    let context: ModelContext

    func position(device: String, status: HistoryStatus) throws -> HistoryPosition {
        let query = FetchDescriptor<HistoryPosition>(predicate: #Predicate { $0.device == device })
        let pos: HistoryPosition
        if let stored = try context.fetch(query).first {
            pos = stored
            if pos.reference != status.reference || status.elapsed < pos.elapsed || status.first < pos.first || status.end < pos.end {
                pos.generation = UUID()
                pos.next = status.first
            }
        } else {
            pos = HistoryPosition(device: device, status: status)
            context.insert(pos)
        }
        pos.elapsed = status.elapsed
        pos.reference = status.reference
        pos.next = max(pos.next, status.first)
        pos.first = status.first
        pos.end = status.end
        try save()
        return pos
    }

    func append(_ records: [HistoryRecord], position: HistoryPosition) throws {
        for record in records {
            context.insert(EnergyMeasurement(device: position.device, generation: position.generation, record: record))
        }
        if let last = records.last { position.next = last.id + 1 }
        try save()
    }

    private func save() throws {
        do { try context.save() } catch { context.rollback(); throw error }
    }
}

enum EnergyAggregationService {
    /// Status-clock corrections can cause an overlapping transfer under a new
    /// generation. Prefer the current clock for a verified run of matching
    /// frames; preserve isolated matches, distant resets, and the raw archive.
    static func chartSamples(_ sorted: [EnergyMeasurement], positions: [HistoryPosition]) -> [EnergyMeasurement] {
        let active = Set(positions.map(\.generation))
        var omitted = Set<String>()
        for deviceRows in Dictionary(grouping: sorted, by: \.device).values {
            let timelines = Dictionary(grouping: deviceRows, by: \.generation)
            guard timelines.count > 1 else { continue }
            let ordered = timelines.keys.sorted { a, b in
                if active.contains(a) != active.contains(b) { return active.contains(a) }
                return timelines[a]!.last!.date > timelines[b]!.last!.date
            }
            var seen: [Data: [EnergyMeasurement]] = [:]
            for generation in ordered {
                let timeline = timelines[generation]!
                var neighbors: [Int: (UUID, TimeInterval, String)] = [:]
                for row in timeline {
                    for prior in seen[row.raw] ?? [] where abs(row.date.timeIntervalSince(prior.date)) <= 900 {
                        // Require a neighboring match from the same pair of generations
                        // at the same clock displacement to establish the overlap.
                        let shift = row.date.timeIntervalSince(prior.date)
                        if let previous = neighbors[row.entry - 1], previous.0 == prior.generation,
                           abs(previous.1 - shift) <= 1 {
                            omitted.insert(previous.2)
                            omitted.insert(row.key)
                        }
                        neighbors[row.entry] = (prior.generation, shift, row.key)
                    }
                }
                for row in timeline where !omitted.contains(row.key) {
                    seen[row.raw, default: []].append(row)
                }
            }
        }
        return sorted.filter { !omitted.contains($0.key) }
    }

    // Piecewise-linear estimate clipped to calendar boundaries. Reject long gaps,
    // missing records, reference markers, and samples from different epochs.
    static func estimate(_ rows: [EnergyMeasurement], during interval: DateInterval) -> (wh: Double?, covered: Double) {
        var wh = 0.0, covered = 0.0
        for (lhs, rhs) in zip(rows, rows.dropFirst()) {
            let dt = rhs.date.timeIntervalSince(lhs.date)
            guard lhs.device == rhs.device, lhs.generation == rhs.generation, lhs.entry + 1 == rhs.entry,
                  let a = lhs.watts, let b = rhs.watts, dt > 0, dt <= 900 else { continue }
            let start = max(lhs.date, interval.start).timeIntervalSince(lhs.date)
            let end = min(rhs.date, interval.end).timeIntervalSince(lhs.date)
            guard start < end else { continue }
            let mean = a + (b - a) * (start + end) / (2 * dt)
            wh += mean * (end - start) / 3600
            covered += end - start
        }
        return (covered > 0 ? wh : nil, covered)
    }
}
