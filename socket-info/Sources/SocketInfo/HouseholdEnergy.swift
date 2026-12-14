import Foundation

struct MeterLink: Equatable, Codable {
    static let origin = "https://netzkundenportal.tinetz.at"
    let meter: UUID
    let contract: UUID

    init?(_ string: String) {
        guard let url = URLComponents(string: string.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme == "https", url.host == "netzkundenportal.tinetz.at",
              url.user == nil, url.password == nil, url.port == nil,
              url.path.hasPrefix("/meters/"),
              let meter = UUID(uuidString: String(url.path.dropFirst(8))),
              let id = url.queryItems?.first(where: { $0.name == "contractId" })?.value,
              let contract = UUID(uuidString: id) else { return nil }
        self.meter = meter
        self.contract = contract
    }

    var url: URL {
        URL(string: "\(Self.origin)/meters/\(meter.uuidString.lowercased())?contractId=\(contract.uuidString.lowercased())")!
    }
}

enum Vienna {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        return calendar
    }()

    static func label(_ date: Date, _ style: Date.FormatStyle) -> String {
        var format = style
        format.timeZone = calendar.timeZone
        return date.formatted(format)
    }

    static func add(_ unit: Calendar.Component, _ count: Int, to date: Date) -> Date {
        calendar.date(byAdding: unit, value: count, to: date)!
    }
}

struct PortalBatch: Decodable {
    struct Reading: Decodable {
        let timestamp: String
        let value: Double?
        let type: String?
        let unit: String?
    }
    struct Option: Decodable {
        let id: String
        let unit: String?
        let method: String?
        let name: String?
    }
    let readings: [Reading]
    let options: [Option]

    struct Series: Identifiable {
        let id: String
        let title: String
        let factor: Double
        let values: [Date: Double]
    }

    // Only one user-confirmed import series. Never sum different counters or export.
    func series(in window: DateInterval, step: Int? = nil, now: Date = .now) throws -> [Series] {
        let calendar = Vienna.calendar
        let groups = Dictionary(grouping: readings) { $0.type ?? "" }
        return try groups.keys.sorted().compactMap { key in
            let option = options.first { $0.id == key }
            guard (option?.method ?? "sum") == "sum" else { return nil }
            let rows = groups[key]!
            var units = Set(rows.compactMap { $0.unit?.lowercased() })
            if let unit = option?.unit { units.insert(unit.lowercased()) }
            guard units.count <= 1, ["wh", "kwh"].contains(units.first ?? "kwh") else { return nil }
            let factor = units.first == "wh" ? 1.0 : 1000.0
            var values: [Date: Double] = [:]
            for row in rows {
                guard let value = row.value, value.isFinite, value >= 0 else { continue }
                let timestamp = row.timestamp
                let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
                guard let date = (try? fractional.parse(timestamp)) ?? (try? Date.ISO8601FormatStyle().parse(timestamp)) else {
                    throw DiagnosticError("TINETZ returned an unfamiliar date format.")
                }
                let start = step == nil ? calendar.startOfDay(for: date) : date
                let end = step.map { start.addingTimeInterval(Double($0)) } ?? Vienna.add(.day, 1, to: start)
                guard start >= window.start, end <= min(window.end, now) else { continue }
                if let step, Int(date.timeIntervalSince1970) % step != 0 { continue }
                let wh = value * factor
                if let prior = values[start], prior != wh {
                    throw DiagnosticError("TINETZ returned conflicting readings for the same interval. Check the meter and series.")
                }
                values[start] = wh
            }
            guard !values.isEmpty else { return nil }
            let name = option?.name ?? (key.isEmpty ? "Consumption" : key)
            let unit = units.first == nil ? "assume kWh" : (factor == 1 ? "Wh" : "kWh")
            return Series(id: key, title: "\(name) · \(unit)", factor: factor, values: values)
        }
    }
}

struct HouseholdArchive: Codable {
    let link: MeterLink
    let seriesID: String
    let seriesName: String
    let factor: Double
    var days: [Date: Double] = [:]
    struct Detail: Codable {
        let step: Int
        let readings: [Date: Double]

        func energy(at start: Date, seconds: Int) -> Double? {
            if seconds == step { return readings[start] }
            // A partial hour would understate usage and distort the socket comparison.
            var wh = 0.0
            for offset in stride(from: 0, to: seconds, by: step) {
                guard let value = readings[start.addingTimeInterval(Double(offset))] else { return nil }
                wh += value
            }
            return wh
        }
    }
    var detail: [Date: Detail] = [:]
    var lastSync: Date?
    var backfilled = false
    var historyNote: String?

    mutating func merge(_ series: PortalBatch.Series, day: Date? = nil, step: Int = 900) throws {
        guard series.id == seriesID, series.factor == factor else {
            throw DiagnosticError("The meter series or unit changed. Verify the readings in TINETZ.")
        }
        if let day {
            detail[day] = Detail(step: step, readings: series.values)
        } else {
            for (day, wh) in series.values where days[day] != wh {
                days[day] = wh
                detail[day] = nil
            }
        }
    }
}

