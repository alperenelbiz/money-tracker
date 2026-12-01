import Foundation

/// A calendar day, independent of any time zone.
///
/// Records are keyed by day, not by instant: a completion stored as a `Date`
/// would slide onto the neighbouring day the moment the phone changed time
/// zone. `Day` only touches a time zone at the edge — turning "now" into
/// today — and does all arithmetic in a fixed UTC Gregorian calendar, where
/// no day is 23 or 25 hours long.
nonisolated struct Day: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int
    let day: Int

    init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `date` falls on in `calendar`'s time zone.
    init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        self.init(year: parts.year!, month: parts.month!, day: parts.day!)
    }

    /// Parses `yyyy-MM-dd`; nil for anything else, including impossible dates.
    init?(key: String) {
        let parts = key.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 4, parts[1].count == 2, parts[2].count == 2,
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]),
              (1...12).contains(m), (1...Day.daysInMonth(year: y, month: m)).contains(d)
        else { return nil }
        self.init(year: y, month: m, day: d)
    }

    static func today(calendar: Calendar = .current, now: Date = .now) -> Day {
        Day(now, calendar: calendar)
    }

    /// `yyyy-MM-dd` — the stored form.
    var key: String {
        String(format: "%04d-%02d-%02d", year, month, day)
    }

    var description: String { key }

    static func < (lhs: Day, rhs: Day) -> Bool {
        (lhs.year, lhs.month, lhs.day) < (rhs.year, rhs.month, rhs.day)
    }

    // MARK: Arithmetic

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    private var utcDate: Date {
        Day.utc.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func adding(days: Int) -> Day {
        Day(Day.utc.date(byAdding: .day, value: days, to: utcDate)!, calendar: Day.utc)
    }

    func adding(months: Int) -> Day {
        Day(Day.utc.date(byAdding: .month, value: months, to: utcDate)!, calendar: Day.utc)
    }

    /// Whole days from `self` to `other`; negative when `other` is earlier.
    func distance(to other: Day) -> Int {
        Day.utc.dateComponents([.day], from: utcDate, to: other.utcDate).day!
    }

    /// 0 = Monday … 6 = Sunday. The week starts on Monday throughout the app.
    var weekdayIndex: Int {
        (Day.utc.component(.weekday, from: utcDate) + 5) % 7
    }

    var startOfWeek: Day { adding(days: -weekdayIndex) }
    var startOfMonth: Day { Day(year: year, month: month, day: 1) }
    var endOfMonth: Day { Day(year: year, month: month, day: daysInMonth) }
    var startOfYear: Day { Day(year: year, month: 1, day: 1) }
    var endOfYear: Day { Day(year: year, month: 12, day: 31) }
    var daysInMonth: Int { Day.daysInMonth(year: year, month: month) }

    static func daysInMonth(year: Int, month: Int) -> Int {
        let start = utc.date(from: DateComponents(year: year, month: month, day: 1))!
        return utc.range(of: .day, in: .month, for: start)!.count
    }

    /// Noon on this day in `calendar`'s zone — safe to hand to date pickers and
    /// formatters without a DST edge pushing it onto another day.
    func date(in calendar: Calendar = .current) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }
}

nonisolated extension ClosedRange where Bound == Day {
    var days: [Day] {
        let count = lowerBound.distance(to: upperBound)
        return (0...Swift.max(0, count)).map { lowerBound.adding(days: $0) }
    }

    var dayCount: Int { lowerBound.distance(to: upperBound) + 1 }
}
