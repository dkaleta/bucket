import SwiftUI
import WebKit

@MainActor @Observable final class TinetzPortal {
    private static let folder = URL.applicationSupportDirectory.appending(path: "local.socketinfo.diagnostics")
    private static let cache = folder.appending(path: "Tinetz.json")
    private static let preference = folder.appending(path: "MeterLink.txt")
    private static let pausedKey = "TinetzDisconnected"
    private static let rejectedKey = "TinetzRejectedLogin"
    private var api = TinetzAPI()
    private var task: Task<Void, Never>?
    private var pending: TinetzLogin?
    private(set) var archive: HouseholdArchive?
    private(set) var choices: [PortalBatch.Series] = []
    private(set) var status = ""
    private(set) var error: String?
    private(set) var busy = false
    private(set) var link: MeterLink?
    private(set) var savedEmail: String?
    private(set) var needsLogin = false
    var presenting = false
    var linkText = ""

    init() {
        do {
            if FileManager.default.fileExists(atPath: Self.cache.path) {
                archive = try JSONDecoder().decode(HouseholdArchive.self, from: Data(contentsOf: Self.cache))
            }
            link = archive?.link ?? (try? String(contentsOf: Self.preference, encoding: .utf8)).flatMap(MeterLink.init)
            linkText = link?.url.absoluteString ?? ""
        } catch { self.error = "Could not read the TINETZ archive. Check the file in Application Support." }
    }

