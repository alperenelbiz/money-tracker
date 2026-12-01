import SwiftData
import SwiftUI

/// Add or edit one entry. The amount comes first and largest — it is the one
/// thing always typed — then a description whose suggestions bring their
/// usual category, so a repeat expense is amount, two letters, Kaydet.
struct EntryFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    @Environment(\.dynamicTypeSize) private var typeSize
    @Query(FinanceCategory.allDescriptor) private var categories: [FinanceCategory]
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]

    let entry: LedgerEntry?

    @State private var flow: Flow = .expense
    @State private var forSomeone = false
    @State private var person = ""
    @State private var amountText = ""
    @State private var note = ""
    @State private var categoryID: UUID?
    @State private var date = Date()
    @State private var inInstallments = false
    @State private var installmentCount = 3
    @State private var editingPlan = false
    @State private var justAdded: [LedgerEntry] = []
    @State private var failure: String?
    @State private var confirmingDelete = false
    @State private var loaded = false
    @FocusState private var focus: Field?

    private enum Field { case amount, note, person }

    /// The form's two halves; a receivable is a switch inside each.
    enum Flow: String, CaseIterable, Identifiable {
        case expense, income
        var id: String { rawValue }
        var title: String { self == .expense ? "Gider" : "Gelir" }
        var categoryKind: CategoryKind { self == .expense ? .expense : .income }
    }

    init(entry: LedgerEntry? = nil) {
        self.entry = entry
    }

    private var kind: EntryKind {
        switch (flow, forSomeone) {
        case (.expense, false): .expense
        case (.expense, true): .lent
        case (.income, false): .income
        case (.income, true): .repaid
        }
    }

    private var amount: Int64? { Money.parse(amountText) }
    private var day: Day { Day(date) }
    private var plan: InstallmentPlan? { entry?.plan }
    private var isNew: Bool { entry == nil }
    private var index: DescriptionIndex { DescriptionIndex(entries: entries.map(\.snapshot)) }
    private var available: [FinanceCategory] {
        categories.filter { $0.categoryKind == flow.categoryKind && (!$0.isArchived || $0.id == categoryID) }
    }

    private var canSave: Bool {
        guard let amount, amount > 0 else { return false }
        if forSomeone { return FinanceStore.clean(person) != nil }
        if inInstallments && isNew { return amount >= Int64(installmentCount) && categoryID != nil }
        return categoryID != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                if plan != nil { planSwitch }
                amountSection
                if !forSomeone { categorySection }
                if !editingPlan { noteSection }
                detailsSection
                if isNew && flow == .expense && !forSomeone { installmentSection }
                if editingPlan, let plan { planSection(plan) }
                if isNew { saveAndNewSection }
                if !justAdded.isEmpty { justAddedSection }
                if !isNew { deleteSection }
            }
            .navigationTitle(isNew ? "Yeni hareket" : "Düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save(andNew: false) }
                        .disabled(!canSave)
                        .accessibilityIdentifier("save-entry")
                }
            }
            .onAppear(perform: load)
            .onChange(of: editingPlan) { _, plan in
                if plan, let current = self.plan {
                    amountText = Money.editable(current.total)
                    note = current.title
                    categoryID = current.category?.id
                    installmentCount = current.count
                } else {
                    loaded = false
                    load()
                }
            }
            .onChange(of: flow) { _, _ in
                if let id = categoryID, available.first(where: { $0.id == id }) == nil { categoryID = nil }
                if flow == .income { inInstallments = false }
            }
            .alert("Kaydedilemedi", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: {
                Text(failure ?? "")
            }
            .confirmationDialog("Silinsin mi?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                deleteButtons
            } message: {
                if plan != nil { Text("Bu hareket bir taksit planının parçası.") }
            }
        }
    }

    // MARK: Sections

    private var planSwitch: some View {
        Section {
            Picker("Düzenlenen", selection: $editingPlan) {
                Text("Bu taksit").tag(false)
                Text("Planın tamamı").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
    }

    private var amountSection: some View {
        Section {
            if !editingPlan {
                Picker("Tür", selection: $flow) {
                    ForEach(Flow.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(plan != nil)
            }
            VStack(alignment: .leading, spacing: 4) {
                TextField("0", text: $amountText)
                    .font(.system(size: 56, weight: .semibold, design: .serif).monospacedDigit())
                    .keyboardType(.decimalPad)
                    .focused($focus, equals: .amount)
                    .minimumScaleFactor(0.5)
                    .accessibilityLabel(editingPlan ? "Toplam tutar" : "Tutar")
                    .accessibilityIdentifier("amount-field")
                Text(amountCaption)
                    .font(.subheadline)
                    .foregroundStyle(amountText.isEmpty || amount != nil ? FinanceColor.muted : Color.red)
            }
            .padding(.vertical, 4)
        }
    }

    private var amountCaption: String {
        guard !amountText.isEmpty else { return editingPlan ? "Planın toplam tutarı, TL" : "TL" }
        guard let amount else { return "Tutar okunamadı. Örnek: 1.234,56" }
        return Money.format(amount)
    }

    private var noteSection: some View {
        Section {
            TextField("Açıklama", text: $note)
                .focused($focus, equals: .note)
                .submitLabel(.done)
                .onChange(of: note) { _, text in
                    if categoryID == nil, let id = index.category(for: text, kind: kind) { categoryID = id }
                }
                .accessibilityIdentifier("note-field")
            let suggestions = forSomeone ? [] : index.suggestions(for: note, kind: kind, limit: 8)
            if !suggestions.isEmpty && (focus == .note || note.isEmpty) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(suggestions) { suggestion in
                            Button { pick(suggestion) } label: {
                                HStack(spacing: 6) {
                                    GroupMark(category: suggestion.categoryID.flatMap(category(with:)), size: 8)
                                    Text(suggestion.note).lineLimit(1)
                                }
                                .font(.subheadline)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Color(.tertiarySystemFill)))
                            }
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("suggestion-\(suggestion.note)")
                        }
                    }
                    .padding(.vertical, 2)
                }
                .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 0))
            }
        }
    }

    /// Right under the amount: six categories one tap away, and the full list
    /// behind the row below them.
    private var categorySection: some View {
        Section {
            let chips = frequentCategories
            if !chips.isEmpty {
                // Two columns at the accessibility sizes, where three cut a name to its first letters.
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: typeSize.isAccessibilitySize ? 2 : 3), spacing: 8) {
                    ForEach(chips) { category in
                        let selected = category.id == categoryID
                        Button { categoryID = category.id } label: {
                            HStack(spacing: 6) {
                                GroupMark(category: category, size: 8)
                                Text(category.name).lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .font(.subheadline.weight(selected ? .semibold : .regular))
                            .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                            .frame(maxWidth: .infinity, minHeight: 36)
                            .padding(.horizontal, 8)
                            .background(Capsule().fill(selected ? Color.primary : Color(.tertiarySystemFill)))
                            .contentShape(.capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("category-chip-\(category.name)")
                    }
                }
                .padding(.vertical, 4)
            }
            Picker(chips.isEmpty ? "Kategori" : "Tüm kategoriler", selection: $categoryID) {
                Text("Seç").tag(UUID?.none)
                ForEach(groups, id: \.name) { group in
                    Section(group.name) {
                        ForEach(group.categories) { category in
                            Text(category.name).tag(Optional(category.id))
                        }
                    }
                }
            }
            .pickerStyle(.navigationLink)
            .accessibilityIdentifier("category-picker")
        }
    }

    /// The kind's most used categories of the last 90 days, in table order so
    /// a chip keeps its place; filled up from the table when fewer were used.
    private var frequentCategories: [FinanceCategory] {
        let since = clock.today.adding(days: -90)
        let recent = DescriptionIndex(entries: entries.filter { $0.date >= since }.map(\.snapshot))
        let ids = recent.chipCategories(kind, order: available.filter { !$0.isArchived }.map(\.id))
        return ids.compactMap(category(with:))
    }

    private var detailsSection: some View {
        Section {
            if !editingPlan && plan == nil {
                Toggle(flow == .expense ? "Başkası için ödedim" : "Birinin geri ödemesi", isOn: $forSomeone)
            }
            if forSomeone {
                TextField("Kim?", text: $person)
                    .focused($focus, equals: .person)
                    .textInputAutocapitalization(.words)
                let names = openPeople
                if !names.isEmpty && person.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(names, id: \.self) { name in
                                Button(name) { person = name }
                                    .font(.subheadline)
                                    .buttonStyle(.bordered)
                            }
                        }
                    }
                }
            }
            if !editingPlan {
                DatePicker(inInstallments ? "İlk taksit" : "Tarih", selection: $date, displayedComponents: .date)
                    .environment(\.locale, Locale(identifier: "tr_TR"))
            }
        }
    }

    private var installmentSection: some View {
        Section {
            Toggle("Taksitli", isOn: $inInstallments.animation(.snappy))
                .accessibilityIdentifier("installment-toggle")
            if inInstallments {
                Stepper("\(installmentCount) taksit", value: $installmentCount, in: FinanceStore.installmentRange)
                if let amount, amount >= Int64(installmentCount) {
                    Text(installmentSummary(total: amount, count: installmentCount, first: day))
                        .font(.subheadline)
                        .foregroundStyle(FinanceColor.muted)
                }
            }
        } footer: {
            if inInstallments { Text("Tutar toplamdır. Her ay aynı güne bir taksit düşer.") }
        }
    }

    private func planSection(_ plan: InstallmentPlan) -> some View {
        Section {
            TextField("Plan adı", text: $note)
            Stepper("\(installmentCount) taksit", value: $installmentCount, in: FinanceStore.installmentRange)
        } footer: {
            let paid = plan.entries.count { $0.date <= clock.today }
            Text("\(paid) taksit ödenmiş; onlar değişmez. Kalan tutar yeni taksitlere bölünür.")
        }
    }

    private var saveAndNewSection: some View {
        Section {
            Button("Kaydet ve yeni") { save(andNew: true) }
                .disabled(!canSave)
                .accessibilityIdentifier("save-and-new")
        } footer: {
            Text("Form boşalır, tarih ve tür kalır. Fişleri art arda girmek için.")
        }
    }

    private var justAddedSection: some View {
        Section("Az önce eklenenler") {
            ForEach(justAdded) { added in
                HStack {
                    GroupMark(category: added.category)
                    Text(added.note.isEmpty ? (added.category?.name ?? added.entryKind.title) : added.note)
                    Spacer()
                    AmountText(kind: added.entryKind, amount: added.amount)
                }
            }
            .onDelete { offsets in
                let store = FinanceStore(context: context, today: clock.today)
                for offset in offsets { try? store.delete(justAdded[offset]) }
                justAdded.remove(atOffsets: offsets)
            }
        }
    }

    private var deleteSection: some View {
        Section {
            Button("Sil", role: .destructive) { confirmingDelete = true }
        }
    }

    @ViewBuilder
    private var deleteButtons: some View {
        if let entry, let plan {
            Button("Yalnız bu taksit", role: .destructive) { remove { try $0.delete(entry) } }
            if plan.entries.contains(where: { $0.date > clock.today }) {
                Button("Kalan taksitler", role: .destructive) { remove { try $0.deletePlan(plan, everything: false) } }
            }
            Button("Planın tamamı", role: .destructive) { remove { try $0.deletePlan(plan, everything: true) } }
        } else if let entry {
            Button("Sil", role: .destructive) { remove { try $0.delete(entry) } }
        }
    }

    // MARK: Data

    private struct CategoryGroup {
        let name: String
        let categories: [FinanceCategory]
    }

    private var groups: [CategoryGroup] {
        let sorted = available.sorted { ($0.groupOrder, $0.sortOrder, $0.name) < ($1.groupOrder, $1.sortOrder, $1.name) }
        var result: [CategoryGroup] = []
        for category in sorted {
            if result.last?.name == category.group {
                result[result.count - 1] = CategoryGroup(name: category.group, categories: result[result.count - 1].categories + [category])
            } else {
                result.append(CategoryGroup(name: category.group, categories: [category]))
            }
        }
        return result
    }

    private var openPeople: [String] {
        let ledger = Ledger(entries: entries.map(\.snapshot), today: clock.today)
        return ledger.receivables.filter { $0.open > 0 }.map(\.person)
    }

    private func category(with id: UUID) -> FinanceCategory? {
        categories.first { $0.id == id }
    }

    private func installmentSummary(total: Int64, count: Int, first: Day) -> String {
        let parts = Ledger.split(total, into: count)
        let last = Ledger.installmentDays(from: first, count: count).last ?? first
        let each = parts.first == parts.last
            ? "\(count) × \(Money.format(parts[0]))"
            : "\(Money.format(parts[0])) + \(count - 1) × \(Money.format(parts[1]))"
        return "\(each), son taksit \(TurkishFormat.monthYear(last))"
    }

    private func pick(_ suggestion: DescriptionIndex.Suggestion) {
        note = suggestion.note
        if let id = suggestion.categoryID { categoryID = id }
        focus = amount == nil ? .amount : nil
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let entry else {
            focus = .amount
            return
        }
        let kind = entry.entryKind
        flow = kind == .income || kind == .repaid ? .income : .expense
        forSomeone = kind.isReceivable
        person = entry.counterparty ?? ""
        amountText = Money.editable(entry.amount)
        note = entry.note
        categoryID = entry.category?.id
        date = entry.date.date()
        installmentCount = entry.plan?.count ?? 3
    }

    // MARK: Actions

    private func save(andNew: Bool) {
        guard let amount else { return }
        let store = FinanceStore(context: context, today: clock.today)
        let category = categoryID.flatMap(category(with:))
        do {
            if editingPlan, let plan {
                let title = note.replacingOccurrences(of: #"\s*\d+\s*/\s*\d+\s*$"#, with: "", options: .regularExpression)
                try store.updatePlan(plan, title: title, total: amount, count: installmentCount, category: category)
            } else if let entry {
                try store.update(entry, kind: kind, amount: amount, on: day, note: note, category: category, counterparty: person)
            } else if inInstallments && flow == .expense && !forSomeone {
                let plan = try store.addInstallments(title: note, total: amount, count: installmentCount, firstDay: day, category: category)
                justAdded.append(contentsOf: plan.entries.sorted { $0.day < $1.day }.prefix(1))
            } else {
                justAdded.append(try store.add(kind, amount: amount, on: day, note: note, category: category, counterparty: person))
            }
        } catch {
            failure = error.financeMessage
            return
        }
        if andNew {
            amountText = ""
            note = ""
            categoryID = nil
            person = ""
            inInstallments = false
            focus = .amount
        } else {
            dismiss()
        }
    }

    private func remove(_ action: (FinanceStore) throws -> Void) {
        do {
            try action(FinanceStore(context: context, today: clock.today))
            dismiss()
        } catch {
            failure = error.financeMessage
        }
    }
}
