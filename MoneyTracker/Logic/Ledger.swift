import Foundation

/// Every number the finance screens show, from plain values — no SwiftData,
/// so the rules are tested directly. Screens compute nothing themselves.
nonisolated struct Ledger: Sendable {
    struct Entry: Hashable, Sendable {
        let id: UUID
        let kind: EntryKind
        let amount: Int64
        let day: Day
        let note: String
        let categoryID: UUID?
        let counterparty: String?

        init(id: UUID = UUID(), kind: EntryKind, amount: Int64, day: Day, note: String = "", categoryID: UUID? = nil, counterparty: String? = nil) {
            self.id = id
            self.kind = kind
            self.amount = amount
            self.day = day
            self.note = note
            self.categoryID = categoryID
            self.counterparty = counterparty
        }

        /// What this entry does to the balance.
        var signed: Int64 { kind.sign * amount }
    }

    struct Category: Hashable, Identifiable, Sendable {
        let id: UUID
        let name: String
        let kind: CategoryKind
        let group: String
        let groupOrder: Int
        let sortOrder: Int
        let isArchived: Bool
    }

    struct Template: Hashable, Sendable {
        let id: UUID
        let dayOfMonth: Int
        let isActive: Bool
        let handledMonths: Set<String>
        let createdDay: Day
    }

    let entries: [Entry]
    let startingBalance: Int64
    let startingDay: Day
    let today: Day

    init(entries: [Entry], startingBalance: Int64 = 0, startingDay: Day = Day(year: 2026, month: 1, day: 1), today: Day) {
        self.entries = entries
        self.startingBalance = startingBalance
        self.startingDay = startingDay
        self.today = today
    }

    // MARK: Months

    func entries(in month: Month) -> [Entry] {
        entries.filter { month.contains($0.day) }
    }

    func total(_ kind: EntryKind, in month: Month) -> Int64 {
        entries.reduce(0) { $0 + ($1.kind == kind && month.contains($1.day) ? $1.amount : 0) }
    }

    /// Income minus expense. Receivables move the balance but are neither.
    func net(in month: Month) -> Int64 {
        total(.income, in: month) - total(.expense, in: month)
    }

    func categoryTotals(in month: Month) -> [UUID: Int64] {
        entries.reduce(into: [:]) { totals, entry in
            guard let id = entry.categoryID, !entry.kind.isReceivable, month.contains(entry.day) else { return }
            totals[id, default: 0] += entry.amount
        }
    }

    /// A category's share of the month's income or expense, 0–1.
    func share(of categoryTotal: Int64, _ kind: EntryKind, in month: Month) -> Double {
        let whole = total(kind, in: month)
        return whole == 0 ? 0 : Double(categoryTotal) / Double(whole)
    }

    /// One day of `runningNet`: the month's income minus expense so far.
    struct DayNet: Hashable, Sendable {
        let day: Day
        let net: Int64
    }

    /// Income minus expense from the month's first day through each day, one
    /// point a day: up to today for the running month, nothing for a month
    /// still to come. Receivables stay out, as in `net(in:)`.
    func runningNet(in month: Month) -> [DayNet] {
        let last = min(month.lastDay, today)
        guard last >= month.firstDay else { return [] }
        var byDay: [Day: Int64] = [:]
        for entry in entries where month.contains(entry.day) && entry.day <= last {
            switch entry.kind {
            case .income: byDay[entry.day, default: 0] += entry.amount
            case .expense: byDay[entry.day, default: 0] -= entry.amount
            case .lent, .repaid: break
            }
        }
        var result: [DayNet] = []
        var running: Int64 = 0
        var day = month.firstDay
        while day <= last {
            running += byDay[day] ?? 0
            result.append(DayNet(day: day, net: running))
            day = day.adding(days: 1)
        }
        return result
    }

    // MARK: Balance

    /// The starting balance plus everything on or before `day`.
    func balance(through day: Day) -> Int64 {
        entries.reduce(startingBalance) { $0 + ($1.day >= startingDay && $1.day <= day ? $1.signed : 0) }
    }

    /// Today's balance: what is planned for later is not money yet.
    var currentBalance: Int64 { balance(through: today) }

    /// The month's closing, planned entries included. For a month still to
    /// end it is an estimate (`isEstimate`).
    func closing(_ month: Month) -> Int64 {
        balance(through: month.lastDay)
    }

    func isEstimate(_ month: Month) -> Bool { month.lastDay > today }

    /// Entries dated after today: installments to come, a bill entered early.
    var planned: [Entry] {
        entries.filter { $0.day > today }.sorted { $0.day < $1.day }
    }

    var plannedTotal: Int64 { planned.reduce(0) { $0 + $1.signed } }

    // MARK: Averages

    /// The average month of `kind` in `year`: from the month of the year's
    /// first entry to the month before today's. The month still running is
    /// incomplete and left out; a past month with nothing counts as 0.
    func average(_ kind: EntryKind, year: Int) -> Int64? {
        let months = completedMonths(year: year)
        guard !months.isEmpty else { return nil }
        let sum = months.reduce(Int64(0)) { $0 + total(kind, in: $1) }
        return sum / Int64(months.count)
    }

    /// The same rule for one category: the year's completed months, a month
    /// without it counting as 0.
    func average(category id: UUID, year: Int) -> Int64? {
        let months = completedMonths(year: year)
        guard !months.isEmpty else { return nil }
        let sum = months.reduce(Int64(0)) { $0 + (categoryTotals(in: $1)[id] ?? 0) }
        return sum / Int64(months.count)
    }

    /// The months of `year` worth drawing: from its first entry's month to
    /// `last` (today's month, or a later one with planned entries).
    func activeMonths(year: Int, through last: Month) -> [Month] {
        guard let first = entries.filter({ $0.day.year == year }).map(\.day).min() else { return [] }
        var month = Month(first)
        var result: [Month] = []
        while month <= last && month.year == year {
            result.append(month)
            month = month.adding(1)
        }
        return result
    }

    func completedMonths(year: Int) -> [Month] {
        let inYear = entries.filter { $0.day.year == year && $0.day <= today }.map(\.day)
        guard let first = inYear.min() else { return [] }
        let current = Month(today)
        var month = Month(first)
        var result: [Month] = []
        while month < current && month.year == year {
            result.append(month)
            month = month.adding(1)
        }
        return result
    }

    // MARK: Receivables

    struct Receivable: Hashable, Identifiable, Sendable {
        /// The name as last written.
        let person: String
        /// Lent minus repaid; positive = they owe.
        let open: Int64
        var id: String { TextFold.fold(person) }
    }

    /// Everyone money went to or came back from, as last written, most
    /// recent first.
    var people: [String] {
        var latest: [String: (name: String, day: Day)] = [:]
        for entry in entries where entry.kind.isReceivable {
            guard let person = entry.counterparty?.trimmingCharacters(in: .whitespaces), !person.isEmpty else { continue }
            let key = TextFold.fold(person)
            if latest[key].map({ entry.day >= $0.day }) ?? true { latest[key] = (person, entry.day) }
        }
        return latest.values.sorted { ($0.day, $1.name) > ($1.day, $0.name) }.map(\.name)
    }

    /// Open amounts per person, largest first. Residues under 1 TL are the
    /// rounding of a friend paying back 100 TL for 99,50 and count as closed.
    var receivables: [Receivable] {
        var open: [String: Int64] = [:]
        var names: [String: (name: String, day: Day)] = [:]
        for entry in entries where entry.kind.isReceivable {
            guard let person = entry.counterparty?.trimmingCharacters(in: .whitespaces), !person.isEmpty else { continue }
            let key = TextFold.fold(person)
            open[key, default: 0] += entry.kind == .lent ? entry.amount : -entry.amount
            if names[key].map({ entry.day >= $0.day }) ?? true { names[key] = (person, entry.day) }
        }
        return open
            .filter { abs($0.value) >= 100 }
            .map { Receivable(person: names[$0.key]?.name ?? $0.key, open: $0.value) }
            .sorted { ($0.open, $1.person) > ($1.open, $0.person) }
    }

    var openReceivables: Int64 {
        receivables.reduce(0) { $0 + max(0, $1.open) }
    }

    // MARK: Month-end reconciliation

    /// The bank's figure minus the ledger's on `day`. Positive: money the
    /// ledger has not seen — the month's interest ("vade getirisi").
    /// Negative: an expense that was never entered.
    func reconciliation(bankTotal: Int64, on day: Day) -> Int64 {
        bankTotal - balance(through: day)
    }

    // MARK: Installments

    /// Equal parts rounded down to the kuruş; what is left over goes on the
    /// first one, so the parts always add up to the total.
    static func split(_ total: Int64, into count: Int) -> [Int64] {
        guard count > 0 else { return [] }
        let part = total / Int64(count)
        let rest = total - part * Int64(count)
        return (0..<count).map { $0 == 0 ? part + rest : part }
    }

    /// The first installment on `first`, the rest on the same day of the next
    /// months — the month's last day when it is shorter.
    static func installmentDays(from first: Day, count: Int) -> [Day] {
        (0..<max(0, count)).map { offset in
            let month = Month(first).adding(offset)
            return month.day(first.day)
        }
    }

    // MARK: Recurring

    struct Due: Hashable, Sendable {
        let templateID: UUID
        let month: Month
        let day: Day
    }

    /// Every month a template is waiting in: its day has come, and that month
    /// was neither approved nor skipped. Oldest first, so an app left closed
    /// for two months asks for each month separately.
    static func pending(_ templates: [Template], today: Day) -> [Due] {
        var result: [Due] = []
        for template in templates where template.isActive {
            let createdMonth = Month(template.createdDay)
            // Created after this month's day: this month was already handled
            // by hand, so the first ask is next month's.
            var month = template.createdDay > createdMonth.day(template.dayOfMonth) ? createdMonth.adding(1) : createdMonth
            let current = Month(today)
            while month <= current {
                let due = month.day(template.dayOfMonth)
                if due <= today && !template.handledMonths.contains(month.key) {
                    result.append(Due(templateID: template.id, month: month, day: due))
                }
                month = month.adding(1)
            }
        }
        return result.sorted { ($0.day, $0.templateID.uuidString) < ($1.day, $1.templateID.uuidString) }
    }
}

