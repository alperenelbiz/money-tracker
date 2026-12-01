import Foundation
import Testing
@testable import MoneyTracker

private let food = UUID(), rent = UUID(), salary = UUID()

private func entry(_ kind: EntryKind, _ amount: Int64, _ day: Day, _ category: UUID? = nil, note: String = "", person: String? = nil) -> Ledger.Entry {
    Ledger.Entry(kind: kind, amount: amount, day: day, note: note, categoryID: category, counterparty: person)
}

struct LedgerMonthTests {
    @Test func monthsKeepTheirYear() {
        let ledger = Ledger(entries: [
            entry(.expense, 100_00, day(12, 31), food),
            entry(.expense, 40_00, day(1, 1, year: 2027), food),
        ], today: day(1, 5, year: 2027))
        #expect(ledger.total(.expense, in: Month(year: 2026, month: 12)) == 100_00)
        #expect(ledger.total(.expense, in: Month(year: 2027, month: 1)) == 40_00)
        #expect(ledger.total(.expense, in: Month(year: 2026, month: 1)) == 0)
    }

    @Test func netIgnoresReceivables() {
        let september = Month(year: 2026, month: 9)
        let ledger = Ledger(entries: [
            entry(.income, 1_000_00, day(9, 1), salary),
            entry(.expense, 300_00, day(9, 2), food),
            entry(.lent, 200_00, day(9, 3), person: "Ali"),
            entry(.repaid, 200_00, day(9, 10), person: "Ali"),
        ], startingBalance: 50_00, today: testToday)
        #expect(ledger.net(in: september) == 700_00)
        #expect(ledger.categoryTotals(in: september) == [salary: 1_000_00, food: 300_00])
        #expect(ledger.currentBalance == 750_00)
    }

    @Test func plannedEntriesStayOutOfTodaysBalance() {
        let ledger = Ledger(entries: [
            entry(.expense, 250_00, day(9, 30), rent),
            entry(.expense, 400_00, day(10, 12), rent),
            entry(.expense, 100_00, day(9, 29), food),
        ], startingBalance: 10_000_00, today: testToday)
        #expect(ledger.currentBalance == 9_900_00)
        #expect(ledger.closing(Month(year: 2026, month: 9)) == 9_650_00)
        #expect(ledger.isEstimate(Month(year: 2026, month: 9)))
        #expect(!ledger.isEstimate(Month(year: 2026, month: 8)))
        #expect(ledger.planned.count == 2)
        #expect(ledger.plannedTotal == -650_00)
    }

    @Test func entriesBeforeTheStartingDayAreNotCounted() {
        let ledger = Ledger(entries: [entry(.expense, 5_00, day(12, 1, year: 2025), food)], startingBalance: 10_00, today: testToday)
        #expect(ledger.currentBalance == 10_00)
    }

    @Test func shareOfTheMonth() {
        let september = Month(year: 2026, month: 9)
        let ledger = Ledger(entries: [entry(.expense, 300_00, day(9, 2), food), entry(.expense, 100_00, day(9, 3), rent)], today: testToday)
        #expect(ledger.share(of: 300_00, .expense, in: september) == 0.75)
        #expect(ledger.share(of: 0, .income, in: september) == 0)
    }
}

struct LedgerAverageTests {
    @Test func theRunningMonthIsLeftOut() {
        let ledger = Ledger(entries: [
            entry(.income, 600_00, day(7, 1), salary),
            entry(.income, 900_00, day(8, 1), salary),
            entry(.income, 5_000_00, day(9, 1), salary),
        ], today: testToday)
        #expect(ledger.average(.income, year: 2026) == 750_00)
    }

    @Test func aQuietPastMonthCountsAsZero() {
        let ledger = Ledger(entries: [
            entry(.expense, 300_00, day(6, 10), food),
            entry(.expense, 300_00, day(8, 10), food),
        ], today: testToday)
        #expect(ledger.completedMonths(year: 2026).count == 3)
        #expect(ledger.average(.expense, year: 2026) == 200_00)
    }

    @Test func aCategoryAveragesOverTheSameMonths() {
        let ledger = Ledger(entries: [
            entry(.expense, 300_00, day(6, 10), food),
            entry(.expense, 90_00, day(7, 10), rent),
            entry(.expense, 600_00, day(8, 10), food),
        ], today: testToday)
        #expect(ledger.average(category: food, year: 2026) == 300_00)
        #expect(ledger.average(category: rent, year: 2026) == 30_00)
    }

    @Test func activeMonthsRunFromTheFirstEntryToTheLastShown() {
        let ledger = Ledger(entries: [entry(.expense, 1_00, day(7, 3), food), entry(.expense, 1_00, day(11, 3), food)], today: testToday)
        #expect(ledger.activeMonths(year: 2026, through: Month(year: 2026, month: 11)).map(\.month) == [7, 8, 9, 10, 11])
        #expect(ledger.activeMonths(year: 2025, through: Month(testToday)).isEmpty)
    }

    @Test func noCompletedMonthMeansNoAverage() {
        let ledger = Ledger(entries: [entry(.expense, 300_00, day(9, 10), food)], today: testToday)
        #expect(ledger.average(.expense, year: 2026) == nil)
    }
}

struct InstallmentSplitTests {
    @Test func equalPartsAddUpToTheTotal() {
        #expect(Ledger.split(1_500_03, into: 3) == [500_01, 500_01, 500_01])
        #expect(Ledger.split(1_000_00, into: 3) == [333_34, 333_33, 333_33])
        #expect(Ledger.split(10, into: 3).reduce(0, +) == 10)
    }

