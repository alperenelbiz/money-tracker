import Foundation
import SwiftData
import WidgetKit

/// Every write to the ledger goes through here, so the rules live in one
/// place: amounts are positive kuruş, an income or expense has a category of
/// its own kind, a receivable has a person, and editing an installment plan
/// never rewrites what was already paid.
struct FinanceStore {
    let context: ModelContext
    var today: Day = .today()

    enum StoreError: Error, Equatable {
        case nonPositiveAmount
        case missingCategory
        case categoryKindMismatch
        case missingCounterparty
        case emptyName
        case duplicateName
        case categoryInUse
        case badInstallmentCount
        case nothingLeftToPay
    }

    static let installmentRange = 2...36

    // MARK: Reading

    func settings() throws -> LedgerSettings {
        if let existing = try context.fetch(FetchDescriptor<LedgerSettings>()).first { return existing }
        let settings = LedgerSettings(startingDay: today.startOfYear)
        context.insert(settings)
        try commit()
        return settings
    }

    func allEntries() throws -> [LedgerEntry] {
        try context.fetch(LedgerEntry.allDescriptor)
    }

    func allCategories() throws -> [FinanceCategory] {
        try context.fetch(FinanceCategory.allDescriptor)
    }

    func categories(_ kind: CategoryKind, includeArchived: Bool = false) throws -> [FinanceCategory] {
        try allCategories().filter { $0.categoryKind == kind && (includeArchived || !$0.isArchived) }
    }

    func templates() throws -> [RecurringTemplate] {
        try context.fetch(RecurringTemplate.allDescriptor)
    }

    /// The whole ledger as plain values for `Ledger`'s maths.
    func ledger() throws -> Ledger {
        let settings = try settings()
        return Ledger(
            entries: try allEntries().map(\.snapshot),
            startingBalance: settings.startingBalance,
            startingDay: settings.start,
            today: today
        )
    }

    // MARK: Entries

    @discardableResult
    func add(
        _ kind: EntryKind,
        amount: Int64,
        on day: Day,
        note: String,
        category: FinanceCategory?,
        counterparty: String? = nil
    ) throws -> LedgerEntry {
        let (category, person) = try validated(kind, amount: amount, category: category, counterparty: counterparty)
        let entry = LedgerEntry(kind: kind, amount: amount, day: day, note: Self.clean(note) ?? "", category: category, counterparty: person)
        context.insert(entry)
        try commit()
        return entry
    }

    func update(
        _ entry: LedgerEntry,
        kind: EntryKind,
        amount: Int64,
        on day: Day,
        note: String,
        category: FinanceCategory?,
        counterparty: String? = nil
    ) throws {
        let (category, person) = try validated(kind, amount: amount, category: category, counterparty: counterparty)
        // The plan's total is its installments' sum, so "Planın tamamı" later
        // splits what is really left.
        if let plan = entry.plan { plan.total += amount - entry.amount }
        entry.entryKind = kind
        entry.amount = amount
        entry.day = day.key
        entry.note = Self.clean(note) ?? ""
        entry.category = category
        entry.counterparty = person
        try commit()
    }

    func delete(_ entry: LedgerEntry) throws {
        if let plan = entry.plan {
            plan.total -= entry.amount
            plan.count -= 1
            context.delete(entry)
            if plan.count <= 0 { context.delete(plan) }
        } else {
            context.delete(entry)
        }
        try commit()
    }

    private func validated(
        _ kind: EntryKind,
        amount: Int64,
        category: FinanceCategory?,
        counterparty: String?
    ) throws -> (FinanceCategory?, String?) {
        guard amount > 0 else { throw StoreError.nonPositiveAmount }
        if kind.isReceivable {
            guard let person = Self.clean(counterparty) else { throw StoreError.missingCounterparty }
            return (nil, person)
        }
        guard let category else { throw StoreError.missingCategory }
        guard category.categoryKind.entryKind == kind else { throw StoreError.categoryKindMismatch }
        return (category, nil)
    }

    // MARK: Installments

    /// One purchase paid in `count` monthly parts, the first on `firstDay`.
    @discardableResult
    func addInstallments(title: String, total: Int64, count: Int, firstDay: Day, category: FinanceCategory?) throws -> InstallmentPlan {
        guard Self.installmentRange.contains(count) else { throw StoreError.badInstallmentCount }
        guard total >= Int64(count) else { throw StoreError.nonPositiveAmount }
        _ = try validated(.expense, amount: total, category: category, counterparty: nil)
        let name = Self.clean(title) ?? ""
        let plan = InstallmentPlan(title: name, total: total, count: count, firstDay: firstDay, category: category)
        context.insert(plan)
        let parts = Ledger.split(total, into: count)
        for (index, day) in Ledger.installmentDays(from: firstDay, count: count).enumerated() {
            insertInstallment(plan, index: index + 1, of: count, amount: parts[index], day: day)
        }
        try commit()
        return plan
    }

