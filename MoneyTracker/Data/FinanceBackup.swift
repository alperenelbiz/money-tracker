import Foundation
import SwiftData
import WidgetKit

/// The ledger file format: improve.me's one-off Excel import (written by its
/// `scripts/export_finance.py`) and the app's own backup are the same shape.
///
/// Entries point at categories, plans and templates through `ref`s local to
/// the file. Amounts are kuruş. An Excel file also carries `hints` — things
/// the script found but only a person should decide — which the import shows
/// as choices; a backup has none.
nonisolated struct FinanceBackup: Codable, Equatable, Sendable {
    /// improve.me wrote this name; keep it so its exports still import.
    static let formatName = "improve.me.finance"
    static let currentVersion = 1

    var format: String = FinanceBackup.formatName
    var version: Int = FinanceBackup.currentVersion
    var exportedAt: Date
    var startingBalance: Int64?
    var startingDay: String?
    var categories: [CategoryRecord]
    var plans: [PlanRecord] = []
    var templates: [TemplateRecord] = []
    var entries: [EntryRecord]
    var hints: Hints? = nil

    struct CategoryRecord: Codable, Equatable, Sendable {
        var ref: String
        var id: UUID? = nil
        var name: String
        var kind: CategoryKind
        var group: String
        var groupOrder: Int
        var sortOrder: Int
        var isArchived: Bool = false
    }

    struct PlanRecord: Codable, Equatable, Sendable {
        var ref: String
        var id: UUID? = nil
        var title: String
        var total: Int64
        var count: Int
        var firstDay: String
        var categoryRef: String?
    }

    struct TemplateRecord: Codable, Equatable, Sendable {
        var ref: String
        var id: UUID? = nil
        var title: String
        var kind: EntryKind
        var categoryRef: String?
        var amount: Int64?
        var dayOfMonth: Int
        var isActive: Bool = true
        var handledMonths: [String] = []
        var createdAt: Date? = nil
    }

    struct EntryRecord: Codable, Equatable, Sendable {
        var id: UUID? = nil
        var sourceKey: String? = nil
        var kind: EntryKind
        var amount: Int64
        var day: String
        var note: String
        var categoryRef: String? = nil
        var counterparty: String? = nil
        var planRef: String? = nil
        var installmentIndex: Int? = nil
        var templateRef: String? = nil
        var createdAt: Date? = nil
    }

    struct Hints: Codable, Equatable, Sendable {
        /// Rows the sheet left without an amount; imported only if one is typed.
        var blankAmounts: [BlankAmount] = []
        /// Fixes the script already made, listed so the summary can show them.
        var corrections: [Correction] = []
        /// Spellings of one description ("Gunes Firin", "Güneş Fırın").
        var merges: [Merge] = []
        /// Entries that look monthly: rent, bills, salary.
        var templates: [TemplateRecord] = []
        /// Money paid for someone and the money that came back.
        var receivables: [ReceivablePair] = []
    }

    struct BlankAmount: Codable, Equatable, Sendable {
        var sourceKey: String
        var kind: EntryKind
        var day: String
        var note: String
        var categoryRef: String?
    }

    struct Correction: Codable, Equatable, Sendable {
        var sourceKey: String
        var from: String
        var to: String
    }

    struct Merge: Codable, Equatable, Sendable {
        var to: String
        var from: [String]
        var count: Int
    }

    /// One expense that was really money lent — whole, or split between
    /// several people as with a shared shopping trip — and the incomes that
    /// were really it coming back.
    struct ReceivablePair: Codable, Equatable, Sendable {
        var expenseKey: String
        var shares: [Share]

        struct Share: Codable, Equatable, Sendable {
            var counterparty: String
            var amount: Int64
            var repaidKey: String?
        }
    }

    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        // Milliseconds survive the round trip; plain `.iso8601` drops them.
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }()

    static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter()
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Tarih okunamadı: \(text)"))
        }
        return decoder
    }()
}

enum FinanceBackupError: LocalizedError, Equatable {
    case unreadable
    case wrongFormat
    case newerVersion(Int)
    case unknownRef(String)
    case badDay(String)
    case badAmount(String)
    case duplicateRef(String)
    case emptyName

