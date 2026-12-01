import SwiftData
import SwiftUI

/// Hareketler: what is waiting first (templates whose day came, then what is
/// planned), then every entry by day, newest first. Search and a filter
/// narrow it; the table and summary open it already filtered to a month.
struct EntriesView: View {
    @Environment(\.modelContext) private var context
    @Environment(Clock.self) private var clock
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]
    @Query(RecurringTemplate.allDescriptor) private var templates: [RecurringTemplate]

    var month: Month? = nil
    var categoryID: UUID? = nil
    var person: String? = nil
    /// The kind shown when no search scope is picked.
    var kind: KindFilter = .all

    @State private var search = ""
    @State private var searching = false
    /// nil shows `kind`. A scope lives only while the search is open, so a
    /// closed search never leaves a filter on with nothing saying so.
    @State private var scope: KindFilter?
    @State private var editing: LedgerEntry?
    @State private var approving: PendingItem?
    @State private var deleting: LedgerEntry?
    @State private var showingPlanned = false
    @State private var failure: String?

    enum KindFilter: String, CaseIterable, Identifiable {
        case all, expense, income, receivable
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "Hepsi"
            case .expense: "Giderler"
            case .income: "Gelirler"
            case .receivable: "Alacaklar"
            }
        }

        func includes(_ kind: EntryKind) -> Bool {
            switch self {
            case .all: true
            case .expense: kind == .expense
            case .income: kind == .income
            case .receivable: kind.isReceivable
            }
        }
    }

    struct PendingItem: Identifiable {
        let template: RecurringTemplate
        let due: Ledger.Due
        var id: String { "\(template.id.uuidString)|\(due.month.key)" }
    }

    private var isFiltered: Bool { month != nil || categoryID != nil || person != nil || kind != .all }
    private var kindFilter: KindFilter { scope ?? kind }

    /// Reads the state each time, like the month switcher's binding.
    private var shownScope: Binding<KindFilter> {
        Binding(get: { scope ?? kind }, set: { scope = $0 })
    }

    var body: some View {
        let shown = filtered
        List {
            if !isFiltered && search.isEmpty && kindFilter == .all {
                pendingSection
                plannedSection
            }
            if shown.isEmpty {
                emptyState
            }
            ForEach(days(of: shown), id: \.day) { group in
                Section {
                    ForEach(group.entries) { entry in
                        EntryRow(entry: entry)
                            .contentShape(.rect)
                            .onTapGesture { editing = entry }
                            .swipeActions {
                                Button("Sil", role: .destructive) { askToDelete(entry) }
                            }
                    }
                } header: {
                    dayHeader(group.day, group.entries)
                }
            }
        }
        .listStyle(.plain)
        .searchable(text: $search, isPresented: $searching, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "Açıklama, kategori, kişi")
        .searchScopes(shownScope, activation: .onSearchPresentation) {
            ForEach(KindFilter.allCases) { Text($0.title).tag($0) }
        }
        .onChange(of: searching) { _, isOpen in
            if !isOpen { scope = nil }
        }
        .sheet(item: $editing) { EntryFormView(entry: $0) }
        .sheet(item: $approving) { ApproveTemplateSheet(item: $0) }
        .confirmationDialog("Silinsin mi?", isPresented: .constant(deleting != nil), titleVisibility: .visible, presenting: deleting) { entry in
            deleteButtons(entry)
        } message: { entry in
            Text(entry.plan != nil ? "Bu hareket bir taksit planının parçası." : "\(entry.note.isEmpty ? entry.entryKind.title : entry.note), \(Money.format(entry.amount))")
        }
        .alert("Yapılamadı", isPresented: .constant(failure != nil)) {
            Button("Tamam") { failure = nil }
        } message: {
            Text(failure ?? "")
        }
    }

    // MARK: Sections

    @ViewBuilder
    private var pendingSection: some View {
        let items = pending
        if !items.isEmpty {
            Section {
                ForEach(items) { item in
                    PendingRow(item: item, onApprove: { approve(item) }, onOpen: { approving = item }, onSkip: { skip(item) })
                }
            } header: {
                Text(items.count == 1 ? "Bekleyen 1 hareket" : "Bekleyen \(items.count) hareket")
                    .accessibilityIdentifier("pending-header")
            }
        }
    }

    @ViewBuilder
    private var plannedSection: some View {
        let planned = entries.filter { $0.date > clock.today }.sorted { $0.day < $1.day }
        if !planned.isEmpty {
            Section {
                DisclosureGroup(isExpanded: $showingPlanned) {
                    ForEach(planned) { entry in
                        EntryRow(entry: entry, showsDay: true)
                            .contentShape(.rect)
                            .onTapGesture { editing = entry }
                    }
                } label: {
                    HStack {
                        Text("Planlanan")
                        Spacer()
                        Text(Money.format(planned.reduce(0) { $0 + $1.entryKind.sign * $1.amount }))
                            .font(.subheadline.monospacedDigit())
                            .foregroundStyle(FinanceColor.muted)
                    }
                }
            }
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(search.isEmpty ? "Hareket yok" : "Sonuç yok", systemImage: "list.bullet.rectangle")
        } description: {
            Text(search.isEmpty ? "+ ile ilk harcamanı ya da gelirini ekle." : "Başka bir kelimeyle ara.")
        }
        .listRowSeparator(.hidden)
    }

    private func dayHeader(_ day: Day, _ entries: [LedgerEntry]) -> some View {
        let spent = entries.reduce(Int64(0)) { $0 + ($1.entryKind == .expense ? $1.amount : 0) }
        return HStack(alignment: .firstTextBaseline) {
            Text("\(TurkishFormat.dayMonth(day)), \(TurkishFormat.weekday(day))")
            Spacer()
            if spent > 0 {
                Text(Money.format(spent)).monospacedDigit()
            }
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(FinanceColor.muted)
    }

    @ViewBuilder
    private func deleteButtons(_ entry: LedgerEntry) -> some View {
        if let plan = entry.plan {
            Button("Yalnız bu taksit", role: .destructive) { perform { try $0.delete(entry) } }
            if plan.entries.contains(where: { $0.date > clock.today }) {
                Button("Kalan taksitler", role: .destructive) { perform { try $0.deletePlan(plan, everything: false) } }
            }
            Button("Planın tamamı", role: .destructive) { perform { try $0.deletePlan(plan, everything: true) } }
        } else {
            Button("Sil", role: .destructive) { perform { try $0.delete(entry) } }
        }
        Button("Vazgeç", role: .cancel) { deleting = nil }
    }

    // MARK: Data

    private var filtered: [LedgerEntry] {
        let query = TextFold.fold(search)
        let personKey = person.map(TextFold.fold)
        return entries.filter { entry in
            if !isFiltered && search.isEmpty && entry.date > clock.today { return false }
            if let month, !month.contains(entry.date) { return false }
            if let categoryID, entry.category?.id != categoryID { return false }
            if let personKey, entry.counterparty.map(TextFold.fold) != personKey { return false }
            guard kindFilter.includes(entry.entryKind) else { return false }
            guard !query.isEmpty else { return true }
            let haystack = [entry.note, entry.category?.name ?? "", entry.counterparty ?? ""].map(TextFold.fold).joined(separator: " ")
            return haystack.contains(query)
        }
    }

    private struct DayGroup {
        let day: Day
        let entries: [LedgerEntry]
    }

    private func days(of entries: [LedgerEntry]) -> [DayGroup] {
        var groups: [DayGroup] = []
        for entry in entries {
            if groups.last?.day == entry.date {
                groups[groups.count - 1] = DayGroup(day: entry.date, entries: groups[groups.count - 1].entries + [entry])
            } else {
                groups.append(DayGroup(day: entry.date, entries: [entry]))
            }
        }
        return groups
    }

    private var pending: [PendingItem] {
        let byID = Dictionary(uniqueKeysWithValues: templates.map { ($0.id, $0) })
        return Ledger.pending(templates.map(\.snapshot), today: clock.today).compactMap { due in
            byID[due.templateID].map { PendingItem(template: $0, due: due) }
        }
    }

    // MARK: Actions

    private func askToDelete(_ entry: LedgerEntry) {
        deleting = entry
    }

    private func approve(_ item: PendingItem) {
        guard item.template.amount != nil else {
            approving = item
            return
        }
        perform { try $0.approve(item.template, month: item.due.month, amount: nil) }
    }

    private func skip(_ item: PendingItem) {
        perform { try $0.skip(item.template, month: item.due.month) }
    }

    private func perform(_ action: (FinanceStore) throws -> Void) {
        do {
            try action(FinanceStore(context: context, today: clock.today))
        } catch {
            failure = error.financeMessage
        }
        deleting = nil
    }
}

