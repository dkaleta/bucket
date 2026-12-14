import CryptoKit
import Foundation
import Testing
@testable import SocketInfo

@Test func encryptedSnapshotKeepsSamplesAndRejectsOtherKeys() throws {
    let time = Date(timeIntervalSinceReferenceDate: 700_000_000)
    let generation = UUID()
    let record = HistoryRecord(id: 19, date: time, raw: Data([1, 2, 3]), watts: 18.1, volts: 231, amps: 0.1, on: true)
    let row = EnergyMeasurement(device: "fabric-1/node-2", generation: generation, record: record)
    let snapshot = EnergySnapshot(price: "0.29", archive: nil, samples: [.init(row)], firmware: "3.5")
    let key = SymmetricKey(size: .bits256)
    let data = try snapshot.packed()
    let blob = try EnergySnapshot.seal(data, key: key)
    let copy = try EnergySnapshot.open(blob, key: key)
    #expect(copy.price == snapshot.price)
    #expect(copy.firmware == "3.5")
    let sample = try #require(copy.samples.first?.measurement())
    #expect(sample.date == time && sample.generation == generation)
    #expect(sample.entry == 19 && sample.watts == 18.1 && sample.volts == 231 && sample.on == true)
    #expect(sample.device == "mac-socket")
    #expect(sample.raw.isEmpty)
    #expect(throws: Error.self) { try EnergySnapshot.open(blob, key: SymmetricKey(size: .bits256)) }
    var changed = blob
    changed[changed.count - 1] ^= 0x80
    #expect(throws: Error.self) { try EnergySnapshot.open(changed, key: key) }
}

@Test func snapshotRestoresHouseholdAndIntervalTotals() throws {
    let day = Date(timeIntervalSinceReferenceDate: 700_000_000)
    let id = UUID().uuidString
    let link = try #require(MeterLink("https://netzkundenportal.tinetz.at/meters/\(id)?contractId=\(UUID().uuidString)"))
    var archive = HouseholdArchive(link: link, seriesID: "grid", seriesName: "Import", factor: 1000, days: [day: 7200])
    archive.detail[day] = .init(step: 900, readings: [day: 30])
    let snapshot = EnergySnapshot(price: "", archive: archive, samples: [], firmware: "—")
    let copy = try EnergySnapshot.unpack(snapshot.packed())
    #expect(copy.archive?.days[day] == 7200)
    #expect(copy.archive?.link == link)
    #expect(copy.archive?.detail[day]?.readings[day] == 30)
    #expect(throws: Error.self) { try EnergySnapshot.unpack(Data([0, 1, 2])) }
}
