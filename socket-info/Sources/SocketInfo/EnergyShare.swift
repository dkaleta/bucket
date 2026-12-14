import CryptoKit
import Foundation
import Security
import SwiftUI

/// A read-only replica. Never include Matter fabric keys, web sessions or history cursors.
struct EnergySnapshot: Codable {
    struct Sample: Codable {
        let generation: UUID
        let entry: Int
        let date: Date
        let watts: Double?
        let volts: Double?
        let amps: Double?
        let on: Bool?
        let marker: Bool
        let estimated: Bool

        init(_ row: EnergyMeasurement) {
            generation = row.generation
            entry = row.entry
            date = row.date
            watts = row.watts
            volts = row.volts
            amps = row.amps
            on = row.on
            marker = row.marker
            estimated = row.estimatedTime
        }

        func measurement() -> EnergyMeasurement {
            let frame = HistoryRecord(id: entry, date: date, raw: Data(), watts: watts, volts: volts,
                                      amps: amps, on: on, isMarker: marker, estimatedTime: estimated)
            return EnergyMeasurement(device: "mac-socket", generation: generation, record: frame)
        }
    }

    var created = Date.now
    let price: String
    var archive: HouseholdArchive?
    var samples: [Sample]
    let firmware: String

    func packed() throws -> Data {
        try (JSONEncoder().encode(self) as NSData).compressed(using: .lzfse) as Data
    }

    static func unpack(_ data: Data) throws -> Self {
        let bytes = try (data as NSData).decompressed(using: .lzfse) as Data
        return try JSONDecoder().decode(Self.self, from: bytes)
    }

    static func seal(_ data: Data, key: SymmetricKey) throws -> Data {
        guard let combined = try AES.GCM.seal(data, using: key).combined else {
            throw DiagnosticError("Couldn’t encrypt the readings.")
        }
        return combined
    }

    static func open(_ data: Data, key: SymmetricKey) throws -> Self {
        try unpack(AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key))
    }
}

#if !SWIFT_PACKAGE
@MainActor @Observable final class EnergyShare {
    static let record = "energy.snapshot.v1"
    private let cloud = NSUbiquitousKeyValueStore.default
    private(set) var status = "Checking iCloud…"
    private(set) var failure: String?
    private(set) var updated: Date?
    static let transferName = "EnergyTransfer.lzfse"