enum HomeRange: String, CaseIterable {
    case day = "Day", week = "7 days", month = "Month", year = "Year"

    func interval(at date: Date) -> DateInterval {
        let calendar = Vienna.calendar
        switch self {
        case .day: return calendar.dateInterval(of: .day, for: date)!
        case .week:
            let last = calendar.startOfDay(for: date)
            return DateInterval(start: Vienna.add(.day, -6, to: last), end: Vienna.add(.day, 1, to: last))
        case .month: return calendar.dateInterval(of: .month, for: date)!
        case .year: return calendar.dateInterval(of: .year, for: date)!
        }
    }

    func shifted(_ date: Date, by n: Int) -> Date {
        switch self {
        case .day, .week: Vienna.add(.day, self == .week ? n * 7 : n, to: date)
        case .month: Vienna.add(.month, n, to: interval(at: date).start)
        case .year: Vienna.add(.year, n, to: interval(at: date).start)
        }
    }

    func title(_ date: Date) -> String {
        switch self {
        case .day: Vienna.label(date, .dateTime.weekday().day().month().year())
        case .week: Vienna.label(interval(at: date).start, .dateTime.day().month()) + " – " + Vienna.label(date, .dateTime.day().month().year())
        case .month: Vienna.label(date, .dateTime.month(.wide).year())
        case .year: Vienna.label(date, .dateTime.year())
        }
    }
}

struct HomeSlice: Identifiable {
    let id: Date
    var home: Double?
    var socket: Double?
    var covered = 0.0
    var duration = 0.0
    var count = 0
    var expected = 0
    var conflict = false

    static func interval(_ interval: DateInterval, home: Double?, rows: [EnergyMeasurement], cursor: inout Int) -> HomeSlice {
        guard let home else { return HomeSlice(id: interval.start, expected: 1) }
        while cursor + 1 < rows.count && rows[cursor + 1].date <= interval.start { cursor += 1 }
        var upper = cursor
        while upper < rows.count && rows[upper].date < interval.end { upper += 1 }
        let samples = Array(rows[cursor..<min(upper + 1, rows.count)])
        let estimate = EnergyAggregationService.estimate(samples, during: interval)
        return HomeSlice(id: interval.start, home: home, socket: estimate.wh, covered: estimate.covered,
                         duration: interval.duration, count: 1, expected: 1,
                         conflict: (estimate.wh ?? 0) > home || (estimate.wh ?? 0) < 0)
    }

    var remainder: Double? {
        guard let home, let socket, !conflict else { return nil }
        return home - socket
    }
    var share: Double? {
        guard let home, home > 0, let socket, !conflict else { return nil }
        return socket / home
    }
    var complete: Bool { duration > 0 && covered >= duration - 0.5 }

    static func sum(_ slices: [HomeSlice], start: Date) -> HomeSlice {
        var result = HomeSlice(id: start)
        for slice in slices {
            result.expected += slice.expected
            guard let wh = slice.home else { continue }
            result.home = (result.home ?? 0) + wh
            if let socket = slice.socket { result.socket = (result.socket ?? 0) + socket }
            result.duration += slice.duration
            result.covered += slice.covered
            result.count += slice.count
            result.conflict = result.conflict || slice.conflict
        }
        return result
    }
}

struct HomeReport {
    let total: HomeSlice
    let bars: [HomeSlice]
    let detailed: Bool

    init(archive: HouseholdArchive, rows: [EnergyMeasurement], range: HomeRange, date: Date,
         hourlyDay: Bool = false, now: Date = .now) {
        let window = range.interval(at: date)
        let calendar = Vienna.calendar
        let detail = range == .day ? archive.detail[window.start] : nil
        detailed = detail != nil
        let end = min(window.end, calendar.startOfDay(for: now))
        var cursor = 0
        var days: [HomeSlice] = []
        var start = window.start
        while start < end {
            let next = Vienna.add(.day, 1, to: start)
            days.append(.interval(.init(start: start, end: next), home: archive.days[start], rows: rows, cursor: &cursor))
            start = next
        }
        total = .sum(days, start: window.start)
        if let detail, [900, 3600].contains(detail.step) {
            // Keep the daily total authoritative even if some fine intervals are missing.
            cursor = 0
            let seconds = hourlyDay ? 3600 : detail.step
            let step = Double(seconds)
            bars = (0..<Int(window.duration / step)).map { index in
                let time = window.start.addingTimeInterval(Double(index) * step)
                let value = detail.energy(at: time, seconds: seconds)
                return .interval(.init(start: time, duration: step), home: value, rows: rows, cursor: &cursor)
            }
        } else if range == .year {
            let months = Dictionary(grouping: days) { calendar.dateInterval(of: .month, for: $0.id)!.start }
            bars = months.keys.sorted().map { .sum(months[$0]!, start: $0) }
        } else { bars = days }
    }
}