    @Test func aShortMonthTakesItsLastDay() {
        #expect(Ledger.installmentDays(from: day(1, 31), count: 3) == [day(1, 31), day(2, 28), day(3, 31)])
        #expect(Ledger.installmentDays(from: day(1, 31, year: 2028), count: 2) == [day(1, 31, year: 2028), day(2, 29, year: 2028)])
        #expect(Ledger.installmentDays(from: day(11, 12), count: 3) == [day(11, 12), day(12, 12), day(1, 12, year: 2027)])
    }
}

struct RecurringTests {
    private func template(day: Int, created: Day = day(1, 1), handled: Set<String> = [], active: Bool = true) -> Ledger.Template {
        Ledger.Template(id: UUID(), dayOfMonth: day, isActive: active, handledMonths: handled, createdDay: created)
    }

    @Test func dueOnItsDayNotBefore() {
        let rent = template(day: 15, created: day(9, 1))
        #expect(Ledger.pending([rent], today: day(9, 14)).isEmpty)
        #expect(Ledger.pending([rent], today: day(9, 15)).map(\.day) == [day(9, 15)])
    }

    @Test func aHandledMonthIsNotAskedAgain() {
        let rent = template(day: 15, created: day(9, 1), handled: ["2026-09"])
        #expect(Ledger.pending([rent], today: testToday).isEmpty)
    }

    @Test func eachMissedMonthWaitsSeparatelyOldestFirst() {
        let rent = template(day: 15, created: day(7, 1))
        #expect(Ledger.pending([rent], today: testToday).map(\.month.key) == ["2026-07", "2026-08", "2026-09"])
    }

    @Test func createdAfterItsDayStartsNextMonth() {
        let rent = template(day: 15, created: day(9, 20))
        #expect(Ledger.pending([rent], today: testToday).isEmpty)
        #expect(Ledger.pending([rent], today: day(10, 15)).map(\.month.key) == ["2026-10"])
    }

    @Test func the31stComesOnTheLastDayOfShortMonths() {
        let bill = template(day: 31, created: day(6, 1))
        #expect(Ledger.pending([bill], today: day(7, 1)).map(\.day) == [day(6, 30)])
    }

    @Test func pausedTemplatesWaitForNothing() {
        #expect(Ledger.pending([template(day: 1, active: false)], today: testToday).isEmpty)
    }
}

struct ReceivableTests {
    @Test func openAmountsPerPerson() {
        let ledger = Ledger(entries: [
            entry(.lent, 2_000_00, day(8, 15), person: "Ayşe"),
            entry(.lent, 1_000_00, day(8, 15), person: "Mert"),
            entry(.repaid, 1_000_00, day(8, 16), person: "mert"),
            entry(.lent, 510_00, day(4, 26), person: "Çağla"),
            entry(.repaid, 500_00, day(5, 9), person: "Cagla"),
        ], today: testToday)
        #expect(ledger.receivables.map(\.person) == ["Ayşe", "Cagla"])
        #expect(ledger.receivables.map(\.open) == [2_000_00, 10_00])
        #expect(ledger.openReceivables == 2_010_00)
    }

    @Test func aRoundingResidueCountsAsClosed() {
        let ledger = Ledger(entries: [
            entry(.lent, 1_000_40, day(7, 9), person: "Umut"),
            entry(.repaid, 1_001_00, day(7, 9), person: "Umut"),
        ], today: testToday)
        #expect(ledger.receivables.isEmpty)
    }
}

struct ReconciliationTests {
    @Test func theDifferenceIsTheInterest() {
        let ledger = Ledger(entries: [entry(.expense, 100_00, day(9, 2), food)], startingBalance: 10_000_00, today: testToday)
        #expect(ledger.reconciliation(bankTotal: 11_134_56, on: testToday) == 1_234_56)
        #expect(ledger.reconciliation(bankTotal: 9_800_00, on: testToday) == -100_00)
    }
}

struct MonthTests {
    @Test func arithmeticAcrossYears() {
        #expect(Month(year: 2026, month: 12).adding(1) == Month(year: 2027, month: 1))
        #expect(Month(year: 2026, month: 1).adding(-1) == Month(year: 2025, month: 12))
        #expect(Month(key: "2026-09")?.lastDay == day(9, 30))
        #expect(Month(key: "2026-13") == nil)
        #expect(Month(year: 2026, month: 2).day(31) == day(2, 28))
    }
}

struct LedgerRunningNetTests {
    @Test func runsDayByDayThroughTheMonth() {
        let september = Month(year: 2026, month: 9)
        let ledger = Ledger(entries: [
            entry(.expense, 1_500_00, day(9, 1), rent),
            entry(.income, 4_000_00, day(9, 3), salary),
            entry(.expense, 200_00, day(9, 3), food),
            entry(.lent, 300_00, day(9, 4), person: "Ali"),
            entry(.expense, 100_00, day(8, 31), food),
        ], today: day(10, 15))
        let points = ledger.runningNet(in: september)
        #expect(points.count == 30)
        #expect(points.first == Ledger.DayNet(day: day(9, 1), net: -1_500_00))
        #expect(points[1].net == -1_500_00)
        #expect(points[2].net == 2_300_00)
        #expect(points.last?.net == ledger.net(in: september))
    }

    @Test func stopsAtTodayAndSkipsTheFuture() {
        let ledger = Ledger(entries: [
            entry(.expense, 50_00, day(9, 2), food),
            entry(.expense, 900_00, day(9, 30), rent),
        ], today: testToday)
        let points = ledger.runningNet(in: Month(year: 2026, month: 9))
        #expect(points.count == testToday.day)
        #expect(points.last?.net == -50_00)
        #expect(ledger.runningNet(in: Month(year: 2026, month: 10)).isEmpty)
    }
}
