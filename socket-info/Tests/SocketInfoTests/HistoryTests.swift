import Matter
import Foundation
import SwiftData
import Testing
@testable import SocketInfo

// These two Base64 values come from the public 20ECL1301 firmware 3.5.0
// diagnostic attached to home-assistant/core#142747. Other buffers are synthetic.
private let capturedStatus = Data(base64Encoded: "Or5AAAAAAAAAAAAABgsCDAINAgcCDgEBAmAPABAADAAA4rkcAAEBAA==")!
private let capturedPage = Data(base64Encoded: "EgEMAAA6vBwADwAA7QgAAAAA")!

@Test func publishedEUFirmwareCapture() throws {
    let observed = Date(timeIntervalSince1970: 1_744_000_000)
    let status = try EveHistoryDecoder.status(capturedStatus, observed: observed)
    #expect(status.first == 3072)
    #expect(status.count == 3936)
    #expect(status.capacity == 4096)
    let rows = try EveHistoryDecoder.entries(capturedPage, status: status)
    let row = try #require(rows.first)
    #expect(row.id == 3073)
    #expect(row.volts == 228.5)
    #expect(row.watts == 0)
    #expect(row.amps == 0)
    #expect(row.on == nil)
    #expect(row.estimatedTime)
    #expect(row.date == observed.addingTimeInterval(Double(0x1cbc3a - 0x40be3a)))
}

private func little(_ n: Int, _ count: Int) -> [UInt8] {
    (0..<count).map { UInt8(truncatingIfNeeded: n >> ($0 * 8)) }
}
private func window(_ first: Int, _ count: Int, reference: Int = 400) -> Data {
    var bytes = little(1000, 4)
    bytes += little(10, 4)
    bytes += little(reference, 4)
    bytes += [1, 11, 2]
    bytes += little(count, 2) + little(10, 2)
    bytes += little(first, 4) + [0, 0, 0, 0, 1, 0]
    return Data(bytes)
}
private func sample(_ id: Int, seconds: Int = 500, watts: Int = 180) -> Data {
    Data([12] + little(id, 4) + little(seconds, 4) + [1] + little(watts * 10, 2))
}
@Test func binaryAndTime() throws {
    let status = try EveHistoryDecoder.status(window(40, 4))
    #expect(EveHistoryDecoder.request(0x12345678) == Data([1, 255, 0x78, 0x56, 0x34, 0x12, 0]))
    let rows = try EveHistoryDecoder.entries(sample(40) + sample(41), status: status)
    #expect(rows.map(\.id) == [40, 41])
    #expect(rows[0].watts == 180)
    #expect(rows[0].date.timeIntervalSinceReferenceDate == 890)
    #expect(!rows[0].estimatedTime)
    for length in 1..<12 {
        #expect(throws: DiagnosticError.self) { try EveHistoryDecoder.entries(sample(40).prefix(length), status: status) }
    }
    #expect(throws: DiagnosticError.self) { try EveHistoryDecoder.entries(Data([0]), status: status) }
    #expect(throws: DiagnosticError.self) { try EveHistoryDecoder.status(capturedStatus.prefix(18)) }
    var invalid = sample(40)
    invalid[9] = 4
    #expect(throws: DiagnosticError.self) { try EveHistoryDecoder.entries(invalid, status: status) }
}

@MainActor @Test func interruptedTransferResumeRolloverAndReset() async throws {
    let config = ModelConfiguration(isStoredInMemoryOnly: true)
    let db = try ModelContainer(for: EnergyMeasurement.self, HistoryPosition.self, configurations: config)
    let context = db.mainContext
    let service = EveHistoryService(repository: .init(context: context), log: { _ in })
    var requests: [Int] = []
    func sync(_ status: Data, _ pages: [Data]) async throws {
        var index = 0
        try await service.download(device: "test-socket", statusData: status, request: { requests.append($0) }, readPage: {
            guard index < pages.count else { throw DiagnosticError("Synthetic interruption") }
            defer { index += 1 }
            return pages[index]
        })
    }
    await #expect(throws: DiagnosticError.self) { try await sync(window(40, 4), [sample(40), sample(42)]) }
    try await sync(window(40, 4), [sample(40) + sample(41), sample(42) + sample(43)])
    try await sync(window(40, 4), [])
    #expect(requests == [40, 41])
    await #expect(throws: DiagnosticError.self) { try await sync(window(41, 4), [Data()]) }
    try await sync(window(49, 2), [sample(49) + sample(50)])
    try await sync(window(40, 1, reference: 600), [sample(40)])
    #expect(requests == [40, 41, 44, 49, 40])
    let rows = try context.fetch(FetchDescriptor<EnergyMeasurement>())
    #expect(rows.count == 7)
    #expect(Set(rows.map(\.generation)).count == 2)
    #expect(rows.filter { $0.entry == 40 }.count == 2)
}

