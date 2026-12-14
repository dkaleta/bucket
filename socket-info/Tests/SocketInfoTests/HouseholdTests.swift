import Foundation
import Testing
@testable import SocketInfo

private let url = "https://netzkundenportal.tinetz.at/meters/00000000-0000-0000-0000-000000000001?contractId=00000000-0000-0000-0000-000000000002"
private let link = MeterLink(url)!
private let start = Date(timeIntervalSince1970: 0).addingTimeInterval(-3600)

@Test func meterAddress() {
    #expect(link.url.absoluteString == url)
    #expect(MeterLink(url.replacingOccurrences(of: "https:", with: "http:")) == nil)
    #expect(MeterLink(url.replacingOccurrences(of: ".at/", with: ".at.example.com/")) == nil)
    #expect(MeterLink(url.replacingOccurrences(of: "contractId=", with: "unrelated=")) == nil)
    #expect(MeterLink(url + "&token=discarded") == link)
}

@Test func consumptionSeries() throws {
    let json = """
    {"options":[{"id":"import","unit":"kWh","method":"sum"},{"id":"peak","unit":"kW","method":"max"},{"id":"export","unit":"Wh"}],
     "readings":[{"timestamp":"1969-12-31T23:00:00.000Z","value":2.5,"type":"import"},
                 {"timestamp":"1969-12-31T23:00:00Z","value":2.5,"type":"import"},
                 {"timestamp":"1970-01-01T23:00:00Z","value":0,"type":"import"},
                 {"timestamp":"1970-01-01T23:00:00Z","value":15,"type":"export"},
                 {"timestamp":"1970-01-02T23:00:00Z","value":null,"type":"import"},
                 {"timestamp":"1970-01-03T23:00:00Z","value":9,"type":"import"},
                 {"timestamp":"1970-01-01T23:00:00Z","value":77,"type":"peak"}]}
    """
    let batch = try JSONDecoder().decode(PortalBatch.self, from: Data(json.utf8))
    let series = try batch.series(in: .init(start: start, duration: 86400 * 4), now: start.addingTimeInterval(86400 * 3.5))
    #expect(series.count == 2)
    let selected = try #require(series.last)
    #expect(selected.id == "import")
    #expect(selected.values == [start: 2500, start.addingTimeInterval(86400): 0])
    #expect(series.first?.values.values.first == 15)
    var archive = HouseholdArchive(link: link, seriesID: "import", seriesName: "Import", factor: 1000)
    try archive.merge(selected)
    try archive.merge(selected)
    #expect(archive.days.count == 2)
    #expect(throws: DiagnosticError.self) { try archive.merge(series[0]) }
    let copy = try JSONDecoder().decode(HouseholdArchive.self, from: JSONEncoder().encode(archive))
    #expect(copy.days == archive.days)
}

@Test func rejectConflictingSamples() throws {
    let batch = PortalBatch(readings: [1, 2].map {
        .init(timestamp: "1970-01-01T00:00:00Z", value: $0, type: nil, unit: "Wh")
    }, options: [])
    #expect(throws: DiagnosticError.self) { try batch.series(in: .init(start: start, duration: 86400)) }
}

private func samples(_ count: Int) -> [EnergyMeasurement] {
    let generation = UUID()
    return (0...count).map {
        let reading = HistoryRecord(id: $0, date: start.addingTimeInterval(Double($0 * 600)), raw: Data(), watts: 100)
        return EnergyMeasurement(device: "test", generation: generation, record: reading)
    }
}

@Test func matchedHoursAndGaps() throws {
    var archive = HouseholdArchive(link: link, seriesID: "grid", seriesName: "Grid", factor: 1000, days: [start: 10000])
    let rows = samples(288)
    let report = HomeReport(archive: archive, rows: rows, range: .week, date: Vienna.add(.day, 1, to: start))
    #expect(report.total.count == 1)
    #expect(report.total.expected == 7)
    #expect(report.total.complete)
    #expect(abs((report.total.socket ?? 0) - 2400) < 0.001)
    #expect(abs((report.total.remainder ?? 0) - 7600) < 0.001)
    #expect(abs((report.total.share ?? 0) - 0.24) < 0.001)
    let partial = HomeReport(archive: archive, rows: samples(6), range: .day, date: start)
    #expect(!partial.total.complete)
    #expect(partial.total.covered == 3600)
    let missing = HomeReport(archive: archive, rows: [], range: .month, date: start)
    #expect(missing.total.remainder == nil)
    #expect(missing.total.share == nil)
    archive.days[start] = 90
    let invalid = HomeReport(archive: archive, rows: rows, range: .year, date: start)
    #expect(invalid.total.conflict)
    #expect(invalid.total.share == nil)
    #expect(invalid.total.remainder == nil)
}

