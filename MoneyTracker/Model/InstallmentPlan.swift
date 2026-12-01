import Foundation
import SwiftData

/// One purchase paid over months: "Dolap", 3 × 500,01 TL. Each installment is
/// its own entry, on the month it is paid, so the monthly table shows what
/// actually left the account that month.
@Model
final class InstallmentPlan {
    #Unique<InstallmentPlan>([\.id])

    var id: UUID
    var title: String
    /// Kuruş, the whole purchase.
    var total: Int64
    var count: Int
    /// The first installment's day; the rest fall on the same day of the
    /// following months.
    var firstDay: String
    var category: FinanceCategory?
    var createdAt: Date

    @Relationship(deleteRule: .cascade, inverse: \LedgerEntry.plan)
    var entries: [LedgerEntry] = []

    init(id: UUID = UUID(), title: String, total: Int64, count: Int, firstDay: Day, category: FinanceCategory?, createdAt: Date = .now) {
        self.id = id
        self.title = title
        self.total = total
        self.count = count
        self.firstDay = firstDay.key
        self.category = category
        self.createdAt = createdAt
    }

    var start: Day { Day(key: firstDay) ?? Day(createdAt) }
}
