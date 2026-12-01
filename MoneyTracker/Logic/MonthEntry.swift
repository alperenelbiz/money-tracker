import Foundation
import WidgetKit

/// The widget's month as plain values: the widget never holds a live model
/// object. Shared with the app so the tests can reach `timeline`.
nonisolated struct MonthEntry: TimelineEntry, Sendable {
    let date: Date
    let month: Month
    let income: Int64
    let expense: Int64
    /// The app has not yet moved its store into the App Group (first launch after an update).
    var needsApp = false

    var net: Int64 { income - expense }

    static let placeholder = MonthEntry(date: .now, month: Month(Day.today()), income: 42_500_00, expense: 27_840_50)

    /// This month from `now`, and the next one from its first midnight.
    /// WidgetKit shows a future entry on time, but may run the reload asked
    /// for after it hours late; a single entry left last month on screen.
    /// `nil` ledger: the store is not readable yet.
    static func timeline(_ ledger: Ledger?, now: Date, calendar: Calendar = .current) -> [MonthEntry] {
        let month = Month(Day.today(calendar: calendar, now: now))
        let next = month.adding(1)
        // `Day.date` is noon; the month starts at midnight.
        let midnight = calendar.startOfDay(for: next.firstDay.date(in: calendar))
        return [(now, month), (midnight, next)].map { date, month in
            guard let ledger else { return MonthEntry(date: date, month: month, income: 0, expense: 0, needsApp: true) }
            return MonthEntry(date: date, month: month, income: ledger.total(.income, in: month), expense: ledger.total(.expense, in: month))
        }
    }
}