    private func key(create: Bool) throws -> SymmetricKey {
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword,
            kSecAttrService: "local.socketinfo.energy-share",
            kSecAttrAccount: "reading-key-v1",
            kSecAttrSynchronizable: true,
            kSecUseDataProtectionKeychain: true
        ]
        var search = query
        search[kSecReturnData] = true
        var item: CFTypeRef?
        let found = SecItemCopyMatching(search as CFDictionary, &item)
        if found == errSecSuccess, let data = item as? Data, data.count == 32 { return SymmetricKey(data: data) }
        guard found == errSecItemNotFound else {
            throw DiagnosticError("Keychain unavailable (\(found)). Unlock this device and retry.")
        }
        guard create else { throw DiagnosticError("Waiting for the encryption key. Check iCloud Passwords & Keychain on both devices.") }
        let fresh = SymmetricKey(size: .bits256)
        var addition = query
        addition[kSecValueData] = fresh.withUnsafeBytes { Data($0) }
        addition[kSecAttrAccessible] = kSecAttrAccessibleWhenUnlocked
        addition[kSecAttrLabel] = "Energy readings · iCloud sync"
        let result = SecItemAdd(addition as CFDictionary, nil)
        if result == errSecDuplicateItem { return try key(create: false) }
        guard result == errSecSuccess else { throw DiagnosticError("Couldn’t save the sync key (\(result)).") }
        return fresh
    }

    #if os(macOS)
    private var preparedTransfer = false

    func publish(model: DashboardViewModel, price: String) {
        guard !model.rows.isEmpty else { return }
        defer {
            if ProcessInfo.processInfo.arguments.contains("--prepare-mobile-import") {
                print("Mobile sharing: " + (failure ?? status))
            }
        }
        var snapshot = EnergySnapshot(price: price, archive: nil,
                                      samples: model.rows.suffix(55_000).map(EnergySnapshot.Sample.init), firmware: model.firmware)
        do {
            // Reserve room below the 1 MB per-app iCloud key-value quota.
            var payload = try snapshot.packed()
            while payload.count > 900_000 && snapshot.samples.count > 4000 {
                snapshot.samples.removeFirst(snapshot.samples.count / 4)
                payload = try snapshot.packed()
            }
            guard payload.count <= 900_000 else { throw DiagnosticError("Too many readings for iCloud sync.") }
            if !preparedTransfer && ProcessInfo.processInfo.arguments.contains("--prepare-mobile-import") {
                let url = URL.applicationSupportDirectory.appending(path: "local.socketinfo.diagnostics").appending(path: Self.transferName)
                guard FileManager.default.createFile(atPath: url.path, contents: payload, attributes: [.posixPermissions: 0o600])
                    else { throw DiagnosticError("Couldn’t prepare the initial device transfer.") }
                preparedTransfer = true
            }
            guard UserDefaults.standard.object(forKey: "publishEnergy") as? Bool ?? true else {
                status = "Sharing paused"
                return
            }
            guard FileManager.default.ubiquityIdentityToken != nil else { throw DiagnosticError("Sign in to iCloud and enable iCloud Drive.") }
            let secret = try key(create: cloud.data(forKey: Self.record) == nil)
            let ciphertext = try EnergySnapshot.seal(payload, key: secret)
            cloud.set(ciphertext, forKey: Self.record)
            cloud.synchronize()
            failure = nil
            updated = snapshot.created
            status = "Encrypted update prepared " + snapshot.created.formatted()
        } catch { failure = error.localizedDescription }
    }

    func pause() {
        cloud.removeObject(forKey: Self.record)
        cloud.synchronize()
        status = "Sharing paused"
        failure = nil
    }
    #else
    private static let local = URL.applicationSupportDirectory.appending(path: "EnergyCache.lzfse")
    private(set) var snapshot: EnergySnapshot?
    private(set) var rows: [EnergyMeasurement] = []
    private(set) var buckets: [ChartRange: [EnergyBucket]] = [:]
    private var previous: Data?

    private func use(_ update: EnergySnapshot) {
        snapshot = update
        updated = update.created
        rows = update.samples.map { $0.measurement() }
        buckets = EnergyAggregationService.allBuckets(rows, now: .now, calendar: Vienna.calendar)
    }

    func receive() {
        do {
            let transfer = URL.documentsDirectory.appending(path: Self.transferName)
            if snapshot == nil, let data = try? Data(contentsOf: Self.local) {
                if let saved = try? EnergySnapshot.unpack(data) { use(saved) }
            }
            if FileManager.default.fileExists(atPath: transfer.path) {
                let data = try Data(contentsOf: transfer)
                let update = try EnergySnapshot.unpack(data)
                if update.created > (updated ?? .distantPast) {
                    try data.write(to: Self.local, options: [.atomic, .completeFileProtection])
                    use(update)
                }
                try FileManager.default.removeItem(at: transfer)
            }
            failure = nil
            cloud.synchronize()
            guard let ciphertext = cloud.data(forKey: Self.record) else {
                status = "Waiting for a Mac update"
                return
            }
            guard ciphertext != previous else { return }
            let incoming = try EnergySnapshot.open(ciphertext, key: key(create: false))
            if incoming.created >= (updated ?? .distantPast) {
                try incoming.packed().write(to: Self.local, options: [.atomic, .completeFileProtection])
                use(incoming)
            }
            previous = ciphertext
            status = "Connected via iCloud Keychain"
            UserDefaults.standard.set(incoming.created, forKey: "lastVerifiedCloudUpdate")
        } catch { failure = (error as? DiagnosticError)?.message ?? "Couldn’t read this update. Your saved readings are still available." }
    }

    func clear() throws {
        if FileManager.default.fileExists(atPath: Self.local.path) { try FileManager.default.removeItem(at: Self.local) }
        snapshot = nil
        updated = nil
        previous = nil
        rows = []
        buckets = [:]
        status = "Sharing paused"
        failure = nil
    }
    #endif
}
#endif
