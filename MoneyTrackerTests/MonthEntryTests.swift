import Foundation
import Testing
@testable import MoneyTracker

/// The widget's timeline across a month change: one minute before November,
/// the November entry must already be scheduled for midnight.
struct MonthEntryTests {
    @Test func nextMonthIsScheduledForItsFirstMidnight() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        let lateOctober = try #require(calendar.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 23, minute: 59)))
        let ledger = Ledger(entries: [
            .init(kind: .expense, amount: 845_20, day: day(10, 31)),
            .init(kind: .income, amount: 1_000_00, day: day(11, 1)),
        ], today: day(10, 31))

        let timeline = MonthEntry.timeline(ledger, now: lateOctober, calendar: calendar)

        #expect(timeline.map(\.month) == [Month(year: 2026, month: 10), Month(year: 2026, month: 11)])
        #expect(timeline.map(\.date) == [lateOctober, calendar.date(from: DateComponents(year: 2026, month: 11, day: 1))])
        #expect(timeline.map(\.net) == [-845_20, 1_000_00])
    }

    @Test func unreadableStoreAsksForTheApp() {
        #expect(MonthEntry.timeline(nil, now: .now).map(\.needsApp) == [true, true])
    }
}
