import Foundation
import SwiftData

/// Rent, a bill, a salary: something that comes every month on about the same
/// day. When its day comes it waits for approval; it never adds itself.
@Model
final class RecurringTemplate {
    #Unique<RecurringTemplate>([\.id])

    var id: UUID
    var title: String
    /// `EntryKind` raw value — income or expense.
    var kind: String
    var category: FinanceCategory?
    /// Kuruş. nil for bills, whose amount is asked each month.
    var amount: Int64?
    /// 1–31; a month without that day uses its last day.
    var dayOfMonth: Int
    var isActive: Bool
    /// `yyyy-MM` of every month approved or skipped.
    var handledMonths: [String] = []
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \LedgerEntry.template)
    var entries: [LedgerEntry] = []

    init(
        id: UUID = UUID(),
        title: String,
        kind: EntryKind,
        category: FinanceCategory?,
        amount: Int64?,
        dayOfMonth: Int,
        isActive: Bool = true,
        createdAt: Date = .now
    ) {
        self.id = id
        self.title = title
        self.kind = kind.rawValue
        self.category = category
        self.amount = amount
        self.dayOfMonth = dayOfMonth
        self.isActive = isActive
        self.createdAt = createdAt
    }

    var entryKind: EntryKind {
        get { EntryKind(rawValue: kind) ?? .expense }
        set { kind = newValue.rawValue }
    }

    var snapshot: Ledger.Template {
        Ledger.Template(
            id: id, dayOfMonth: dayOfMonth, isActive: isActive,
            handledMonths: Set(handledMonths), createdDay: Day(createdAt)
        )
    }
}

extension RecurringTemplate {
    static var allDescriptor: FetchDescriptor<RecurringTemplate> {
        FetchDescriptor(sortBy: [SortDescriptor(\RecurringTemplate.dayOfMonth), SortDescriptor(\RecurringTemplate.title)])
    }
}
