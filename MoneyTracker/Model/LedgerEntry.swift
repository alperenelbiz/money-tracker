import Foundation
import SwiftData

/// One movement of money on one day — the record the module exists to keep.
/// Schema version 3.
@Model
final class LedgerEntry {
    #Unique<LedgerEntry>([\.id])

    var id: UUID
    /// `EntryKind` raw value.
    var kind: String
    /// Kuruş, always positive; the kind says which way it went.
    var amount: Int64
    /// `yyyy-MM-dd`, the `Day` key.
    var day: String
    var note: String
    /// Empty for receivables (`lent`, `repaid`), which belong to a person.
    var category: FinanceCategory?
    var counterparty: String?
    var plan: InstallmentPlan?
    /// 1-based position in `plan`.
    var installmentIndex: Int?
    var template: RecurringTemplate?
    /// Where an imported entry came from (`excel:2026:gider:783`), so a
    /// second import of the same file adds nothing.
    var sourceKey: String?
    var createdAt: Date

    init(
        id: UUID = UUID(),
        kind: EntryKind,
        amount: Int64,
        day: Day,
        note: String,
        category: FinanceCategory? = nil,
        counterparty: String? = nil,
        sourceKey: String? = nil,
        createdAt: Date = .now
    ) {
        self.id = id
        self.kind = kind.rawValue
        self.amount = amount
        self.day = day.key
        self.note = note
        self.category = category
        self.counterparty = counterparty
        self.sourceKey = sourceKey
        self.createdAt = createdAt
    }

    var entryKind: EntryKind {
        get { EntryKind(rawValue: kind) ?? .expense }
        set { kind = newValue.rawValue }
    }

    var date: Day { Day(key: day) ?? Day(createdAt) }

    /// The values the pure maths needs, read once.
    var snapshot: Ledger.Entry {
        Ledger.Entry(
            id: id, kind: entryKind, amount: amount, day: date, note: note,
            categoryID: category?.id, counterparty: counterparty
        )
    }
}

extension LedgerEntry {
    static let listOrder: [SortDescriptor<LedgerEntry>] = [
        SortDescriptor(\LedgerEntry.day, order: .reverse), SortDescriptor(\LedgerEntry.createdAt, order: .reverse),
    ]

    static var allDescriptor: FetchDescriptor<LedgerEntry> {
        FetchDescriptor(sortBy: listOrder)
    }
}

/// Which way the money went. Income and expense are the table's two halves;
/// a receivable moves the balance but belongs to a person, not a category.
nonisolated enum EntryKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case income, expense
    /// Paid for someone else: out of the balance, not an expense.
    case lent
    /// Their money coming back: into the balance, not income.
    case repaid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .income: "Gelir"
        case .expense: "Gider"
        case .lent: "Başkası için"
        case .repaid: "Geri ödeme"
        }
    }

    /// +1 into the balance, -1 out of it.
    var sign: Int64 {
        switch self {
        case .income, .repaid: 1
        case .expense, .lent: -1
        }
    }

    var isReceivable: Bool { self == .lent || self == .repaid }

    /// The category kind an entry of this kind takes, if any.
    var categoryKind: CategoryKind? {
        switch self {
        case .income: .income
        case .expense: .expense
        case .lent, .repaid: nil
        }
    }
}
