import Foundation

struct DiagnosticError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Data {
    var hex: String { map { String(format: "%02x", $0) }.joined() }
}

private struct Cursor {
    var bytes: [UInt8]
    var offset = 0
    var remaining: Int { bytes.count - offset }

    mutating func take(_ count: Int) throws -> [UInt8] {
        guard count <= remaining else { throw DiagnosticError("Truncated Eve payload at byte \(offset), need \(count) bytes.") }
        defer { offset += count }
        return Array(bytes[offset ..< offset + count])
    }
    mutating func number(_ width: Int) throws -> Int {
        try take(width).enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
    }
}

struct HistoryStatus {
    struct Field: Equatable { let tag, width: Int }
    let reference, offset, first, count, capacity: Int
    let elapsed: Int
    let observed: Date
    let fields: [Field]
    var end: Int { first + count } // Exclusive
}

struct HistoryRecord {
    let id: Int
    let date: Date
    let raw: Data
    var watts, volts, amps, unclassifiedConsumption: Double?
    var on: Bool?
    var isMarker = false
    var estimatedTime = false
}

enum EveHistoryDecoder {
    static func status(_ data: Data, observed: Date = .now) throws -> HistoryStatus {
        var reader = Cursor(bytes: Array(data))
        let elapsed = try reader.number(4)
        let offset = try reader.number(4)
        let reference = try reader.number(4)
        let fieldCount = try reader.number(1)
        guard fieldCount <= 7 else { throw DiagnosticError("Unsupported Eve signature with \(fieldCount) fields.") }
        var fields: [HistoryStatus.Field] = []
        for _ in 0..<fieldCount {
            let tag = try reader.number(1)
            let width = try reader.number(1)
            guard width > 0, !fields.contains(where: { $0.tag == tag }) else { throw DiagnosticError("Invalid Eve signature.") }
            fields.append(.init(tag: tag, width: width))
        }
        let count = try reader.number(2)
        let capacity = try reader.number(2)
        let first = try reader.number(4)
        _ = try reader.take(6) // Oldest relative time, trailing flags
        guard count <= capacity, first + count <= Int(UInt32.max) + 1 else {
            throw DiagnosticError("Invalid or unsupported history window \(first) + \(count) of \(capacity).")
        }
        return .init(reference: reference, offset: offset, first: first, count: count, capacity: capacity, elapsed: elapsed, observed: observed, fields: fields)
    }

    static func request(_ id: UInt32) -> Data {
        Data([1, 255] + (0..<4).map { UInt8(truncatingIfNeeded: id >> ($0 * 8)) } + [0])
    }

    static func entries(_ data: Data, status: HistoryStatus) throws -> [HistoryRecord] {
        var page = Cursor(bytes: Array(data))
        var result: [HistoryRecord] = []
        while page.remaining > 0 {
            let length = try page.number(1)
            guard length >= 10 else { throw DiagnosticError("Invalid record length \(length).") }
            let bytes = try page.take(length - 1)
            var reader = Cursor(bytes: bytes)
            let id = try reader.number(4)
            let seconds = try reader.number(4)
            let mask = try reader.number(1)
            guard status.reference != 0 || seconds <= status.elapsed else {
                throw DiagnosticError("Entry \(id) exceeds the observed relative clock.")
            }
            let date = status.reference == 0
                ? status.observed.addingTimeInterval(Double(seconds - status.elapsed))
                : Date(timeIntervalSinceReferenceDate: Double(status.reference + seconds - status.offset))
            var record = HistoryRecord(id: id, date: date, raw: Data([UInt8(length)] + bytes))
            record.estimatedTime = status.reference == 0
            if mask >= 128 {
                guard length == 21 else { throw DiagnosticError("Unknown reference record layout at entry \(id).") }
                record.isMarker = true
            } else {
                guard mask >> status.fields.count == 0 else { throw DiagnosticError("Unknown field mask at entry \(id).") }
                for (index, field) in status.fields.enumerated() where mask & (1 << index) != 0 {
                    switch field.tag {
                    case 7, 11, 12, 13:
                        guard field.width == 2 else { throw DiagnosticError("Unexpected width for tag \(field.tag).") }
                        let value = Double(Int16(bitPattern: UInt16(try reader.number(2))))
                        switch field.tag {
                        case 7: record.unclassifiedConsumption = value / 10
                        case 11: record.watts = value / 10
                        case 12: record.volts = value / 10
                        default: record.amps = value / 100
                        }
                    case 14:
                        guard field.width == 1 else { throw DiagnosticError("Unexpected socket-state width.") }
                        let state = try reader.number(1)
                        guard state <= 1 else { throw DiagnosticError("Unknown socket state \(state).") }
                        record.on = state == 1
                    default: _ = try reader.take(field.width)
                    }
                }
                guard reader.remaining == 0 else { throw DiagnosticError("Trailing bytes in entry \(id).") }
            }
            result.append(record)
        }
        return result
    }
}