    /// "Planın tamamı": installments already due stay as they were paid; the
    /// ones still to come are rebuilt from what is left of the new total.
    func updatePlan(_ plan: InstallmentPlan, title: String, total: Int64, count: Int, category: FinanceCategory?) throws {
        guard Self.installmentRange.contains(count) else { throw StoreError.badInstallmentCount }
        _ = try validated(.expense, amount: total, category: category, counterparty: nil)
        let paid = plan.entries.filter { $0.date <= today }.sorted { ($0.installmentIndex ?? 0) < ($1.installmentIndex ?? 0) }
        let paidTotal = paid.reduce(Int64(0)) { $0 + $1.amount }
        let remainingCount = count - paid.count
        let remainingTotal = total - paidTotal
        guard remainingCount > 0 else { throw StoreError.nothingLeftToPay }
        guard remainingTotal >= Int64(remainingCount) else { throw StoreError.nonPositiveAmount }

        for entry in plan.entries where entry.date > today { context.delete(entry) }
        let name = Self.clean(title) ?? ""
        plan.title = name
        plan.total = total
        plan.count = count
        plan.category = category
        // Numbered by position: an installment deleted on its own leaves no gap.
        for (offset, entry) in paid.enumerated() {
            entry.installmentIndex = offset + 1
            entry.note = "\(name) \(offset + 1)/\(count)"
            entry.category = category
        }
        // The rest come monthly after the last paid one, on the plan's day,
        // and are still to come: none lands on or before today.
        var first = paid.last.map { Month($0.date).adding(1).day(plan.start.day) } ?? plan.start
        while first <= today { first = Month(first).adding(1).day(plan.start.day) }
        let days = Ledger.installmentDays(from: first, count: remainingCount)
        let parts = Ledger.split(remainingTotal, into: remainingCount)
        for (offset, day) in days.enumerated() {
            insertInstallment(plan, index: paid.count + offset + 1, of: count, amount: parts[offset], day: day)
        }
        try commit()
    }

    /// Drops the installments still to come (a cancelled or paid-off plan);
    /// `everything` removes the paid ones too.
    func deletePlan(_ plan: InstallmentPlan, everything: Bool) throws {
        if everything {
            context.delete(plan)
        } else {
            let future = plan.entries.filter { $0.date > today }
            for entry in future {
                plan.total -= entry.amount
                context.delete(entry)
            }
            plan.count -= future.count
            if plan.count <= 0 { context.delete(plan) }
        }
        try commit()
    }

    private func insertInstallment(_ plan: InstallmentPlan, index: Int, of count: Int, amount: Int64, day: Day) {
        let entry = LedgerEntry(kind: .expense, amount: amount, day: day, note: "\(plan.title) \(index)/\(count)", category: plan.category)
        entry.plan = plan
        entry.installmentIndex = index
        context.insert(entry)
    }

    // MARK: Categories

    @discardableResult
    func addCategory(name: String, kind: CategoryKind, group: String) throws -> FinanceCategory {
        guard let name = Self.clean(name), let group = Self.clean(group) else { throw StoreError.emptyName }
        let existing = try categories(kind, includeArchived: true)
        guard !existing.contains(where: { TextFold.fold($0.name) == TextFold.fold(name) }) else { throw StoreError.duplicateName }
        let sameGroup = existing.filter { TextFold.fold($0.group) == TextFold.fold(group) }
        let groupOrder = sameGroup.first?.groupOrder ?? ((existing.map(\.groupOrder).max() ?? -1) + 1)
        let sortOrder = (sameGroup.map(\.sortOrder).max() ?? -1) + 1
        let category = FinanceCategory(name: name, kind: kind, group: sameGroup.first?.group ?? group, groupOrder: groupOrder, sortOrder: sortOrder)
        context.insert(category)
        try commit()
        return category
    }

    func rename(_ category: FinanceCategory, to name: String) throws {
        guard let name = Self.clean(name) else { throw StoreError.emptyName }
        let others = try categories(category.categoryKind, includeArchived: true).filter { $0.id != category.id }
        guard !others.contains(where: { TextFold.fold($0.name) == TextFold.fold(name) }) else { throw StoreError.duplicateName }
        category.name = name
        try commit()
    }

    func setArchived(_ archived: Bool, _ category: FinanceCategory) throws {
        category.isArchived = archived
        try commit()
    }

