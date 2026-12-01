import Foundation
import SwiftData
import Testing
@testable import MoneyTracker

@MainActor
struct FinanceStoreTests {
    let container: ModelContainer
    let context: ModelContext
    var store: FinanceStore { FinanceStore(context: context, today: testToday) }

    init() throws {
        container = try AppSchema.makeContainer(inMemory: true)
        context = container.mainContext
    }

    private func entries() throws -> [LedgerEntry] {
        try context.fetch(FetchDescriptor<LedgerEntry>(sortBy: [SortDescriptor(\.day)]))
    }

    @Test func addsAnExpenseInItsCategory() throws {
        let food = try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        let entry = try store.add(.expense, amount: 150_00, on: testToday, note: "  Köşe   Kafe ", category: food)
        #expect(entry.note == "Köşe Kafe")
        #expect(try store.ledger().total(.expense, in: Month(testToday)) == 150_00)
    }

    @Test func refusesWhatBreaksTheRules() throws {
        let food = try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        let salary = try store.addCategory(name: "Maaş", kind: .income, group: "Ücretler")
        #expect(throws: FinanceStore.StoreError.nonPositiveAmount) { try store.add(.expense, amount: 0, on: testToday, note: "", category: food) }
        #expect(throws: FinanceStore.StoreError.missingCategory) { try store.add(.expense, amount: 1, on: testToday, note: "", category: nil) }
        #expect(throws: FinanceStore.StoreError.categoryKindMismatch) { try store.add(.expense, amount: 1, on: testToday, note: "", category: salary) }
        #expect(throws: FinanceStore.StoreError.missingCounterparty) { try store.add(.lent, amount: 1, on: testToday, note: "", category: nil, counterparty: " ") }
        #expect(try entries().isEmpty)
    }

    @Test func aReceivableHasAPersonAndNoCategory() throws {
        let food = try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        let entry = try store.add(.lent, amount: 570_00, on: testToday, note: "Kitap", category: food, counterparty: "Ayşe")
        #expect(entry.category == nil)
        #expect(try store.ledger().receivables.map(\.person) == ["Ayşe"])
    }

    @Test func installmentsFallOnTheSameDayEachMonth() throws {
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Dolap", total: 1_500_03, count: 3, firstDay: day(9, 12), category: home)
        let all = try entries()
        #expect(all.map(\.day) == ["2026-09-12", "2026-10-12", "2026-11-12"])
        #expect(all.map(\.note) == ["Dolap 1/3", "Dolap 2/3", "Dolap 3/3"])
        #expect(all.allSatisfy { $0.amount == 500_01 && $0.plan?.id == plan.id })
        #expect(try store.ledger().plannedTotal == -1_000_02)
    }

