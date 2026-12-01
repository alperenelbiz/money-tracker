import Foundation

/// The descriptions already used, for suggesting as someone types: "kö"
/// offers Köşe Kafe, and picking it brings its usual category. Spellings
/// that fold to the same text ("Gunes Firin", "Güneş Fırın") are one
/// description, shown in its most used spelling.
nonisolated struct DescriptionIndex: Sendable {
    struct Suggestion: Hashable, Identifiable, Sendable {
        let note: String
        let kind: EntryKind
        /// The category this description is filed under most often.
        let categoryID: UUID?
        let count: Int
        let lastDay: Day
        var id: String { "\(kind.rawValue)|\(TextFold.fold(note))" }
    }

    private let byKind: [EntryKind: [Suggestion]]
    private let categoryCounts: [EntryKind: [UUID: Int]]

    init(entries: [Ledger.Entry]) {
        struct Tally {
            var spellings: [String: Int] = [:]
            var categories: [UUID: (count: Int, last: Day)] = [:]
            var count = 0
            var last = Day(year: 1, month: 1, day: 1)
        }
        var tallies: [EntryKind: [String: Tally]] = [:]
        var categoryCounts: [EntryKind: [UUID: Int]] = [:]
        for entry in entries where entry.kind == .income || entry.kind == .expense {
            let note = entry.note.trimmingCharacters(in: .whitespaces)
            if let id = entry.categoryID { categoryCounts[entry.kind, default: [:]][id, default: 0] += 1 }
            guard !note.isEmpty else { continue }
            let key = TextFold.fold(note)
            var tally = tallies[entry.kind, default: [:]][key] ?? Tally()
            tally.spellings[note, default: 0] += 1
            tally.count += 1
            tally.last = max(tally.last, entry.day)
            if let id = entry.categoryID {
                let old = tally.categories[id] ?? (0, entry.day)
                tally.categories[id] = (old.count + 1, max(old.last, entry.day))
            }
            tallies[entry.kind, default: [:]][key] = tally
        }
        var suggestions: [EntryKind: [Suggestion]] = [:]
        for (kind, group) in tallies {
            suggestions[kind] = group.values.map { tally in
                let spelling = tally.spellings.max { ($0.value, $0.key) < ($1.value, $1.key) }!.key
                let category = tally.categories.max { ($0.value.count, $0.value.last) < ($1.value.count, $1.value.last) }?.key
                return Suggestion(note: spelling, kind: kind, categoryID: category, count: tally.count, lastDay: tally.last)
            }
            .sorted { ($0.count, $0.lastDay, $1.note) > ($1.count, $1.lastDay, $0.note) }
        }
        byKind = suggestions
        self.categoryCounts = categoryCounts
    }

    /// The most used descriptions of `kind` that start with `text` — as a
    /// whole or at any word — whole-text matches first. Empty text gives the
    /// most used ones.
    func suggestions(for text: String, kind: EntryKind, limit: Int = 10) -> [Suggestion] {
        let all = byKind[kind] ?? []
        let query = TextFold.fold(text)
        guard !query.isEmpty else { return Array(all.prefix(limit)) }
        let whole = all.filter { TextFold.fold($0.note).hasPrefix(query) }
        let wholeIDs = Set(whole.map(\.id))
        let word = all.filter { suggestion in
            !wholeIDs.contains(suggestion.id) && TextFold.words(suggestion.note).contains { $0.hasPrefix(query) }
        }
        return Array((whole + word).prefix(limit))
    }

    /// The usual category of a description typed in full, if it was used before.
    func category(for note: String, kind: EntryKind) -> UUID? {
        let key = TextFold.fold(note)
        return byKind[kind]?.first { TextFold.fold($0.note) == key }?.categoryID
    }

    /// The categories of `kind` used most, for a description never seen before.
    func topCategories(_ kind: EntryKind, limit: Int = 3) -> [UUID] {
        (categoryCounts[kind] ?? [:]).sorted { ($0.value, $0.key.uuidString) > ($1.value, $1.key.uuidString) }
            .prefix(limit).map(\.key)
    }

    /// The form's category chips: the kind's `limit` most used categories, kept
    /// in `order` (the table's) so they do not swap places as counts change,
    /// then the rest of `order` when fewer were used.
    func chipCategories(_ kind: EntryKind, order: [UUID], limit: Int = 6) -> [UUID] {
        let top = Set(topCategories(kind, limit: limit))
        let used = order.filter(top.contains)
        return Array((used + order.filter { !top.contains($0) }).prefix(limit))
    }
}
