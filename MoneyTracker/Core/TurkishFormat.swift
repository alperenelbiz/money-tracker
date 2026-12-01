import Foundation

/// Turkish calendar words, written out rather than taken from a formatter so
/// the UI reads the same whatever language the phone itself is set to.
nonisolated enum TurkishFormat {
    static let months = [
        "Ocak", "Şubat", "Mart", "Nisan", "Mayıs", "Haziran",
        "Temmuz", "Ağustos", "Eylül", "Ekim", "Kasım", "Aralık",
    ]
    static let weekdays = ["Pazartesi", "Salı", "Çarşamba", "Perşembe", "Cuma", "Cumartesi", "Pazar"]
    static let weekdaysShort = ["Pzt", "Sal", "Çar", "Per", "Cum", "Cmt", "Paz"]
    static let weekdaysLetter = ["P", "S", "Ç", "P", "C", "C", "P"]

    static func monthName(_ month: Int) -> String { months[month - 1] }

    /// "29 Eylül"
    static func dayMonth(_ day: Day) -> String { "\(day.day) \(monthName(day.month))" }

    /// "29 Eylül 2026"
    static func fullDate(_ day: Day) -> String { "\(dayMonth(day)) \(day.year)" }

    /// "Eylül 2026"
    static func monthYear(_ day: Day) -> String { "\(monthName(day.month)) \(day.year)" }

    static func weekday(_ day: Day) -> String { weekdays[day.weekdayIndex] }

    /// "22–28 Eylül", or "29 Eylül – 5 Ekim" across a month edge.
    static func range(_ range: ClosedRange<Day>) -> String {
        let a = range.lowerBound, b = range.upperBound
        if a.month == b.month && a.year == b.year {
            return "\(a.day)–\(b.day) \(monthName(a.month))"
        }
        return "\(dayMonth(a)) – \(dayMonth(b))"
    }
}