    @Test func editingThePlanLeavesPaidInstallmentsAlone() throws {
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Mikser", total: 600_00, count: 3, firstDay: day(8, 1), category: home)
        // August and September are paid; only October is still to come.
        try store.updatePlan(plan, title: "El Mikseri", total: 700_00, count: 4, category: home)
        let all = try entries()
        #expect(all.map(\.amount) == [200_00, 200_00, 150_00, 150_00])
        #expect(all.map(\.note) == ["El Mikseri 1/4", "El Mikseri 2/4", "El Mikseri 3/4", "El Mikseri 4/4"])
        #expect(all.last?.day == "2026-11-01")
        #expect(throws: FinanceStore.StoreError.nothingLeftToPay) {
            try store.updatePlan(plan, title: "El Mikseri", total: 700_00, count: 2, category: home)
        }
    }

    @Test func droppingTheRestOfAPlanKeepsWhatWasPaid() throws {
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Raf", total: 900_00, count: 3, firstDay: day(9, 8), category: home)
        try store.deletePlan(plan, everything: false)
        #expect(try entries().map(\.day) == ["2026-09-08"])
        #expect(plan.count == 1)
        #expect(plan.total == 300_00)
    }

    @Test func approvingATemplateAddsTheMonthOnce() throws {
        let home = try store.addCategory(name: "Kira", kind: .expense, group: "Ev")
        let rent = try store.addTemplate(title: "Kira", kind: .expense, category: home, amount: 20_000_00, dayOfMonth: 15)
        rent.createdAt = day(8, 1).date()
        #expect(try store.pending().map(\.month.key) == ["2026-08", "2026-09"])
        try store.approve(rent, month: Month(year: 2026, month: 8), amount: nil)
        try store.skip(rent, month: Month(year: 2026, month: 9))
        #expect(try store.pending().isEmpty)
        #expect(try entries().map(\.day) == ["2026-08-15"])
        #expect(try entries().first?.template?.id == rent.id)
    }

    @Test func aBillAsksForItsAmount() throws {
        let water = try store.addCategory(name: "Su", kind: .expense, group: "Ev")
        let bill = try store.addTemplate(title: "Su Faturası", kind: .expense, category: water, amount: nil, dayOfMonth: 28)
        #expect(throws: FinanceStore.StoreError.nonPositiveAmount) { try store.approve(bill, month: Month(testToday), amount: nil) }
        #expect(try store.approve(bill, month: Month(testToday), amount: 250_00).amount == 250_00)
    }

    @Test func categoryNamesAreUniqueWithinTheirKind() throws {
        try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        #expect(throws: FinanceStore.StoreError.duplicateName) { try store.addCategory(name: "yemek", kind: .expense, group: "Günlük") }
        let income = try store.addCategory(name: "Yemek", kind: .income, group: "Ücretler")
        #expect(income.groupOrder == 0)
        let second = try store.addCategory(name: "Market", kind: .expense, group: "günlük")
        #expect(second.group == "Günlük")
        #expect(second.sortOrder == 1)
    }

    @Test func aUsedCategoryIsArchivedNotDeleted() throws {
        let food = try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        try store.add(.expense, amount: 1_00, on: testToday, note: "", category: food)
        #expect(throws: FinanceStore.StoreError.categoryInUse) { try store.deleteCategory(food) }
        try store.setArchived(true, food)
        #expect(try store.categories(.expense).isEmpty)
        #expect(try store.categories(.expense, includeArchived: true).count == 1)
    }

    @Test func interestGoesToInvestmentsOnTheMonthsLastDay() throws {
        let interest = try store.addInterest(4_000_00, for: Month(year: 2025, month: 12))
        #expect(interest.day == "2025-12-31")
        #expect(interest.note == "Aralık Vade Getirisi")
        #expect(interest.category?.name == "Yatırımlar")
        #expect(interest.category?.categoryKind == .income)
        #expect(try store.addInterest(1_00, for: Month(testToday)).day == testToday.key)
    }

    @Test func deletingAnInstallmentShrinksItsPlan() throws {
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Tabak", total: 900_00, count: 3, firstDay: day(9, 28), category: home)
        try store.delete(try entries().last!)
        #expect(plan.count == 2)
        #expect(plan.total == 600_00)
    }

    // MARK: Found in review

    @Test func aRebuiltPlanAfterADeletedPartStaysAhead() throws {
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Koltuk", total: 400_00, count: 4, firstDay: day(7, 15), category: home)
        // July, August and September are paid; July turns out never to have happened.
        try store.delete(try entries().first { $0.installmentIndex == 1 }!)
        try store.updatePlan(plan, title: "Koltuk", total: plan.total, count: 3, category: home)
        let all = try entries()
        #expect(all.map(\.day) == ["2026-08-15", "2026-09-15", "2026-10-15"], "the rebuilt part is still to come")
        #expect(all.map(\.note) == ["Koltuk 1/3", "Koltuk 2/3", "Koltuk 3/3"])
        #expect(all.map(\.installmentIndex) == [1, 2, 3])
        #expect(try store.ledger().currentBalance == -200_00)
    }

    @Test func editingAnInstallmentMovesItsPlansTotal() throws {
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Masa", total: 3_000_00, count: 3, firstDay: day(10, 10), category: home)
        let first = try entries().first!
        try store.update(first, kind: .expense, amount: 1_200_00, on: first.date, note: first.note, category: home)
        #expect(plan.total == 3_200_00)
        try store.updatePlan(plan, title: "Masa", total: plan.total, count: 3, category: home)
        #expect(try entries().reduce(0) { $0 + $1.amount } == 3_200_00, "nothing lost when the plan is saved unchanged")
    }

    @Test func aCategoryATemplateOrPlanUsesStays() throws {
        let dues = try store.addCategory(name: "Aidat", kind: .expense, group: "Ev")
        try store.addTemplate(title: "Aidat", kind: .expense, category: dues, amount: nil, dayOfMonth: 5)
        #expect(throws: FinanceStore.StoreError.categoryInUse) { try store.deleteCategory(dues) }
        let home = try store.addCategory(name: "Ev Eşyaları", kind: .expense, group: "Ev")
        let plan = try store.addInstallments(title: "Halı", total: 300_00, count: 3, firstDay: day(11, 1), category: home)
        for entry in plan.entries { entry.category = nil }
        #expect(throws: FinanceStore.StoreError.categoryInUse) { try store.deleteCategory(home) }
    }

    @Test func aTemplateBackFromAPauseSkipsThePausedMonths() throws {
        let rent = try store.addCategory(name: "Kira", kind: .expense, group: "Ev")
        let template = try store.addTemplate(title: "Kira", kind: .expense, category: rent, amount: 15_000_00, dayOfMonth: 1)
        template.createdAt = day(6, 1).date()
        try store.updateTemplate(template, title: "Kira", kind: .expense, category: rent, amount: 15_000_00, dayOfMonth: 1, isActive: false)
        #expect(try store.pending().isEmpty)
        try store.updateTemplate(template, title: "Kira", kind: .expense, category: rent, amount: 15_000_00, dayOfMonth: 1, isActive: true)
        #expect(try store.pending().map(\.month.key) == ["2026-09"])
    }

    // MARK: Settings, categories, templates, receivables

    @Test func settingsAreMadeOnceAndTheStartingBalanceMovesTheBalance() throws {
        let first = try store.settings()
        #expect(try store.settings().id == first.id)
        #expect(try context.fetch(FetchDescriptor<LedgerSettings>()).count == 1)
        let food = try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        try store.add(.expense, amount: 200_00, on: day(9, 10), note: "", category: food)
        try store.setStartingBalance(1_000_00, on: day(9, 1))
        #expect(try store.ledger().currentBalance == 800_00)
        try store.setStartingBalance(-500_00, on: day(9, 15))
        #expect(try store.ledger().currentBalance == -500_00, "the expense before the new starting day drops out")
    }

    @Test func renameRefusesAnEmptyOrTakenName() throws {
        let food = try store.addCategory(name: "Yemek", kind: .expense, group: "Günlük")
        _ = try store.addCategory(name: "Market", kind: .expense, group: "Günlük")
        let salary = try store.addCategory(name: "Maaş", kind: .income, group: "Ücretler")
        #expect(throws: FinanceStore.StoreError.emptyName) { try store.rename(food, to: "  ") }
        #expect(throws: FinanceStore.StoreError.duplicateName) { try store.rename(food, to: "market") }
        try store.rename(food, to: " Dışarıda   Yemek ")
        #expect(food.name == "Dışarıda Yemek")
        try store.rename(salary, to: "Market")
        #expect(salary.name == "Market", "the same name is free in the other kind")
    }

    @Test func reorderRenumbersInTheGivenOrder() throws {
        let a = try store.addCategory(name: "A", kind: .expense, group: "G")
        let b = try store.addCategory(name: "B", kind: .expense, group: "G")
        let c = try store.addCategory(name: "C", kind: .expense, group: "G")
        try store.reorder([c, a, b])
        #expect(try store.categories(.expense).map(\.name) == ["C", "A", "B"])
    }

    @Test func aDeletedTemplateNoLongerWaitsAndKeepsItsEntries() throws {
        let rent = try store.addCategory(name: "Kira", kind: .expense, group: "Ev")
        let template = try store.addTemplate(title: "Kira", kind: .expense, category: rent, amount: 15_000_00, dayOfMonth: 1)
        template.createdAt = day(8, 1).date()
        try store.approve(template, month: Month(year: 2026, month: 8), amount: nil)
        #expect(try store.pending().map(\.month.key) == ["2026-09"])
        try store.deleteTemplate(template)
        #expect(try store.pending().isEmpty)
        #expect(try entries().map(\.amount) == [15_000_00], "the approved month stays")
    }

    @Test func skippingAMonthAddsNothingAndIsNotAskedAgain() throws {
        let rent = try store.addCategory(name: "Kira", kind: .expense, group: "Ev")
        let template = try store.addTemplate(title: "Kira", kind: .expense, category: rent, amount: 15_000_00, dayOfMonth: 1)
        template.createdAt = day(9, 1).date()
        #expect(try store.pending().count == 1)
        try store.skip(template, month: Month(year: 2026, month: 9))
        #expect(try store.pending().isEmpty)
        #expect(try entries().isEmpty)
    }

    @Test func repayingClosesTheReceivableOrLeavesTheRestOpen() throws {
        try store.add(.lent, amount: 300_00, on: day(9, 1), note: "Bilet", category: nil, counterparty: "Bora")
        try store.repay("bora", amount: 100_00, on: day(9, 5))
        #expect(try store.ledger().receivables.map(\.open) == [200_00])
        try store.repay("Bora", amount: 200_00, on: day(9, 6))
        #expect(try store.ledger().receivables.isEmpty)
        #expect(try store.ledger().total(.income, in: Month(testToday)) == 0, "a repayment is not income")
    }
}
