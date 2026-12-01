import Foundation
import SwiftData

/// Version 1 of the store: the ledger as improve.me's V3 left it. A schema
/// change freezes these models into this enum, adds V2 and a stage.
nonisolated enum AppSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static var models: [any PersistentModel.Type] {
        [LedgerEntry.self, FinanceCategory.self, InstallmentPlan.self, RecurringTemplate.self, LedgerSettings.self]
    }
}

nonisolated enum AppMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [AppSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}

enum AppSchema {
    /// Shared with the widget, so both read the same store.
    static let appGroup = "group.com.alperenelbiz.moneytracker"

    /// `-uiTesting` swaps in an empty in-memory store so UI tests never touch
    /// real data.
    static var isUITesting: Bool {
        ProcessInfo.processInfo.arguments.contains("-uiTesting")
    }

    static let container: ModelContainer = {
        do {
            if isUITesting { return try makeContainer(inMemory: true) }
            // 0.1 kept the store in the app's own container, out of the widget's
            // reach. A failed copy keeps that store in use; the next launch tries again.
            let shared = ModelConfiguration(groupContainer: .identifier(appGroup))
            return try makeContainer(copyStore(from: ModelConfiguration().url, to: shared.url) ? shared : ModelConfiguration())
        } catch {
            fatalError("Could not open the data store: \(error)")
        }
    }()

    /// Whether the app has put the store in the App Group yet. The widget reads
    /// only then: opening it first would create an empty store there, and the
    /// app would then skip copying the old one.
    static var hasSharedStore: Bool {
        FileManager.default.fileExists(atPath: ModelConfiguration(groupContainer: .identifier(appGroup)).url.path)
    }

    static func makeContainer(inMemory: Bool) throws -> ModelContainer {
        try makeContainer(ModelConfiguration(isStoredInMemoryOnly: inMemory))
    }

    static func makeContainer(_ configuration: ModelConfiguration) throws -> ModelContainer {
        try ModelContainer(
            for: Schema(versionedSchema: AppSchemaV1.self),
            migrationPlan: AppMigrationPlan.self,
            configurations: configuration
        )
    }

    /// Copies a closed store's files to `target`, unless it already has one;
    /// the originals stay where they were, as a backup. Returns whether
    /// `target` is ready to open: copied, already there, or nothing to copy.
    /// In the widget the source is its own container, so it never copies.
    static func copyStore(from source: URL, to target: URL) -> Bool {
        let files = FileManager.default
        guard files.fileExists(atPath: source.path), !files.fileExists(atPath: target.path) else { return true }
        do {
            try files.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Unsaved pages live in -wal. The main file goes last: it marks the copy done.
            for suffix in ["-wal", "-shm", ""] {
                let from = URL(fileURLWithPath: source.path + suffix)
                let to = URL(fileURLWithPath: target.path + suffix)
                guard files.fileExists(atPath: from.path) else { continue }
                try? files.removeItem(at: to)
                try files.copyItem(at: from, to: to)
            }
            return true
        } catch {
            return false
        }
    }
}
