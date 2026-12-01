import Foundation
import SwiftData
import Testing
@testable import MoneyTracker

/// Runs against `Fixtures/finance-sample.json`, a made-up workbook export:
/// two months of salary and rent, a three-part installment plan, one blank
/// amount, two spellings of a description, a shared meal two friends paid
/// back and a book one friend paid back.
@MainActor
struct FinanceBackupTests {
    let container: ModelContainer
    let context: ModelContext
    var service: FinanceBackupService { FinanceBackupService(context: context, today: testToday) }
    var store: FinanceStore { FinanceStore(context: context, today: testToday) }
    let september = Month(year: 2026, month: 9)

    init() throws {
        container = try AppSchema.makeContainer(inMemory: true)
        context = container.mainContext
    }

    @discardableResult
    private func importSample(into context: ModelContext? = nil, _ choices: (FinanceImportPlan) -> FinanceImportPlan.Choices = { _ in .init() }) throws -> FinanceImportPlan {
        let service = FinanceBackupService(context: context ?? self.context, today: testToday)
        let plan = try service.plan(FinanceBackupService.decode(fixtureData("finance-sample")))
        try service.apply(plan, choices: choices(plan))
        return plan
    }

    @Test func importsTheSheetAsItWas() throws {
        let plan = try importSample()
        #expect(plan.newEntries.count == 14)
        #expect(plan.newCategoryCount == 9)
        let ledger = try store.ledger()
        #expect(ledger.startingBalance == 1_000_00)
        #expect(ledger.total(.income, in: september) == 5_800_00)
        #expect(ledger.total(.expense, in: september) == 3_400_00)
        #expect(ledger.closing(september) == 6_020_00)
        #expect(ledger.plannedTotal == -300_00)
        let plans = try context.fetch(FetchDescriptor<InstallmentPlan>())
        #expect(plans.count == 1)
        #expect(plans.first?.entries.count == 3)
        #expect(try store.templates().isEmpty)
    }

    @Test func aBlankAmountComesOnlyWhenTyped() throws {
        try importSample { _ in .init(blankAmounts: ["sample:blank": 123_45]) }
        let interest = try store.allEntries().first { $0.sourceKey == "sample:blank" }
        #expect(interest?.amount == 123_45)
        #expect(interest?.category?.name == "Yatırımlar")
    }

    @Test func spellingsMergeOnlyWhenChosen() throws {
        try importSample { _ in .init(merges: [0]) }
        #expect(Set(try store.allEntries().filter { $0.category?.name == "Market" }.map(\.note)) == ["Gunes Firin"])
    }

    @Test func receivablesMoveNoMoney() throws {
        try importSample { $0.defaultChoices }
        let ledger = try store.ledger()
        #expect(ledger.closing(september) == 6_020_00)
        #expect(ledger.total(.income, in: september) == 5_000_00)
        #expect(ledger.total(.expense, in: september) == 2_600_00)
        #expect(ledger.receivables.isEmpty)
        let entries = try store.allEntries()
        #expect(entries.count { $0.entryKind == .lent } == 3)
        #expect(entries.count { $0.entryKind == .repaid } == 3)
        #expect(entries.first { $0.note == "Ortak Yemek" && $0.entryKind == .expense }?.amount == 300_00)
        #expect(Set(entries.compactMap(\.counterparty)) == ["Ali", "Veli", "Ayşe"])
    }

    @Test func chosenTemplatesWaitForNextMonth() throws {
        try importSample { $0.defaultChoices }
        #expect(try store.templates().map(\.title) == ["Kira"])
        #expect(try store.pending().isEmpty)
    }

    @Test func aSecondImportAddsNothing() throws {
        try importSample { $0.defaultChoices }
        let again = try service.plan(FinanceBackupService.decode(fixtureData("finance-sample")))
        #expect(again.newEntries.isEmpty)
        #expect(again.alreadyPresent == 14)
        #expect(again.newCategoryCount == 0)
        #expect(again.existingTemplates == ["hint-template:1"])
        try service.apply(again, choices: again.defaultChoices)
        #expect(try store.templates().count == 1)
        #expect(try context.fetch(FetchDescriptor<InstallmentPlan>()).count == 1)
    }

    @Test func exportWipeRestoreIsIdentical() throws {
        try importSample { $0.defaultChoices }
        try store.add(.lent, amount: 50_00, on: testToday, note: "Bilet", category: nil, counterparty: "Can")
        let before = try service.exportData(now: .distantPast)

        // The container must outlive its context, or SwiftData traps.
        let fresh = try AppSchema.makeContainer(inMemory: true)
        let restore = FinanceBackupService(context: fresh.mainContext, today: testToday)
        try restore.apply(try restore.plan(FinanceBackupService.decode(before)), choices: .init())
        let after = try restore.exportData(now: .distantPast)
        #expect(String(decoding: after, as: UTF8.self) == String(decoding: before, as: UTF8.self))
    }

