import Foundation
import SwiftData

/// Where files live. The database sits in a folder with complete file protection: iOS encrypts it
/// with a key that is unavailable while the phone is locked. It is also left out of iCloud backups.
enum StoreLocation {
    static let protectedWrite: Data.WritingOptions = [.atomic, .completeFileProtection]

    static var database: URL {
        URL.applicationSupportDirectory.appendingPathComponent("Ledger", isDirectory: true)
    }

    static var store: URL { database.appendingPathComponent("ClassLedger.store") }

    /// Visible in the Files app, and over a USB cable. Only encrypted files are written here.
    static var backups: URL {
        URL.documentsDirectory.appendingPathComponent("Backups", isDirectory: true)
    }

    static var storeExists: Bool { FileManager.default.fileExists(atPath: store.path) }

    @MainActor
    static func openContainer() throws -> ModelContainer {
        let manager = FileManager.default
        try manager.createDirectory(at: database, withIntermediateDirectories: true,
                                    attributes: [.protectionKey: FileProtectionType.complete])
        var folder = database
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)

        let container = try makeContainer(ModelConfiguration(schema: schema, url: store, cloudKitDatabase: .none))
        for file in try manager.contentsOfDirectory(at: database, includingPropertiesForKeys: nil) {
            try manager.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: file.path)
        }
        return container
    }

    @MainActor
    static func makeContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        let container = try ModelContainer(for: schema, configurations: [configuration])
        // `Ledger` decides when to save, so a half-finished change is never written.
        container.mainContext.autosaveEnabled = false
        return container
    }

    static var schema: Schema { Schema(versionedSchema: SchemaV1.self) }
}
