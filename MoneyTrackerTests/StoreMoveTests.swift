import Foundation
import SwiftData
import Testing
@testable import MoneyTracker

/// The 0.1 → 0.2 move of the store into the App Group, on real store files.
@MainActor
struct StoreMoveTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    var source: URL { folder.appendingPathComponent("app/default.store") }
    var target: URL { folder.appendingPathComponent("group/Library/Application Support/default.store") }

    /// A store with one category, saved and closed, the way 0.1 left it.
    private func writeOldStore() throws {
        try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        let container = try AppSchema.makeContainer(ModelConfiguration(url: source))
        try FinanceStore(context: container.mainContext, today: testToday).addCategory(name: "Market", kind: .expense, group: "Günlük")
    }

    @Test func copiesTheStoreWithItsData() throws {
        try writeOldStore()
        #expect(AppSchema.copyStore(from: source, to: target))
        let container = try AppSchema.makeContainer(ModelConfiguration(url: target))
        #expect(try FinanceStore(context: container.mainContext, today: testToday).allCategories().map(\.name) == ["Market"])
        #expect(FileManager.default.fileExists(atPath: source.path), "the original stays as a backup")
    }

    @Test func leavesAnExistingTargetAlone() throws {
        try writeOldStore()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("newer".utf8).write(to: target)
        #expect(AppSchema.copyStore(from: source, to: target))
        #expect(try Data(contentsOf: target) == Data("newer".utf8))
    }

    @Test func freshInstallHasNothingToCopy() {
        #expect(AppSchema.copyStore(from: source, to: target))
        #expect(!FileManager.default.fileExists(atPath: target.path))
    }
}