@Test func integrationClipsAndShowsUnknownCoverage() throws {
    let status = try EveHistoryDecoder.status(window(1, 4))
    let frames = sample(1, seconds: 100, watts: 0) + sample(2, seconds: 700, watts: 120) + sample(3, seconds: 1800)
    let generation = UUID()
    let rows = try EveHistoryDecoder.entries(frames, status: status).map {
        EnergyMeasurement(device: "test-socket", generation: generation, record: $0)
    }
    let lower = rows[0].date.addingTimeInterval(300)
    let result = EnergyAggregationService.estimate(rows, during: DateInterval(start: lower, end: rows[2].date))
    #expect(result.wh == 7.5)
    #expect(result.covered == 300)
    rows[1].watts = nil
    #expect(EnergyAggregationService.estimate(rows, during: DateInterval(start: lower, end: rows[2].date)).wh == nil)
}

@Test func localCalendarHandlesClockChanges() throws {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = try #require(TimeZone(identifier: "Europe/Vienna"))
    for (month, day, hours) in [(3, 30, 23), (10, 26, 25)] {
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)))
        let series = try #require(EnergyAggregationService.allBuckets([], now: noon, calendar: calendar)[.yesterday])
        #expect(series.count == hours)
        #expect(Set(series.map(\.id)).count == hours)
        #expect(series.allSatisfy { $0.wh == nil && $0.covered == 0 })
    }
}

@Test func standardAndVendorLiveUnits() {
    #expect(LiveMetric.voltage.decode([MTRValueKey: 231450], standard: true) == 231.45)
    #expect(LiveMetric.current.decode([MTRValueKey: 125], standard: true) == 0.125)
    #expect(LiveMetric.power.decode([MTRValueKey: 250], standard: true) == 0.25)
    #expect(LiveMetric.power.decode([MTRValueKey: 14.5], standard: false) == 14.5)
    let energy: [String: Any] = [MTRValueKey: [[MTRContextTagKey: 0, MTRDataKey: [MTRValueKey: 2_500_000]]]]
    #expect(LiveMetric.total.decode(energy, standard: true) == 2.5)
    #expect(LiveMetric.total.decode([MTRTypeKey: MTRNullValueType], standard: true) == nil)
}

@Test func shiftedReplayKeepsCurrentTimelineAndRestoresCoverage() throws {
    let status = try EveHistoryDecoder.status(window(40, 4))
    let position = HistoryPosition(device: "test-socket", status: status)
    let old = UUID()
    func row(_ id: Int, shift: Int, generation: UUID) throws -> EnergyMeasurement {
        let data = sample(id, seconds: (id - 40) * 600, watts: 21)
        let record = try #require(EveHistoryDecoder.entries(data, status: status).first)
        let row = EnergyMeasurement(device: position.device, generation: generation, record: record)
        row.date.addTimeInterval(Double(shift))
        return row
    }
    let previous = try (40...43).map { try row($0, shift: 0, generation: old) }
    let active = try (41...43).map { try row($0, shift: 487, generation: position.generation) }
    let stored = (previous + active).sorted { $0.date < $1.date }
    let samples = EnergyAggregationService.chartSamples(stored, positions: [position])
    #expect(samples.map(\.entry) == [40, 41, 42, 43])
    #expect(samples.last?.generation == position.generation)
    let result = EnergyAggregationService.estimate(samples, during: DateInterval(start: previous[0].date, end: active[2].date))
    #expect(result.covered == 1200)
    #expect(result.wh == 7)
    let isolated = EnergyAggregationService.chartSamples([previous[1], active[0]], positions: [position])
    #expect(isolated.count == 2)
}

@Test func localElectricityEstimateAndOverride() throws {
    let local = try #require(ElectricityPrice.configured(""))
    #expect(abs(local.euros(forWh: 1000) - 0.211476) < 0.0000001)
    #expect(abs(local.euros(forWh: 71) - 0.015014796) < 0.0000001)
    #expect(local.euros(forWh: 0) == 0)
    #expect(ElectricityPrice.configured("0,25")?.euros(forWh: 4) == 0.001)
    #expect(ElectricityPrice.configured("-1") == nil)
    #expect(ElectricityPrice.configured("oops") == nil)
}
