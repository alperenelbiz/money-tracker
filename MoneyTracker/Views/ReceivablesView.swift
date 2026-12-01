import SwiftData
import SwiftUI

/// Who owes what: money paid for someone, less what came back.
struct ReceivablesView: View {
    @Environment(Clock.self) private var clock
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]
    @State private var repaying: Ledger.Receivable?

    var body: some View {
        let receivables = Ledger(entries: entries.map(\.snapshot), today: clock.today).receivables
        List {
            if receivables.isEmpty {
                ContentUnavailableView {
                    Label("Açık alacak yok", systemImage: "person.2")
                } description: {
                    Text("Bir gideri \"Başkası için ödedim\" diye girince burada görünür; geri ödeme gelince kapanır.")
                }
            }
            ForEach(receivables) { receivable in
                NavigationLink {
                    EntriesView(person: receivable.person).navigationTitle(receivable.person)
                } label: {
                    HStack {
                        Text(receivable.person)
                        Spacer()
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(Money.format(abs(receivable.open))).monospacedDigit()
                            Text(receivable.open > 0 ? "sana borçlu" : "fazla ödedi")
                                .font(.caption)
                                .foregroundStyle(FinanceColor.muted)
                        }
                    }
                }
                .swipeActions {
                    if receivable.open > 0 {
                        // Not the accent: it is near-white in dark mode, under a white label.
                        Button("Geri ödendi") { repaying = receivable }.tint(.gray)
                    }
                }
            }
        }
        .navigationTitle("Alacaklar")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $repaying) { RepaySheet(receivable: $0) }
    }
}

struct RepaySheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    let receivable: Ledger.Receivable

    @State private var amountText = ""
    @State private var date = Date()
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("0", text: $amountText)
                        .font(.system(size: 40, weight: .semibold, design: .serif).monospacedDigit())
                        .keyboardType(.decimalPad)
                    DatePicker("Tarih", selection: $date, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "tr_TR"))
                } footer: {
                    Text("Açık tutar \(Money.format(receivable.open)). Daha azı girilirse kalanı açık kalır.")
                }
            }
            .navigationTitle("\(receivable.person) geri ödedi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Kaydet") { save() }.disabled((Money.parse(amountText) ?? 0) <= 0)
                }
            }
            .onAppear { amountText = Money.editable(receivable.open) }
            .alert("Kaydedilemedi", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: { Text(failure ?? "") }
        }
        .presentationDetents([.medium])
    }

    private func save() {
        guard let amount = Money.parse(amountText) else { return }
        do {
            try FinanceStore(context: context, today: clock.today).repay(receivable.person, amount: amount, on: Day(date))
            dismiss()
        } catch {
            failure = error.financeMessage
        }
    }
}
