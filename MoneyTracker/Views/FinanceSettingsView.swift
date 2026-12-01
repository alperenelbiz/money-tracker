import SwiftData
import SwiftUI

/// Everything that is set up once and changed rarely.
struct FinanceSettingsView: View {
    @Environment(\.modelContext) private var context
    @Environment(Clock.self) private var clock
    @Query private var settings: [LedgerSettings]
    @State private var editingBalance = false

    var body: some View {
        List {
            Section {
                NavigationLink { CategoriesView() } label: { Label("Kategoriler", systemImage: "square.grid.2x2") }
                NavigationLink { TemplatesView() } label: { Label("Tekrarlayan hareketler", systemImage: "repeat") }
                NavigationLink { ReceivablesView() } label: { Label("Alacaklar", systemImage: "person.2") }
            }
            Section {
                Button { editingBalance = true } label: {
                    LabeledContent("Başlangıç bakiyesi") {
                        Text(settings.first.map { "\(Money.format($0.startingBalance)), \(TurkishFormat.fullDate($0.start))" } ?? "Yok")
                    }
                }
                .foregroundStyle(.primary)
            } footer: {
                Text("Bakiye bu tarihten itibaren hesaplanır; daha eski hareketler toplamlara girer ama bakiyeye girmez.")
            }
            Section {
                NavigationLink { FinanceDataView() } label: { Label("İçe ve dışa aktar", systemImage: "arrow.up.arrow.down") }
            }
        }
        .navigationTitle("Ayarlar")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $editingBalance) { StartingBalanceSheet(settings: settings.first) }
    }
}

struct StartingBalanceSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    let settings: LedgerSettings?

    @State private var amountText = ""
    @State private var negative = false
    @State private var date = Date()
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("0", text: $amountText)
                        .font(.system(size: 40, weight: .semibold, design: .serif).monospacedDigit())
                        .keyboardType(.decimalPad)
                    Toggle("Eksi bakiye", isOn: $negative)
                    DatePicker("Tarih", selection: $date, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "tr_TR"))
                }
            }
            .navigationTitle("Başlangıç bakiyesi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled(Money.parse(amountText.isEmpty ? "0" : amountText) == nil)
                }
            }
            .onAppear {
                let balance = settings?.startingBalance ?? 0
                amountText = Money.editable(abs(balance))
                negative = balance < 0
                date = (settings?.start ?? clock.today.startOfYear).date()
            }
            .alert("Kaydedilemedi", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: { Text(failure ?? "") }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        let amount = Money.parse(amountText.isEmpty ? "0" : amountText) ?? 0
        do {
            try FinanceStore(context: context, today: clock.today).setStartingBalance(negative ? -amount : amount, on: Day(date))
            dismiss()
        } catch {
            failure = error.financeMessage
        }
    }
}
