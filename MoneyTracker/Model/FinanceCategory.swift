import Foundation
import SwiftData

/// "Market", in the group "Günlük". A used category is archived, never
/// deleted, so old entries keep their place in the monthly table.
@Model
final class FinanceCategory {
    #Unique<FinanceCategory>([\.id])

    var id: UUID
    var name: String
    /// `CategoryKind` raw value. A name is unique within its kind: income and
    /// expense can each have a "Yemek".
    var kind: String
    /// The group is only its name — "Ev", "Günlük" — kept with each category.
    var group: String
    var groupOrder: Int
    var sortOrder: Int
    var isArchived: Bool
    var createdAt: Date

    @Relationship(deleteRule: .nullify, inverse: \LedgerEntry.category)
    var entries: [LedgerEntry] = []

    init(
        id: UUID = UUID(),
        name: String,
        kind: CategoryKind,
        group: String,
        groupOrder: Int = 0,
        sortOrder: Int = 0,
        isArchived: Bool = false,
        createdAt: Date = .now
    ) {
        self.id = id
        self.name = name
        self.kind = kind.rawValue
        self.group = group
        self.groupOrder = groupOrder
        self.sortOrder = sortOrder
        self.isArchived = isArchived
        self.createdAt = createdAt
    }

    var categoryKind: CategoryKind {
        get { CategoryKind(rawValue: kind) ?? .expense }
        set { kind = newValue.rawValue }
    }

    var snapshot: Ledger.Category {
        Ledger.Category(id: id, name: name, kind: categoryKind, group: group, groupOrder: groupOrder, sortOrder: sortOrder, isArchived: isArchived)
    }
}

extension FinanceCategory {
    static let listOrder: [SortDescriptor<FinanceCategory>] = [
        SortDescriptor(\FinanceCategory.kind), SortDescriptor(\FinanceCategory.groupOrder),
        SortDescriptor(\FinanceCategory.sortOrder), SortDescriptor(\FinanceCategory.createdAt),
    ]

    static var allDescriptor: FetchDescriptor<FinanceCategory> {
        FetchDescriptor(sortBy: listOrder)
    }
}

nonisolated enum CategoryKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case income, expense

    var id: String { rawValue }

    var title: String {
        switch self {
        case .income: "Gelir"
        case .expense: "Gider"
        }
    }

    var entryKind: EntryKind {
        switch self {
        case .income: .income
        case .expense: .expense
        }
    }
}