    private func save(_ value: HouseholdArchive) throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(value)
        let temporary = Self.folder.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: temporary) }
        guard FileManager.default.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]),
              rename(temporary.path, Self.cache.path) == 0 else {
            throw DiagnosticError("Couldn’t save TINETZ readings on this device.")
        }
        archive = value
    }

    func connect() {
        guard !busy else { return }
        error = nil
        do {
            if let login = try TinetzKeychain.read() {
                savedEmail = login.email
                if link == nil { linkText = login.link.url.absoluteString }
            }
        } catch { self.error = error.localizedDescription }
        presenting = true
    }

    func signIn(email: String, password: String) {
        guard !busy, let meter = archive?.link ?? MeterLink(linkText) else { return }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !address.isEmpty, !password.isEmpty else { return }
        start(TinetzLogin(email: address, password: password, link: meter, seriesID: archive?.seriesID), replacing: true)
    }

    func useSaved() {
        UserDefaults.standard.removeObject(forKey: Self.pausedKey)
        sync()
    }

    /// Check for a newly arrived iCloud Keychain item while the app stays open.
    func checkLoginChange() {
        guard !busy, !presenting, !UserDefaults.standard.bool(forKey: Self.pausedKey),
              let current = try? TinetzKeychain.read(), current.revision != lastAttempt else { return }
        sync()
    }

    private var lastAttempt: UUID?

    func sync(day: Date? = nil, full: Bool = false) {
        guard !busy, !UserDefaults.standard.bool(forKey: Self.pausedKey) else { return }
        do {
            guard let login = try TinetzKeychain.read() else {
                savedEmail = nil
                lastAttempt = nil
                needsLogin = true
                if archive != nil { error = "Sign in once to enable automatic TINETZ updates." }
                return
            }
            savedEmail = login.email
            lastAttempt = login.revision
            guard archive == nil || archive?.link == login.link else {
                throw DiagnosticError("The saved login is for a different meter. Disconnect this meter before switching.")
            }
            guard login.revision.uuidString != UserDefaults.standard.string(forKey: Self.rejectedKey) else {
                throw TinetzAuthError.rejected
            }
            start(login, day: day, full: full)
        } catch { report(error) }
    }

    func cancel() {
        task?.cancel()
        task = nil
        pending = nil
        busy = false
        status = ""
        choices = []
    }

    private func report(_ failure: Error) {
        switch failure {
        case TinetzAuthError.rejected:
            needsLogin = true
            error = "TINETZ rejected this login. Check your email and password."
        case TinetzAuthError.challenge:
            needsLogin = true
            error = "TINETZ requires extra verification. Check your account in the TINETZ portal."
        case is DecodingError: error = "TINETZ returned an unfamiliar response. Try again later."
        default: error = (failure as? DiagnosticError)?.message ?? "Couldn’t reach TINETZ. Check your connection and try again."
        }
    }

    private func start(_ login: TinetzLogin, day: Date? = nil, full: Bool = false, replacing: Bool = false) {
        cancel()
        link = login.link
        linkText = login.link.url.absoluteString
        error = nil
        busy = true
        status = "Connecting to TINETZ…"
        task = Task {
            do {
                let metadata = try await api.metadata(login)
                try Task.checkCancellation()
                if let day {
                    try await loadDetail(login, metadata, day)
                } else {
                    try await loadHistory(login, metadata, full: full, replacing: replacing)
                }
                try Task.checkCancellation()
                busy = false
                if choices.isEmpty {
                    presenting = false
                    cancel()
                }
            } catch where Task.isCancelled { return }
            catch {
                if !replacing, error is TinetzAuthError {
                    UserDefaults.standard.set(login.revision.uuidString, forKey: Self.rejectedKey)
                }
                cancel()
                report(error)
            }
        }
    }

    private func accept(_ login: TinetzLogin) throws {
        try TinetzKeychain.save(login)
        UserDefaults.standard.removeObject(forKey: Self.pausedKey)
        UserDefaults.standard.removeObject(forKey: Self.rejectedKey)
        lastAttempt = login.revision
        savedEmail = login.email
        needsLogin = false
        Self.clearLegacySession()
    }

    // Only the old, dedicated WebKit store. Never touch Safari or another app's data.
    private static func clearLegacySession() {
        guard !UserDefaults.standard.bool(forKey: "TinetzWebKitCleared") else { return }
        Task {
            let store = WKWebsiteDataStore(forIdentifier: UUID(uuidString: "B173706B-89A0-46D1-9CE6-BB3354377F07")!)
            await store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
            UserDefaults.standard.set(true, forKey: "TinetzWebKitCleared")
        }
    }

    private func loadDetail(_ login: TinetzLogin, _ metadata: TinetzAPI.Metadata, _ day: Date) async throws {
        guard var value = archive else { return }
        status = "Loading the day’s readings…"
        let step = metadata.intervals.contains("PT1H") && !metadata.intervals.contains("PT15M") ? 3600 : 900
        let window = HomeRange.day.interval(at: day)
        let series = try await api.read(login, metadata: metadata, window: window, step: step)
        try Task.checkCancellation()
        guard let selected = series.first(where: { $0.id == value.seriesID }) else {
            throw DiagnosticError("No interval readings for this day. Your meter may only report daily totals.")
        }
        try value.merge(selected, day: window.start, step: step)
        try save(value)
    }

    private func loadHistory(_ login: TinetzLogin, _ metadata: TinetzAPI.Metadata, full: Bool, replacing: Bool) async throws {
        let now = Date.now
        let month = HomeRange.month.interval(at: now).start
        let months = full || archive?.backfilled != true ? 13 : 2
        var fetched = false
        var historyNote: String?
        for index in 0..<months {
            let start = Vienna.add(.month, -index, to: month)
            if start == Vienna.calendar.startOfDay(for: now) { continue }
            status = "Reading \(HomeRange.month.title(start))…"
            let series: [PortalBatch.Series]
            do {
                series = try await api.read(login, metadata: metadata, window: HomeRange.month.interval(at: start))
                try Task.checkCancellation()
            } catch where fetched && index >= 2 && !Task.isCancelled && !(error is TinetzAuthError) {
                historyNote = "Older history stopped at \(HomeRange.month.title(start)). Use Reload 13 months to retry."
                break
            }
            if series.isEmpty { continue }
            guard let selected = series.first(where: { $0.id == (archive?.seriesID ?? login.seriesID) }) else {
                guard archive == nil, replacing else {
                    throw DiagnosticError("Couldn’t match your TINETZ series. Check the meter in Settings.")
                }
                choices = series
                pending = login
                status = "Choose grid imports."
                return
            }
            var value = archive ?? HouseholdArchive(link: login.link, seriesID: selected.id, seriesName: selected.title, factor: selected.factor)
            try value.merge(selected)
            if !fetched {
                if replacing { try accept(login) }
                needsLogin = false
            }
            try save(value)
            fetched = true
        }
        guard fetched, var value = archive else {
            throw DiagnosticError("No daily readings available. Check the meter and contract in TINETZ.")
        }
        value.lastSync = .now
        value.backfilled = true
        if months > 2 { value.historyNote = historyNote }
        try save(value)
    }

    func confirm(_ series: PortalBatch.Series) {
        guard var login = pending, archive == nil else { return }
        do {
            login.seriesID = series.id
            try accept(login)
            try save(HouseholdArchive(link: login.link, seriesID: series.id, seriesName: series.title, factor: series.factor, days: series.values))
            presenting = false
            cancel()
            sync()
        } catch { report(error) }
    }

    func disconnect(everywhere: Bool = false) {
        cancel()
        do {
            if everywhere { try TinetzKeychain.remove() }
            UserDefaults.standard.set(true, forKey: Self.pausedKey)
            api = TinetzAPI()
            Self.clearLegacySession()
            for url in [Self.cache, Self.preference] where FileManager.default.fileExists(atPath: url.path) {
                try FileManager.default.removeItem(at: url)
            }
            archive = nil
            link = nil
            linkText = ""
            savedEmail = nil
            lastAttempt = nil
            needsLogin = true
            error = nil
        } catch { report(error) }
    }
}
