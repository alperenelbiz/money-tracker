import Foundation
import Testing
@testable import MoneyTracker

struct DescriptionIndexTests {
    private let food = UUID(), market = UUID(), salary = UUID()

    private var index: DescriptionIndex {
        DescriptionIndex(entries: [
            .init(kind: .expense, amount: 1, day: day(9, 1), note: "Köşe Kafe", categoryID: food),
            .init(kind: .expense, amount: 1, day: day(9, 2), note: "Köşe Kafe ", categoryID: food),
            .init(kind: .expense, amount: 1, day: day(9, 3), note: "Gunes Firin", categoryID: market),
            .init(kind: .expense, amount: 1, day: day(9, 4), note: "Güneş Fırın", categoryID: food),
            .init(kind: .expense, amount: 1, day: day(9, 5), note: "Gunes Firin", categoryID: market),
            .init(kind: .expense, amount: 1, day: day(9, 6), note: "Sahil Dönercisi", categoryID: food),
            .init(kind: .income, amount: 1, day: day(9, 1), note: "Acme", categoryID: salary),
        ])
    }

    @Test func aPrefixFindsTheDescriptionAndItsCategory() {
        let first = index.suggestions(for: "kos", kind: .expense).first
        #expect(first?.note == "Köşe Kafe")
        #expect(first?.categoryID == food)
    }

    @Test func turkishLettersAndCaseDoNotMatter() {
        let found = index.suggestions(for: "GÜN", kind: .expense)
        #expect(found.count == 1)
        #expect(found.first?.note == "Gunes Firin")
        #expect(found.first?.count == 3)
        #expect(found.first?.categoryID == market)
    }

    @Test func anyWordCanMatchAfterWholeTextMatches() {
        #expect(index.suggestions(for: "kaf", kind: .expense).map(\.note) == ["Köşe Kafe"])
        #expect(index.suggestions(for: "d", kind: .expense).map(\.note) == ["Sahil Dönercisi"])
    }

    @Test func kindsDoNotMix() {
        #expect(index.suggestions(for: "", kind: .income).map(\.note) == ["Acme"])
        #expect(index.suggestions(for: "acm", kind: .expense).isEmpty)
    }

    @Test func emptyTextGivesTheMostUsed() {
        #expect(index.suggestions(for: "", kind: .expense, limit: 2).map(\.note) == ["Gunes Firin", "Köşe Kafe"])
    }

    @Test func fallbackCategoriesAreTheMostUsed() {
        #expect(index.topCategories(.expense, limit: 1) == [food])
        #expect(index.category(for: "köşe kafe", kind: .expense) == food)
        #expect(index.category(for: "Yeni Yer", kind: .expense) == nil)
    }

    /// Food is used most, but the chips keep the table's order; an unused
    /// category only fills a free place, even if the table lists it first.
    @Test func chipsKeepTheTableOrder() {
        let rent = UUID(), bonus = UUID()
        #expect(index.chipCategories(.expense, order: [rent, market, food], limit: 3) == [market, food, rent])
        #expect(index.chipCategories(.expense, order: [rent, market, food], limit: 1) == [food])
        #expect(index.chipCategories(.income, order: [bonus, salary]) == [salary, bonus])
    }
}
