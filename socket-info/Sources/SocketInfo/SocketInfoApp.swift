#if os(macOS)
import CoreData
import SwiftData
import SwiftUI

@main struct SocketInfoApp: App {
    private let store: Result<ModelContainer, Error>
    init() {
        store = Result {
            let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            let directory = support.appendingPathComponent("local.socketinfo.diagnostics", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent("Energy.store")
            let original = support.appendingPathComponent("default.store")
            // Import the first diagnostic build's archive, including its committed WAL.
            if !FileManager.default.fileExists(atPath: url.path),
               UserDefaults.standard.object(forKey: "lastSync") != nil,
               FileManager.default.fileExists(atPath: original.path) {
                let metadata = try NSPersistentStoreCoordinator.metadataForPersistentStore(ofType: NSSQLiteStoreType, at: original)
                let hashes = metadata[NSStoreModelVersionHashesKey] as? [String: Data]
                guard Set(hashes?.keys.map { $0 } ?? []) == ["EnergyMeasurement", "HistoryPosition"] else {
                    throw DiagnosticError("The diagnostic archive schema could not be identified.")
                }
                let coordinator = NSPersistentStoreCoordinator(managedObjectModel: NSManagedObjectModel())
                try coordinator.replacePersistentStore(at: url, withPersistentStoreFrom: original, type: .sqlite)
            }
            return try ModelContainer(for: EnergyMeasurement.self, HistoryPosition.self, configurations: ModelConfiguration(url: url, cloudKitDatabase: .none))
        }
    }
    var body: some Scene {
        Window("Eve Energy", id: "diagnostics") {
            switch store {
            case .success(let container): DashboardView().modelContainer(container)
            case .failure(let error): ContentUnavailableView("Could not open history archive", systemImage: "externaldrive.badge.exclamationmark", description: Text(error.localizedDescription))
            }
        }
    }
}

#endif