@Test func localBoundaries() throws {
    let spring = try Date.ISO8601FormatStyle().parse("2026-03-29T12:00:00Z")
    let autumn = try Date.ISO8601FormatStyle().parse("2026-10-25T12:00:00Z")
    #expect(HomeRange.day.interval(at: spring).duration == 23 * 3600)
    #expect(HomeRange.day.interval(at: autumn).duration == 25 * 3600)
    #expect(HomeRange.week.interval(at: autumn).duration == 169 * 3600)
    #expect(HomeRange.month.interval(at: spring).duration == (31 * 24 - 1) * 3600)
}

@Test func intervalComparisonAndMissingData() throws {
    var archive = HouseholdArchive(link: link, seriesID: "grid", seriesName: "Grid", factor: 1000, days: [start: 10000])
    let series = PortalBatch.Series(id: "grid", title: "grid", factor: 1000, values: [start: 450, start.addingTimeInterval(1800): 0])
    try archive.merge(series, day: start)
    let report = HomeReport(archive: archive, rows: samples(144), range: .day, date: start)
    #expect(report.total.home == 10000)
    #expect(report.bars.count == 96)
    #expect(abs((report.bars[0].socket ?? 0) - 25) < 0.001)
    #expect(report.bars[1].home == nil)
    #expect(report.bars[1].socket == nil)
    #expect(report.bars[2].conflict)
    #expect(report.bars[2].home == 0)
    try archive.merge(.init(id: "grid", title: "grid", factor: 1000, values: [start: 9800]))
    #expect(archive.detail.isEmpty)
}

@Test func hourlyDayCombinesQuartersAndPreservesGaps() throws {
    var archive = HouseholdArchive(link: link, seriesID: "grid", seriesName: "Grid", factor: 1000, days: [start: 9000])
    let quarters = [10.0, 40, 60, 90, 30, 50, 80]
    let readings = Dictionary(uniqueKeysWithValues: quarters.enumerated().map {
        (start.addingTimeInterval(Double($0.offset * 900)), $0.element)
    })
    archive.detail[start] = .init(step: 900, readings: readings)
    let report = HomeReport(archive: archive, rows: samples(144), range: .day, date: start, hourlyDay: true)
    #expect(report.bars.count == 24)
    #expect(report.bars[0].home == 200)
    #expect(abs((report.bars[0].socket ?? 0) - 100) < 0.001)
    #expect(report.bars[0].remainder != nil)
    #expect(report.bars[1].home == nil)
    #expect(report.bars[1].socket == nil)
    #expect(report.total.home == 9000)
    #expect(archive.detail[start]?.readings == readings)

    archive.detail[start] = .init(step: 3600, readings: [start: 200, start.addingTimeInterval(3600): 0])
    let hourly = HomeReport(archive: archive, rows: [], range: .day, date: start, hourlyDay: true)
    #expect(hourly.bars.count == 24)
    #expect(hourly.bars[0].home == 200)
    #expect(hourly.bars[1].home == 0)
}

@Test func hourlyDayFollowsViennaClockChanges() throws {
    for (timestamp, hours) in [("2026-03-29T12:00:00Z", 23), ("2026-10-25T12:00:00Z", 25)] {
        let day = Vienna.calendar.startOfDay(for: try Date.ISO8601FormatStyle().parse(timestamp))
        let readings = Dictionary(uniqueKeysWithValues: (0..<(hours * 4)).map {
            (day.addingTimeInterval(Double($0 * 900)), 10.0)
        })
        var archive = HouseholdArchive(link: link, seriesID: "grid", seriesName: "Grid", factor: 1000)
        archive.detail[day] = .init(step: 900, readings: readings)
        let report = HomeReport(archive: archive, rows: [], range: .day, date: day, hourlyDay: true)
        #expect(report.bars.count == hours)
        #expect(Set(report.bars.map(\.id)).count == hours)
        #expect(report.bars.allSatisfy { $0.home == 40 })
    }
}