    var errorDescription: String? {
        switch self {
        case .unreadable: "Dosya okunamadı. improve.me'den ya da Money Tracker'dan alınmış bir gelir-gider JSON dosyası seç."
        case .wrongFormat: "Bu dosya bir gelir-gider yedeği değil."
        case .newerVersion(let v): "Bu yedek uygulamanın daha yeni bir sürümüyle alınmış (sürüm \(v)). Önce uygulamayı güncelle."
        case .unknownRef(let ref): "Dosyada, listede olmayan bir kategoriye ya da plana (\(ref)) ait hareket var. Hiçbir şey aktarılmadı."
        case .badDay(let day): "Dosyada geçersiz bir tarih var: \(day). Hiçbir şey aktarılmadı."
        case .badAmount(let what): "Dosyada tutarı geçersiz bir hareket var (\(what)). Hiçbir şey aktarılmadı."
        case .duplicateRef(let ref): "Dosyada aynı kayıt iki kez geçiyor (\(ref)). Hiçbir şey aktarılmadı."
        case .emptyName: "Dosyada adı boş bir kategori var. Hiçbir şey aktarılmadı."
        }
    }
}

/// What an import would do, worked out before anything is written, plus the
/// choices a person makes on the summary screen.
struct FinanceImportPlan {
    let backup: FinanceBackup
    /// The category already in the store each file category matches, if any.
    let categoryMatches: [String: FinanceCategory?]
    let newEntries: [FinanceBackup.EntryRecord]
    let alreadyPresent: Int
    /// Plans and templates the store already has, by file ref.
    let existingPlans: [String: InstallmentPlan]
    let existingTemplates: Set<String>
    /// New rows that may be money the phone already has, by index into
    /// `newEntries`: an entry typed in with the same kind, day and amount, or a
    /// template approved in the row's category that month. Left out unless
    /// picked in `Choices.importTwins`.
    var twins: [Int: LedgerEntry] = [:]
    /// Receivable suggestions whose expense an earlier import brought in:
    /// that import already decided them, so they are shown but never applied.
    var settledReceivables: Set<Int> = []

    var newCategoryCount: Int { categoryMatches.values.count { $0 == nil } }
    var hints: FinanceBackup.Hints { backup.hints ?? .init() }

    struct Choices {
        /// Typed amounts for blank rows, by source key.
        var blankAmounts: [String: Int64] = [:]
        var merges: Set<Int> = []
        var templates: Set<Int> = []
        var receivables: Set<Int> = []
        /// Indices of `twins` to import anyway.
        var importTwins: Set<Int> = []
    }

    /// What `apply` writes with these choices.
    func importedCount(_ choices: Choices) -> Int {
        newEntries.count - twins.keys.count { !choices.importTwins.contains($0) }
    }

    /// The summary starts with every suggestion picked; a person unticks.
    var defaultChoices: Choices {
        Choices(
            merges: Set(hints.merges.indices),
            templates: Set(hints.templates.indices),
            receivables: Set(hints.receivables.indices).subtracting(settledReceivables)
        )
    }
}

struct FinanceBackupService {
    let context: ModelContext
    var today: Day = .today()

    private var store: FinanceStore { FinanceStore(context: context, today: today) }

    // MARK: Export

    func makeBackup(now: Date = .now) throws -> FinanceBackup {
        let settings = try store.settings()
        let categories = try store.allCategories()
        let plans = try context.fetch(FetchDescriptor<InstallmentPlan>(sortBy: [SortDescriptor(\.firstDay), SortDescriptor(\.title)]))
        let templates = try store.templates()
        // By day and id: a restored date keeps only milliseconds, so ordering by
        // it could flip two entries made in the same millisecond.
        let entries = try store.allEntries().sorted { ($0.day, $0.id.uuidString) < ($1.day, $1.id.uuidString) }
        return FinanceBackup(
            exportedAt: now,
            startingBalance: settings.startingBalance,
            startingDay: settings.startingDay,
            categories: categories.map {
                .init(ref: $0.id.uuidString, id: $0.id, name: $0.name, kind: $0.categoryKind, group: $0.group,
                      groupOrder: $0.groupOrder, sortOrder: $0.sortOrder, isArchived: $0.isArchived)
            },
            plans: plans.map {
                .init(ref: $0.id.uuidString, id: $0.id, title: $0.title, total: $0.total, count: $0.count,
                      firstDay: $0.firstDay, categoryRef: $0.category?.id.uuidString)
            },
            templates: templates.map {
                .init(ref: $0.id.uuidString, id: $0.id, title: $0.title, kind: $0.entryKind, categoryRef: $0.category?.id.uuidString,
                      amount: $0.amount, dayOfMonth: $0.dayOfMonth, isActive: $0.isActive,
                      handledMonths: $0.handledMonths.sorted(), createdAt: $0.createdAt)
            },
            entries: entries.map {
                .init(id: $0.id, sourceKey: $0.sourceKey, kind: $0.entryKind, amount: $0.amount, day: $0.day, note: $0.note,
                      categoryRef: $0.category?.id.uuidString, counterparty: $0.counterparty, planRef: $0.plan?.id.uuidString,
                      installmentIndex: $0.installmentIndex, templateRef: $0.template?.id.uuidString, createdAt: $0.createdAt)
            }
        )
    }

