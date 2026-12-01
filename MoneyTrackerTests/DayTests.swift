import Foundation
import Testing
@testable import MoneyTracker

struct DayTests {
    @Test func parsesAndPrintsKey() throws {
        let day = try #require(Day(key: "2026-09-29"))
        #expect(day == Day(year: 2026, month: 9, day: 29))
        #expect(day.key == "2026-09-29")
    }

    @Test(arguments: ["2026-02-30", "2026-13-01", "2026-9-29", "29-09-2026", "", "2026-09-29T00:00"])
    func rejectsInvalidKeys(_ key: String) {
        #expect(Day(key: key) == nil)
    }

    @Test func arithmeticCrossesMonthAndYearEdges() {
        #expect(Day(year: 2026, month: 12, day: 31).adding(days: 1) == Day(year: 2027, month: 1, day: 1))
        #expect(Day(year: 2026, month: 3, day: 1).adding(days: -1) == Day(year: 2026, month: 2, day: 28))
        #expect(Day(year: 2028, month: 3, day: 1).adding(days: -1) == Day(year: 2028, month: 2, day: 29))
        #expect(Day(year: 2026, month: 1, day: 31).adding(months: 1) == Day(year: 2026, month: 2, day: 28))
        #expect(Day(year: 2026, month: 6, day: 15).distance(to: Day(year: 2026, month: 9, day: 28)) == 105)
    }

    @Test func weekStartsOnMonday() {
        let tuesday = Day(year: 2026, month: 9, day: 29)
        #expect(tuesday.weekdayIndex == 1)
        #expect(tuesday.startOfWeek == Day(year: 2026, month: 9, day: 28))
        #expect(Day(year: 2026, month: 10, day: 4).weekdayIndex == 6)
    }

    /// 23:59 and 00:01 in Istanbul land on different days even though both
    /// are the same UTC date — the stored day follows the phone's zone.
    @Test func todayFollowsLocalZoneNearMidnight() throws {
        var istanbul = Calendar(identifier: .gregorian)
        istanbul.timeZone = try #require(TimeZone(identifier: "Europe/Istanbul"))
        let lateEvening = try #require(ISO8601DateFormatter().date(from: "2026-09-29T20:59:00Z"))
        let justAfterMidnight = try #require(ISO8601DateFormatter().date(from: "2026-09-29T21:01:00Z"))
        #expect(Day.today(calendar: istanbul, now: lateEvening) == Day(year: 2026, month: 9, day: 29))
        #expect(Day.today(calendar: istanbul, now: justAfterMidnight) == Day(year: 2026, month: 9, day: 30))
    }

    /// A day key never changes with the zone it is read in: the noon anchor
    /// keeps a Day on the same date in every zone.
    @Test func dateRoundTripsInEveryZone() throws {
        let day = Day(year: 2026, month: 3, day: 29)
        for zone in ["Pacific/Kiritimati", "Europe/Istanbul", "America/Los_Angeles", "Pacific/Pago_Pago"] {
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = try #require(TimeZone(identifier: zone))
            #expect(Day(day.date(in: calendar), calendar: calendar) == day)
        }
    }
}