    /// Only a category nothing was ever filed under can go — no entry, template
    /// or installment plan; a used one is archived.
    func deleteCategory(_ category: FinanceCategory) throws {
        guard category.entries.isEmpty else { throw StoreError.categoryInUse }
        let id = category.id
        guard try !templates().contains(where: { $0.category?.id == id }),
              try !context.fetch(FetchDescriptor<InstallmentPlan>()).contains(where: { $0.category?.id == id })
        else { throw StoreError.categoryInUse }
        context.delete(category)
        try commit()
    }

    /// Renumbers `categories` in the order given, within their group.
    func reorder(_ categories: [FinanceCategory]) throws {
        for (index, category) in categories.enumerated() where category.sortOrder != index {
            category.sortOrder = index
        }
        try commit()
    }

    // MARK: Templates

    @discardableResult
    func addTemplate(title: String, kind: EntryKind, category: FinanceCategory?, amount: Int64?, dayOfMonth: Int) throws -> RecurringTemplate {
        guard let title = Self.clean(title) else { throw StoreError.emptyName }
        _ = try validated(kind, amount: amount ?? 1, category: category, counterparty: nil)
        let template = RecurringTemplate(
            title: title, kind: kind, category: category, amount: amount,
            dayOfMonth: min(31, max(1, dayOfMonth)), createdAt: today.date()
        )
        context.insert(template)
        try commit()
        return template
    }

    func updateTemplate(_ template: RecurringTemplate, title: String, kind: EntryKind, category: FinanceCategory?, amount: Int64?, dayOfMonth: Int, isActive: Bool) throws {
        guard let title = Self.clean(title) else { throw StoreError.emptyName }
        _ = try validated(kind, amount: amount ?? 1, category: category, counterparty: nil)
        template.title = title
        template.entryKind = kind
        template.category = category
        template.amount = amount
        template.dayOfMonth = min(31, max(1, dayOfMonth))
        if isActive && !template.isActive {
            // Back from a pause: the months it sat paused are settled, so only
            // this month on is asked for.
            var month = Month(Day(template.createdAt))
            while month < Month(today) {
                if !template.handledMonths.contains(month.key) { template.handledMonths.append(month.key) }
                month = month.adding(1)
            }
        }
        template.isActive = isActive
        try commit()
    }

    func deleteTemplate(_ template: RecurringTemplate) throws {
        context.delete(template)
        try commit()
    }

    func pending() throws -> [Ledger.Due] {
        Ledger.pending(try templates().map(\.snapshot), today: today)
    }

    /// Adds the month's entry from the template, at `amount` (the template's
    /// own when nil), and marks the month handled.
    @discardableResult
    func approve(_ template: RecurringTemplate, month: Month, amount: Int64?) throws -> LedgerEntry {
        guard let amount = amount ?? template.amount else { throw StoreError.nonPositiveAmount }
        let day = month.day(template.dayOfMonth)
        let (category, _) = try validated(template.entryKind, amount: amount, category: template.category, counterparty: nil)
        let entry = LedgerEntry(kind: template.entryKind, amount: amount, day: day, note: template.title, category: category)
        entry.template = template
        context.insert(entry)
        markHandled(template, month)
        try commit()
        return entry
    }

    func skip(_ template: RecurringTemplate, month: Month) throws {
        markHandled(template, month)
        try commit()
    }

    private func markHandled(_ template: RecurringTemplate, _ month: Month) {
        if !template.handledMonths.contains(month.key) { template.handledMonths.append(month.key) }
    }

    // MARK: Balance

    func setStartingBalance(_ amount: Int64, on day: Day) throws {
        let settings = try settings()
        settings.startingBalance = amount
        settings.startingDay = day.key
        try commit()
    }

    /// The month-end interest the reconciliation found: an income entry in
    /// "Yatırımlar" on the month's last day (or today, for the running month).
    @discardableResult
    func addInterest(_ amount: Int64, for month: Month) throws -> LedgerEntry {
        let category = try interestCategory()
        let day = min(month.lastDay, max(today, month.firstDay))
        return try add(.income, amount: amount, on: day, note: "\(TurkishFormat.monthName(month.month)) Vade Getirisi", category: category)
    }

    private func interestCategory() throws -> FinanceCategory {
        if let existing = try categories(.income, includeArchived: true).first(where: { TextFold.fold($0.name) == TextFold.fold("Yatırımlar") }) {
            return existing
        }
        return try addCategory(name: "Yatırımlar", kind: .income, group: "Diğer")
    }

    /// The person paid back `amount` (all that is open when nil).
    @discardableResult
    func repay(_ person: String, amount: Int64, on day: Day) throws -> LedgerEntry {
        try add(.repaid, amount: amount, on: day, note: "Geri ödeme", category: nil, counterparty: person)
    }

    // MARK: Helpers

    static func clean(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return nil }
        return trimmed.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Saves, then tells the widget its month is stale.
    private func commit() throws {
        do {
            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
        } catch {
            context.rollback()
            throw error
        }
    }
}