/// One entry: its group's mark, the description, the category (or the person
/// for a receivable), and the amount.
struct EntryRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let entry: LedgerEntry
    var showsDay = false

    var body: some View {
        HStack(spacing: 12) {
            GroupMark(category: entry.category)
            VStack(alignment: .leading, spacing: 2) {
                // At the accessibility sizes the amount leaves one line a few letters.
                Text(title)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(FinanceColor.muted)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }
            Spacer(minLength: 8)
            AmountText(kind: entry.entryKind, amount: entry.amount)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("entry-row-\(entry.note)")
    }

    private var title: String {
        entry.note.isEmpty ? (entry.category?.name ?? entry.entryKind.title) : entry.note
    }

    private var subtitle: String {
        var parts: [String] = []
        if showsDay { parts.append(TurkishFormat.dayMonth(entry.date)) }
        switch entry.entryKind {
        case .lent: parts.append("\(entry.counterparty ?? "") için ödendi")
        case .repaid: parts.append("\(entry.counterparty ?? "") geri ödedi")
        case .income, .expense: parts.append(entry.category?.name ?? "Kategorisiz")
        }
        return parts.joined(separator: ", ")
    }
}

/// A template waiting in its month: approve at its amount in one tap, open it
/// to change the amount, or skip the month.
private struct PendingRow: View {
    let item: EntriesView.PendingItem
    let onApprove: () -> Void
    let onOpen: () -> Void
    let onSkip: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            GroupMark(category: item.template.category)
            Button(action: onOpen) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.template.title)
                    Text("\(TurkishFormat.dayMonth(item.due.day)), \(item.template.amount.map { Money.format($0) } ?? "tutar sorulur")")
                        .font(.subheadline)
                        .foregroundStyle(FinanceColor.muted)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 8)
            Button("Onayla", action: onApprove)
                .buttonStyle(.bordered)
                .font(.subheadline.weight(.semibold))
                .accessibilityIdentifier("approve-\(item.template.title)")
        }
        .swipeActions {
            Button("Bu ay atla", action: onSkip).tint(.gray)
        }
    }
}