    @Test func aBrokenFileWritesNothing() throws {
        var backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        backup.entries[0].day = "2026-02-30"
        #expect(throws: FinanceBackupError.badDay("2026-02-30")) { try service.plan(backup) }
        backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        backup.entries[1].categoryRef = "cat:income:maas"
        #expect(throws: FinanceBackupError.unknownRef("cat:income:maas")) { try service.plan(backup) }
        backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        backup.entries[2].planRef = "plan:9"
        #expect(throws: FinanceBackupError.unknownRef("plan:9")) { try service.plan(backup) }
        #expect(try context.fetchCount(FetchDescriptor<LedgerEntry>()) == 0)
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: FinanceBackupError.wrongFormat) { try FinanceBackupService.decode(fixtureData("sample-export")) }
        #expect(throws: FinanceBackupError.unreadable) { try FinanceBackupService.decode(Data("not json".utf8)) }
        let future = #"{"format":"improve.me.finance","version":7,"exportedAt":"2026-09-29T10:00:00Z","categories":[],"entries":[]}"#
        #expect(throws: FinanceBackupError.newerVersion(7)) { try FinanceBackupService.decode(Data(future.utf8)) }
    }

    @Test func csvUsesSemicolonsAndADecimalComma() throws {
        try importSample()
        let csv = String(decoding: try service.exportCSV(), as: UTF8.self)
        let lines = csv.split(separator: "\r\n")
        #expect(lines.first == "\u{FEFF}Tarih;Tür;Grup;Kategori;Açıklama;Kişi;Tutar")
        #expect(lines.contains("2026-08-15;Gider;Ev;Kira;Ev Kirası;;2000,00"))
        #expect(lines.count == 15)
    }

    // MARK: A later update of the workbook

    /// Only the rows added since the first import, as `export_finance.py --since` writes them.
    private func update(_ entries: [FinanceBackup.EntryRecord]) -> FinanceBackup {
        FinanceBackup(
            exportedAt: Date(timeIntervalSince1970: 1_790_000_000),
            categories: [
                .init(ref: "cat:expense:market", name: "Market", kind: .expense, group: "Günlük", groupOrder: 0, sortOrder: 0),
                .init(ref: "cat:income:maas", name: "Maaş", kind: .income, group: "Ücretler", groupOrder: 0, sortOrder: 0),
            ],
            entries: entries
        )
    }

    private func row(_ key: String, _ kind: EntryKind, _ amount: Int64, _ day: String, _ category: String, note: String = "") -> FinanceBackup.EntryRecord {
        .init(sourceKey: "excel:2026:\(key)@2026-10-02", kind: kind, amount: amount, day: day, note: note, categoryRef: category)
    }

    @Test func rowsThePhoneMayHaveWaitForAYes() throws {
        let october = FinanceStore(context: context, today: day(10, 2))
        let market = try october.addCategory(name: "Market", kind: .expense, group: "Günlük")
        let salary = try october.addCategory(name: "Maaş", kind: .income, group: "Ücretler")
        try october.add(.expense, amount: 45_00, on: day(9, 28), note: "Simit", category: market)
        let template = try october.addTemplate(title: "Maaş", kind: .income, category: salary, amount: 48_000_00, dayOfMonth: 1)
        template.createdAt = day(9, 1).date()
        try october.approve(template, month: Month(year: 2026, month: 10), amount: nil)

        let service = FinanceBackupService(context: context, today: day(10, 2))
        let plan = try service.plan(update([
            row("gider:7", .expense, 45_00, "2026-09-28", "cat:expense:market", note: "Fırın"),
            row("gider:8", .expense, 99_00, "2026-09-27", "cat:expense:market"),
            row("gelir:3", .income, 50_000_00, "2026-10-01", "cat:income:maas"),
        ]))
        #expect(plan.newEntries.count == 3)
        #expect(Set(plan.twins.keys) == [0, 2], "same day and amount; the approved template's month")
        #expect(plan.importedCount(plan.defaultChoices) == 1)
        #expect(try service.apply(plan, choices: plan.defaultChoices) == 1)
        #expect(try october.allEntries().count == 3)
    }

    @Test func aTwinImportsWhenPicked() throws {
        let market = try store.addCategory(name: "Market", kind: .expense, group: "Günlük")
        try store.add(.expense, amount: 45_00, on: day(9, 28), note: "Simit", category: market)
        let plan = try service.plan(update([row("gider:7", .expense, 45_00, "2026-09-28", "cat:expense:market")]))
        #expect(try service.apply(plan, choices: .init(importTwins: [0])) == 1)
        #expect(try store.allEntries().count == 2)
    }

    @Test func anImportedRowSettlesItsTemplatesMonth() throws {
        let october = FinanceStore(context: context, today: day(10, 2))
        let salary = try october.addCategory(name: "Maaş", kind: .income, group: "Ücretler")
        let template = try october.addTemplate(title: "Maaş", kind: .income, category: salary, amount: nil, dayOfMonth: 1)
        template.createdAt = day(9, 1).date()
        try context.save()
        #expect(try october.pending().map(\.month.key) == ["2026-09", "2026-10"])

        let service = FinanceBackupService(context: context, today: day(10, 2))
        let plan = try service.plan(update([row("gelir:3", .income, 50_000_00, "2026-10-01", "cat:income:maas")]))
        #expect(plan.twins.isEmpty)
        try service.apply(plan, choices: plan.defaultChoices)
        #expect(try october.pending().map(\.month.key) == ["2026-09"])
    }

    // MARK: Found in review

    @Test func aSecondImportLeavesReceivablesAsTheyWere() throws {
        // A 1.500 TL shared meal, 300 TL each from two friends: your own share
        // (900) is more than theirs, so a second split would still fit.
        var backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        let meal = backup.entries.firstIndex { $0.sourceKey == "sample:7" }!
        backup.entries[meal].amount = 1_500_00
        let first = try service.plan(backup)
        try service.apply(first, choices: first.defaultChoices)
        let before = try store.ledger()
        #expect(before.total(.expense, in: september) == 2_600_00 + 600_00)

        let again = try service.plan(backup)
        #expect(again.settledReceivables == Set(again.hints.receivables.indices))
        #expect(again.defaultChoices.receivables.isEmpty)
        // Even ticked by hand, an earlier import's split is not done twice.
        try service.apply(again, choices: .init(receivables: Set(again.hints.receivables.indices)))
        let after = try store.ledger()
        #expect(after.closing(september) == before.closing(september))
        #expect(after.total(.expense, in: september) == before.total(.expense, in: september))
        #expect(after.receivables.isEmpty)
        #expect(try store.allEntries().count { $0.entryKind == .lent } == 3)
    }

    @Test func anImportKeepsHowTheAppArrangedCategories() throws {
        try importSample()
        let market = try store.allCategories().first { $0.name == "Market" }!
        try store.setArchived(true, market)
        market.group = "Mutfak"
        market.sortOrder = 9
        try importSample()
        #expect(market.isArchived)
        #expect(market.group == "Mutfak")
        #expect(market.sortOrder == 9)
    }

    @Test func aBadBlankRowStopsTheImport() throws {
        var backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        backup.hints?.blankAmounts[0].day = "2026-02-30"
        #expect(throws: FinanceBackupError.badDay("2026-02-30")) { try service.plan(backup) }
        backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        backup.hints?.blankAmounts[0].categoryRef = nil
        #expect(throws: FinanceBackupError.unknownRef("Faiz Getirisi")) { try service.plan(backup) }
        backup = try FinanceBackupService.decode(fixtureData("finance-sample"))
        backup.hints?.blankAmounts[0].categoryRef = "cat:expense:market"
        #expect(throws: FinanceBackupError.unknownRef("cat:expense:market")) { try service.plan(backup) }
    }

    @Test func aRowSettlesOnlyItsOwnTemplate() throws {
        let october = FinanceStore(context: context, today: day(10, 20))
        let bills = try october.addCategory(name: "Faturalar", kind: .expense, group: "Ev")
        for title in ["Elektrik", "Su"] {
            let template = try october.addTemplate(title: title, kind: .expense, category: bills, amount: nil, dayOfMonth: 10)
            template.createdAt = day(10, 1).date()
        }
        try context.save()
        let service = FinanceBackupService(context: context, today: day(10, 20))
        let backup = FinanceBackup(
            exportedAt: Date(timeIntervalSince1970: 1_790_000_000),
            categories: [.init(ref: "cat:expense:faturalar", name: "Faturalar", kind: .expense, group: "Ev", groupOrder: 0, sortOrder: 0)],
            entries: [.init(sourceKey: "excel:2026:gider:4@2026-10-20", kind: .expense, amount: 640_00, day: "2026-10-12",
                            note: "Elektrik Faturası", categoryRef: "cat:expense:faturalar")]
        )
        let plan = try service.plan(backup)
        try service.apply(plan, choices: plan.defaultChoices)
        let waiting = try october.pending().compactMap { due in try october.templates().first { $0.id == due.templateID }?.title }
        #expect(waiting == ["Su"])
    }
}