/// A calendar month with its year, so December 2026 and January 2027 never
/// mix — the Excel's formulas compared the month alone.
nonisolated struct Month: Hashable, Comparable, Codable, Sendable, CustomStringConvertible {
    let year: Int
    let month: Int

    init(year: Int, month: Int) {
        self.year = year
        self.month = month
    }

    init(_ day: Day) {
        self.init(year: day.year, month: day.month)
    }

    /// `yyyy-MM`
    init?(key: String) {
        guard let day = Day(key: key + "-01") else { return nil }
        self.init(day)
    }

    var key: String { String(format: "%04d-%02d", year, month) }
    var description: String { key }

    var firstDay: Day { Day(year: year, month: month, day: 1) }
    var lastDay: Day { firstDay.endOfMonth }

    func contains(_ day: Day) -> Bool { day.year == year && day.month == month }

    func adding(_ months: Int) -> Month {
        let index = year * 12 + (month - 1) + months
        return Month(year: index / 12, month: index % 12 + 1)
    }

    /// The day `number` of this month, or its last day when it has fewer.
    func day(_ number: Int) -> Day {
        Day(year: year, month: month, day: min(max(1, number), lastDay.day))
    }

    static func < (lhs: Month, rhs: Month) -> Bool {
        (lhs.year, lhs.month) < (rhs.year, rhs.month)
    }

    /// "Eylül 2026"
    var title: String { "\(TurkishFormat.monthName(month)) \(year)" }
}
