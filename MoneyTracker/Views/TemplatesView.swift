import SwiftData
import SwiftUI

/// Rent, bills, subscriptions, salary: each waits for approval on its day.
struct TemplatesView: View {
    @Query(RecurringTemplate.allDescriptor) private var templates: [RecurringTemplate]
    @State private var editing: RecurringTemplate?
    @State private var adding = false

    var body: some View {
        List {
            if templates.isEmpty {
                ContentUnavailableView {
                    Label("Tekrarlayan hareket yok", systemImage: "repeat")
                } description: {
                    Text("Kira, faturalar ya da maaş gibi her ay gelen bir hareketi ekle; günü gelince onaya sunulur.")
                }
            }
            ForEach(templates) { template in
                Button { editing = template } label: {
                    HStack(spacing: 12) {
                        GroupMark(category: template.category)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(template.title).foregroundStyle(template.isActive ? Color.primary : FinanceColor.muted)
                            Text("Her ayın \(template.dayOfMonth). günü, \(template.category?.name ?? "")\(template.isActive ? "" : ", duraklatıldı")")
                                .font(.subheadline)
                                .foregroundStyle(FinanceColor.muted)
                        }
                        Spacer()
                        if let amount = template.amount {
                            AmountText(kind: template.entryKind, amount: amount)
                        } else {
                            Text("tutar sorulur").font(.subheadline).foregroundStyle(FinanceColor.muted)
                        }
                    }
                }
                .foregroundStyle(.primary)
            }
        }
        .navigationTitle("Tekrarlayan hareketler")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Label("Ekle", systemImage: "plus") }
            }
        }
        .sheet(item: $editing) { TemplateFormView(template: $0) }
        .sheet(isPresented: $adding) { TemplateFormView(template: nil) }
    }
}

struct TemplateFormView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    @Query(FinanceCategory.allDescriptor) private var categories: [FinanceCategory]
    let template: RecurringTemplate?

    @State private var title = ""
    @State private var flow: EntryFormView.Flow = .expense
    @State private var categoryID: UUID?
    @State private var amountText = ""
    @State private var dayOfMonth = 1
    @State private var isActive = true
    @State private var failure: String?
    @State private var confirmingDelete = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ad, örneğin Kira", text: $title)
                    Picker("Tür", selection: $flow) {
                        ForEach(EntryFormView.Flow.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("template-flow")
                    Picker("Kategori", selection: $categoryID) {
                        Text("Seç").tag(UUID?.none)
                        ForEach(available) {
                            Text($0.name).tag(Optional($0.id))
                        }
                    }
                    .accessibilityIdentifier("template-category")
                }
                Section {
                    TextField("Tutar (boşsa her ay sorulur)", text: $amountText)
                        .keyboardType(.decimalPad)
                    Stepper("Her ayın \(dayOfMonth). günü", value: $dayOfMonth, in: 1...31)
                } footer: {
                    Text("Ayın o günü yoksa son günü kullanılır. Faturalar gibi tutarı değişenlerde tutarı boş bırak.")
                }
                if template != nil {
                    Section {
                        Toggle("Etkin", isOn: $isActive)
                        Button("Sil", role: .destructive) { confirmingDelete = true }
                    } footer: {
                        Text("Silmek ya da duraklatmak önceki hareketlere dokunmaz.")
                    }
                }
            }
            .navigationTitle(template == nil ? "Yeni tekrarlayan" : "Düzenle")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }
                        .disabled(FinanceStore.clean(title) == nil || categoryID == nil || (!amountText.isEmpty && Money.parse(amountText) == nil))
                }
            }
            .onAppear(perform: load)
            .onChange(of: flow) { _, _ in
                if let id = categoryID, available.first(where: { $0.id == id }) == nil { categoryID = nil }
            }
            .confirmationDialog("Silinsin mi?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Sil", role: .destructive) {
                    if let template { run { try $0.deleteTemplate(template) } }
                }
            }
            .alert("Kaydedilemedi", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: { Text(failure ?? "") }
        }
    }

    private var available: [FinanceCategory] {
        categories.filter { $0.categoryKind == flow.categoryKind && (!$0.isArchived || $0.id == categoryID) }
    }

    private func load() {
        guard let template else { return }
        title = template.title
        flow = template.entryKind == .income ? .income : .expense
        categoryID = template.category?.id
        amountText = template.amount.map(Money.editable) ?? ""
        dayOfMonth = template.dayOfMonth
        isActive = template.isActive
    }

    private func save() {
        let category = categories.first { $0.id == categoryID }
        let amount = amountText.isEmpty ? nil : Money.parse(amountText)
        let kind: EntryKind = flow == .income ? .income : .expense
        run { store in
            if let template {
                try store.updateTemplate(template, title: title, kind: kind, category: category, amount: amount, dayOfMonth: dayOfMonth, isActive: isActive)
            } else {
                try store.addTemplate(title: title, kind: kind, category: category, amount: amount, dayOfMonth: dayOfMonth)
            }
        }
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