/// Approving a template with a different amount — a bill, or a rent that
/// changed this month.
struct ApproveTemplateSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    let item: EntriesView.PendingItem

    @State private var amountText = ""
    @State private var failure: String?
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("0", text: $amountText)
                        .font(.system(size: 48, weight: .semibold, design: .serif).monospacedDigit())
                        .keyboardType(.decimalPad)
                        .focused($focused)
                    LabeledContent("Tarih", value: TurkishFormat.fullDate(item.due.day))
                    LabeledContent("Kategori", value: item.template.category?.name ?? "")
                } header: {
                    Text(item.template.title)
                }
                Section {
                    Button("Bu ay atla", role: .destructive) { run { try $0.skip(item.template, month: item.due.month) } }
                } footer: {
                    Text("Atlanan ay bir daha sorulmaz.")
                }
            }
            .navigationTitle(item.due.month.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Onayla") {
                        run { try $0.approve(item.template, month: item.due.month, amount: Money.parse(amountText)) }
                    }
                    .disabled(Money.parse(amountText).map { $0 <= 0 } ?? true)
                }
            }
            .onAppear {
                amountText = item.template.amount.map(Money.editable) ?? ""
                focused = true
            }
            .alert("Onaylanamadı", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: {
                Text(failure ?? "")
            }
        }
        .presentationDetents([.medium])
    }

    private func run(_ action: (FinanceStore) throws -> Void) {
        do {
            try action(FinanceStore(context: context, today: clock.today))
            dismiss()
        } catch {
            failure = error.financeMessage
        }
    }
}