    func exportData(now: Date = .now) throws -> Data {
        try FinanceBackup.encoder.encode(makeBackup(now: now))
    }

    /// Semicolons and a decimal comma, which Excel in Turkish reads as columns.
    func exportCSV() throws -> Data {
        var lines = ["Tarih;Tür;Grup;Kategori;Açıklama;Kişi;Tutar"]
        for entry in try store.allEntries().sorted(by: { ($0.day, $0.createdAt) < ($1.day, $1.createdAt) }) {
            let fields = [
                entry.day, entry.entryKind.title, entry.category?.group ?? "", entry.category?.name ?? "",
                entry.note, entry.counterparty ?? "", Money.format(entry.amount, unit: false).replacingOccurrences(of: ".", with: ""),
            ]
            lines.append(fields.map(Self.csvField).joined(separator: ";"))
        }
        return Data(("\u{FEFF}" + lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    private static func csvField(_ text: String) -> String {
        guard text.contains(where: { $0 == ";" || $0 == "\"" || $0.isNewline }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    // MARK: Import

    static func decode(_ data: Data) throws -> FinanceBackup {
        let backup: FinanceBackup
        do {
            backup = try FinanceBackup.decoder.decode(FinanceBackup.self, from: data)
        } catch {
            if let probe = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               probe["format"] as? String != FinanceBackup.formatName {
                throw FinanceBackupError.wrongFormat
            }
            throw FinanceBackupError.unreadable
        }
        guard backup.format == FinanceBackup.formatName else { throw FinanceBackupError.wrongFormat }
        guard backup.version <= FinanceBackup.currentVersion else { throw FinanceBackupError.newerVersion(backup.version) }
        return backup
    }

    /// Validates the whole file and matches it against the store. Throws
    /// before anything is written, so a bad file changes nothing.
    func plan(_ backup: FinanceBackup) throws -> FinanceImportPlan {
        var categoryRefs = Set<String>()
        for record in backup.categories {
            guard categoryRefs.insert(record.ref).inserted else { throw FinanceBackupError.duplicateRef(record.ref) }
            guard FinanceStore.clean(record.name) != nil, FinanceStore.clean(record.group) != nil else { throw FinanceBackupError.emptyName }
        }
        var planRefs = Set<String>()
        for record in backup.plans {
            guard planRefs.insert(record.ref).inserted else { throw FinanceBackupError.duplicateRef(record.ref) }
            guard Day(key: record.firstDay) != nil else { throw FinanceBackupError.badDay(record.firstDay) }
            try checkRef(record.categoryRef, in: categoryRefs)
        }
        let templateRefs = Set(backup.templates.map(\.ref))
        for record in backup.templates + (backup.hints?.templates ?? []) {
            try checkRef(record.categoryRef, in: categoryRefs)
        }
        for record in backup.entries {
            guard Day(key: record.day) != nil else { throw FinanceBackupError.badDay(record.day) }
            guard record.amount > 0 else { throw FinanceBackupError.badAmount("\(record.day) \(record.note)") }
            try checkRef(record.categoryRef, in: categoryRefs)
            try checkRef(record.planRef, in: planRefs)
            try checkRef(record.templateRef, in: templateRefs)
            if record.kind.isReceivable {
                guard FinanceStore.clean(record.counterparty) != nil else { throw FinanceBackupError.badAmount("\(record.day) \(record.note)") }
            } else {
                guard let ref = record.categoryRef,
                      backup.categories.first(where: { $0.ref == ref })?.kind.entryKind == record.kind
                else { throw FinanceBackupError.unknownRef(record.categoryRef ?? record.note) }
            }
        }
        for blank in backup.hints?.blankAmounts ?? [] {
            guard Day(key: blank.day) != nil else { throw FinanceBackupError.badDay(blank.day) }
            guard let ref = blank.categoryRef, !blank.kind.isReceivable,
                  backup.categories.first(where: { $0.ref == ref })?.kind.entryKind == blank.kind
            else { throw FinanceBackupError.unknownRef(blank.categoryRef ?? blank.note) }
        }
        if let startingDay = backup.startingDay, Day(key: startingDay) == nil { throw FinanceBackupError.badDay(startingDay) }

        let existingCategories = try store.allCategories()
        let categoryMatches = Dictionary(uniqueKeysWithValues: backup.categories.map { record in
            (record.ref, existingCategories.first { category in
                if let id = record.id, category.id == id { return true }
                return category.categoryKind == record.kind && TextFold.fold(category.name) == TextFold.fold(record.name)
            })
        })

        let existingEntries = try store.allEntries()
        let ids = Set(existingEntries.map(\.id))
        let sources = Set(existingEntries.compactMap(\.sourceKey))
        var fresh: [FinanceBackup.EntryRecord] = []
        var present = 0
        for record in backup.entries {
            if record.id.map(ids.contains) == true || record.sourceKey.map(sources.contains) == true {
                present += 1
            } else {
                fresh.append(record)
            }
        }

        let categoryNames = Dictionary(uniqueKeysWithValues: backup.categories.map { ($0.ref, TextFold.fold($0.name)) })
        var twins: [Int: LedgerEntry] = [:]
        var claimed = Set<UUID>()
        for (index, record) in fresh.enumerated() {
            guard let day = Day(key: record.day) else { continue }
            let twin = existingEntries.first { entry in
                guard entry.sourceKey == nil, !claimed.contains(entry.id), entry.entryKind == record.kind else { return false }
                if entry.date == day && entry.amount == record.amount { return true }
                guard let template = entry.template, Month(entry.date) == Month(day), let ref = record.categoryRef else { return false }
                return template.category.map { TextFold.fold($0.name) } == categoryNames[ref]
            }
            if let twin {
                twins[index] = twin
                claimed.insert(twin.id)
            }
        }

        let plans = try context.fetch(FetchDescriptor<InstallmentPlan>())
        var existingPlans: [String: InstallmentPlan] = [:]
        for record in backup.plans {
            existingPlans[record.ref] = plans.first { plan in
                if let id = record.id, plan.id == id { return true }
                return plan.title == record.title && plan.firstDay == record.firstDay && plan.count == record.count
            }
        }
        let templates = try store.templates()
        let existingTemplates = Set((backup.templates + (backup.hints?.templates ?? [])).filter { record in
            templates.contains { template in
                if let id = record.id, template.id == id { return true }
                return TextFold.fold(template.title) == TextFold.fold(record.title) && template.entryKind == record.kind
                    && template.dayOfMonth == record.dayOfMonth && template.category?.name == backup.categories.first { $0.ref == record.categoryRef }?.name
            }
        }.map(\.ref))

        return FinanceImportPlan(
            backup: backup, categoryMatches: categoryMatches, newEntries: fresh, alreadyPresent: present,
            existingPlans: existingPlans, existingTemplates: existingTemplates, twins: twins,
            settledReceivables: Set((backup.hints?.receivables ?? []).indices.filter { sources.contains(backup.hints!.receivables[$0].expenseKey) })
        )
    }

    private func checkRef(_ ref: String?, in refs: Set<String>) throws {
        if let ref, !refs.contains(ref) { throw FinanceBackupError.unknownRef(ref) }
    }

    /// Writes the plan and the choices in one save; on failure the context is
    /// rolled back and nothing changes.
    /// Returns how many entries it wrote.
    @discardableResult
    func apply(_ plan: FinanceImportPlan, choices: FinanceImportPlan.Choices) throws -> Int {
        let backup = plan.backup
        let hints = plan.hints
        do {
            if let balance = backup.startingBalance, let key = backup.startingDay, let day = Day(key: key) {
                let settings = try store.settings()
                settings.startingBalance = balance
                settings.startingDay = day.key
            }

            var categories: [String: FinanceCategory] = [:]
            for record in backup.categories {
                if let match = plan.categoryMatches[record.ref] ?? nil {
                    // Already here: its group, order and archive state are the
                    // app's now, not the file's.
                    categories[record.ref] = match
                    continue
                }
                let category = FinanceCategory(
                    id: record.id ?? UUID(), name: FinanceStore.clean(record.name)!, kind: record.kind,
                    group: FinanceStore.clean(record.group)!, groupOrder: record.groupOrder, sortOrder: record.sortOrder
                )
                category.isArchived = record.isArchived
                context.insert(category)
                categories[record.ref] = category
            }

            var plans: [String: InstallmentPlan] = [:]
            for record in backup.plans {
                if let existing = plan.existingPlans[record.ref] {
                    plans[record.ref] = existing
                    continue
                }
                let installment = InstallmentPlan(
                    id: record.id ?? UUID(), title: record.title, total: record.total, count: record.count,
                    firstDay: Day(key: record.firstDay)!, category: record.categoryRef.flatMap { categories[$0] }
                )
                context.insert(installment)
                plans[record.ref] = installment
            }

            var templates: [String: RecurringTemplate] = [:]
            let chosenHints = hints.templates.enumerated().filter { choices.templates.contains($0.offset) }.map(\.element)
            for record in backup.templates + chosenHints where !plan.existingTemplates.contains(record.ref) {
                let template = RecurringTemplate(
                    id: record.id ?? UUID(), title: record.title, kind: record.kind,
                    category: record.categoryRef.flatMap { categories[$0] }, amount: record.amount,
                    dayOfMonth: min(31, max(1, record.dayOfMonth)), isActive: record.isActive,
                    createdAt: record.createdAt ?? today.date()
                )
                template.handledMonths = record.handledMonths
                context.insert(template)
                templates[record.ref] = template
            }

            var renames: [String: String] = [:]
            for (index, merge) in hints.merges.enumerated() where choices.merges.contains(index) {
                for spelling in merge.from { renames[spelling] = merge.to }
            }

            var bySource: [String: LedgerEntry] = [:]
            for entry in try store.allEntries() {
                if let key = entry.sourceKey { bySource[key] = entry }
            }
            var records = plan.newEntries.enumerated()
                .filter { plan.twins[$0.offset] == nil || choices.importTwins.contains($0.offset) }
                .map(\.element)
            for blank in hints.blankAmounts {
                guard let amount = choices.blankAmounts[blank.sourceKey], amount > 0, bySource[blank.sourceKey] == nil else { continue }
                records.append(.init(sourceKey: blank.sourceKey, kind: blank.kind, amount: amount, day: blank.day,
                                     note: blank.note, categoryRef: blank.categoryRef))
            }
            var inserted: [LedgerEntry] = []
            for record in records {
                let note = FinanceStore.clean(record.note) ?? ""
                let entry = LedgerEntry(
                    id: record.id ?? UUID(), kind: record.kind, amount: record.amount, day: Day(key: record.day)!,
                    note: renames[note] ?? note, category: record.categoryRef.flatMap { categories[$0] },
                    counterparty: FinanceStore.clean(record.counterparty), sourceKey: record.sourceKey,
                    createdAt: record.createdAt ?? .now
                )
                entry.plan = record.planRef.flatMap { plans[$0] }
                entry.installmentIndex = record.installmentIndex
                entry.template = record.templateRef.flatMap { templates[$0] }
                context.insert(entry)
                inserted.append(entry)
                if let key = record.sourceKey { bySource[key] = entry }
            }

            // Only an expense this import wrote is split: one an earlier import
            // brought in was split, or kept whole, back then.
            let written = Set(inserted.compactMap(\.sourceKey))
            for (index, pair) in hints.receivables.enumerated()
            where choices.receivables.contains(index) && !plan.settledReceivables.contains(index) && written.contains(pair.expenseKey) {
                applyReceivable(pair, bySource)
            }

            // A row that is a template's money settles the template's month, so
            // it stops asking for what the file already brought in. A row is
            // the template's when it is the only template of its kind in that
            // category, or its description names the template.
            let allTemplates = try store.templates()
            for template in allTemplates {
                guard let category = template.category else { continue }
                let siblings = allTemplates.filter { $0.category?.id == category.id && $0.entryKind == template.entryKind }
                let since = Month(Day(template.createdAt))
                let title = TextFold.fold(template.title)
                for entry in inserted where entry.entryKind == template.entryKind && entry.category?.id == category.id {
                    guard siblings.count == 1 || TextFold.fold(entry.note).contains(title) else { continue }
                    let month = Month(entry.date)
                    if month >= since && !template.handledMonths.contains(month.key) { template.handledMonths.append(month.key) }
                }
            }

            try context.save()
            WidgetCenter.shared.reloadAllTimelines()
            return inserted.count
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Turns the lent part of the expense into receivables, one per person,
    /// and each repayment from income into a repayment. What is left of the
    /// expense — your own share — stays an expense.
    private func applyReceivable(_ pair: FinanceBackup.ReceivablePair, _ bySource: [String: LedgerEntry]) {
        guard let expense = bySource[pair.expenseKey], expense.entryKind == .expense else { return }
        let lent = pair.shares.reduce(Int64(0)) { $0 + $1.amount }
        guard lent > 0, lent <= expense.amount else { return }
        for share in pair.shares {
            if let key = share.repaidKey, let income = bySource[key], income.entryKind == .income {
                income.entryKind = .repaid
                income.category = nil
                income.counterparty = share.counterparty
            }
        }
        if pair.shares.count == 1 && lent == expense.amount {
            expense.entryKind = .lent
            expense.category = nil
            expense.counterparty = pair.shares[0].counterparty
            return
        }
        for share in pair.shares {
            let part = LedgerEntry(kind: .lent, amount: share.amount, day: expense.date, note: expense.note,
                                   counterparty: share.counterparty, sourceKey: nil, createdAt: expense.createdAt)
            context.insert(part)
        }
        if lent == expense.amount {
            context.delete(expense)
        } else {
            expense.amount -= lent
        }
    }
}

// A field with a default may be missing from the file: the synthesized
// decoder would demand it, so these read it if present.

nonisolated extension FinanceBackup {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decode(String.self, forKey: .format)
        version = try c.decode(Int.self, forKey: .version)
        exportedAt = try c.decode(Date.self, forKey: .exportedAt)
        startingBalance = try c.decodeIfPresent(Int64.self, forKey: .startingBalance)
        startingDay = try c.decodeIfPresent(String.self, forKey: .startingDay)
        categories = try c.decodeIfPresent([CategoryRecord].self, forKey: .categories) ?? []
        plans = try c.decodeIfPresent([PlanRecord].self, forKey: .plans) ?? []
        templates = try c.decodeIfPresent([TemplateRecord].self, forKey: .templates) ?? []
        entries = try c.decodeIfPresent([EntryRecord].self, forKey: .entries) ?? []
        hints = try c.decodeIfPresent(Hints.self, forKey: .hints)
    }
}

nonisolated extension FinanceBackup.CategoryRecord {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = try c.decode(String.self, forKey: .ref)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        kind = try c.decode(CategoryKind.self, forKey: .kind)
        group = try c.decode(String.self, forKey: .group)
        groupOrder = try c.decodeIfPresent(Int.self, forKey: .groupOrder) ?? 0
        sortOrder = try c.decodeIfPresent(Int.self, forKey: .sortOrder) ?? 0
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
    }
}

nonisolated extension FinanceBackup.TemplateRecord {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        ref = try c.decode(String.self, forKey: .ref)
        id = try c.decodeIfPresent(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        kind = try c.decode(EntryKind.self, forKey: .kind)
        categoryRef = try c.decodeIfPresent(String.self, forKey: .categoryRef)
        amount = try c.decodeIfPresent(Int64.self, forKey: .amount)
        dayOfMonth = try c.decode(Int.self, forKey: .dayOfMonth)
        isActive = try c.decodeIfPresent(Bool.self, forKey: .isActive) ?? true
        handledMonths = try c.decodeIfPresent([String].self, forKey: .handledMonths) ?? []
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt)
    }
}

nonisolated extension FinanceBackup.Hints {
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        blankAmounts = try c.decodeIfPresent([FinanceBackup.BlankAmount].self, forKey: .blankAmounts) ?? []
        corrections = try c.decodeIfPresent([FinanceBackup.Correction].self, forKey: .corrections) ?? []
        merges = try c.decodeIfPresent([FinanceBackup.Merge].self, forKey: .merges) ?? []
        templates = try c.decodeIfPresent([FinanceBackup.TemplateRecord].self, forKey: .templates) ?? []
        receivables = try c.decodeIfPresent([FinanceBackup.ReceivablePair].self, forKey: .receivables) ?? []
    }
}
