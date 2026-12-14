import Foundation

enum ChartRange: String, CaseIterable, Identifiable {
    case today = "Today", yesterday = "Yesterday", week = "7 days", fortnight = "15 days", all = "All time"
    var id: Self { self }
    var hourly: Bool { self == .today || self == .yesterday }
}

struct EnergyBucket: Identifiable {
    let interval: DateInterval
    let wh: Double?
    let covered: Double
    var id: Date { interval.start }
}

extension EnergyAggregationService {
    static func allBuckets(_ rows: [EnergyMeasurement], now: Date, calendar: Calendar) -> [ChartRange: [EnergyBucket]] {
        guard let today = calendar.dateInterval(of: .day, for: now),
              let previous = calendar.date(byAdding: .day, value: -1, to: today.start) else { return [:] }
        let first = min(rows.first?.date ?? today.start, previous)
        func buckets(from start: Date, to end: Date, by component: Calendar.Component) -> [EnergyBucket] {
            var lower = 0
            var date = start
            var result: [EnergyBucket] = []
            while date < end, let step = calendar.dateInterval(of: component, for: date), step.end > date {
                let interval = DateInterval(start: date, end: min(end, step.end))
                while lower + 1 < rows.count && rows[lower + 1].date <= date { lower += 1 }
                var upper = lower
                while upper < rows.count && rows[upper].date < interval.end { upper += 1 }
                let slice = rows[lower..<min(upper + 1, rows.count)]
                let estimate = estimate(Array(slice), during: interval)
                result.append(.init(interval: interval, wh: estimate.wh, covered: estimate.covered))
                date = step.end
            }
            return result
        }
        let chartStart = calendar.date(byAdding: .day, value: -14, to: today.start)!
        let days = buckets(from: min(chartStart, calendar.startOfDay(for: first)), to: now, by: .day)
        return [.today: buckets(from: today.start, to: now, by: .hour),
                .yesterday: buckets(from: previous, to: today.start, by: .hour),
                .all: days.filter { $0.interval.end > first },
                .week: Array(days.suffix(7)), .fortnight: Array(days.suffix(15))]
    }
}
