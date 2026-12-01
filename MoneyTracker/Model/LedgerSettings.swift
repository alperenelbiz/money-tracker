import Foundation
import SwiftData

/// The balance the ledger starts from. A row in the store rather than a
/// default, so it travels with the backup.
@Model
final class LedgerSettings {
    #Unique<LedgerSettings>([\.id])

    var id: UUID
    /// Kuruş; may be negative.
    var startingBalance: Int64
    var startingDay: String

    init(id: UUID = UUID(), startingBalance: Int64 = 0, startingDay: Day) {
        self.id = id
        self.startingBalance = startingBalance
        self.startingDay = startingDay.key
    }

    var start: Day { Day(key: startingDay) ?? Day(year: 2026, month: 1, day: 1) }
}
