import Charts
import SwiftData
import SwiftUI

/// Özet: the month's closing balance, large — the one number the old sheet
/// was kept for — then income, expense and net, what is planned and owed,
/// and the year as monthly net bars and a balance line.
struct SummaryView: View {
    @Environment(Clock.self) private var clock
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]
    @Query(FinanceCategory.allDescriptor) private var categories: [FinanceCategory]
    @Query private var settings: [LedgerSettings]

    /// nil follows today, so a screen left open past midnight moves on with it.
    @State private var month: Month?

    /// Reads the state each time, so two writes in one tap build on each other
    /// rather than on the month the body was drawn with.
    private var shownMonth: Binding<Month> {
        Binding(get: { month ?? Month(clock.today) }, set: { month = $0 })
    }
    @State private var reconciling = false

    var body: some View {
        let snapshot = LedgerSnapshot(entries: entries, categories: categories, settings: settings.first, today: clock.today)
        let ledger = snapshot.ledger
        let shown = month ?? Month(clock.today)
        let isCurrent = shown == Month(clock.today)
        List {
            MonthSwitcher(month: shownMonth, latest: snapshot.latestMonth)
                .listRowBackground(Color.clear)
            Section {
                balance(ledger, shown, isCurrent: isCurrent)
            }

            Section {
                AmountRow("Gelir", ledger.total(.income, in: shown))
                AmountRow("Gider", ledger.total(.expense, in: shown))
                AmountRow("Net tasarruf", ledger.net(in: shown), strong: true, result: true)
            }

            let planned = ledger.planned
            let owed = ledger.openReceivables
            if !planned.isEmpty || owed > 0 {
                Section {
                    if !planned.isEmpty {
                        LabeledContent {
                            Text(Money.format(ledger.plannedTotal)).monospacedDigit().foregroundStyle(Color.primary)
                        } label: {
                            Text("Planlanan")
                            Text("\(planned.count) hareket, son \(TurkishFormat.monthYear(planned.last!.day))")
                        }
                    }
                    if owed > 0 {
                        NavigationLink {
                            ReceivablesView()
                        } label: {
                            AmountRow("Açık alacaklar", owed)
                        }
                    }
                }
            }

            yearSection(ledger, shown.year, latest: snapshot.latestMonth)

            Section {
                Button("Ay sonu mutabakatı") { reconciling = true }
                    .accessibilityIdentifier("reconcile")
            } footer: {
                Text("Bankadaki toplamı gir; aradaki fark vade getirisi olarak önerilir.")
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(.compact)
        .sheet(isPresented: $reconciling) {
            ReconcileSheet(month: min(shown, Month(clock.today)))
        }
    }

    @ViewBuilder
    private func balance(_ ledger: Ledger, _ month: Month, isCurrent: Bool) -> some View {
        let estimate = ledger.isEstimate(month)
        VStack(alignment: .leading, spacing: 6) {
            Text(isCurrent ? "Bugünkü bakiye" : estimate ? "Tahmini kapanış" : "Kapanış bakiyesi")
                .font(.subheadline)
                .foregroundStyle(FinanceColor.muted)
            Text(Money.format(isCurrent ? ledger.currentBalance : ledger.closing(month)))
                .font(.system(size: 44, weight: .semibold, design: .serif).monospacedDigit())
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .accessibilityIdentifier("balance")
            if isCurrent && ledger.closing(month) != ledger.currentBalance {
                Text("Ay sonu tahmini \(Money.format(ledger.closing(month)))")
                    .font(.subheadline)
                    .foregroundStyle(FinanceColor.muted)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func yearSection(_ ledger: Ledger, _ year: Int, latest: Month) -> some View {
        let months = ledger.activeMonths(year: year, through: latest)
        if months.isEmpty {
            Section(String(year)) {
                Text("Bu yıl için hareket yok.").foregroundStyle(FinanceColor.muted)
            }
        } else {
            let current = Month(clock.today)
            // The headline and the table count months that have begun; planned
            // months show only as faded bars.
            let lived = months.filter { $0 <= current }
            let yearNet = lived.reduce(Int64(0)) { $0 + ledger.net(in: $1) }
            Section {
                if !lived.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(yearTitle(yearNet, year))
                            .font(.subheadline)
                            .foregroundStyle(FinanceColor.muted)
                        Text(Money.signed(yearNet))
                            .font(.system(size: 34, weight: .semibold, design: .serif).monospacedDigit())
                            .foregroundStyle(yearNet == 0 ? Color.primary : FinanceColor.result(yearNet))
                            .minimumScaleFactor(0.6)
                            .lineLimit(1)
                            .accessibilityIdentifier("year-net")
                        Text("Kârlı ay: \(lived.filter { ledger.net(in: $0) > 0 }.count) / \(lived.count)")
                            .font(.subheadline)
                            .foregroundStyle(FinanceColor.muted)
                    }
                    .padding(.vertical, 4)
                }

                Chart {
                    ForEach(months, id: \.self) { month in
                        let net = ledger.net(in: month)
                        BarMark(x: .value("Ay", short(month)), y: .value("Net", Double(net) / 100))
                            .foregroundStyle(FinanceColor.result(net).opacity(month > current ? 0.4 : 1))
                            .cornerRadius(3)
                    }
                    RuleMark(y: .value("Sıfır", 0)).foregroundStyle(Color.secondary.opacity(0.4))
                }
                .chartYAxis { AxisMarks(format: AxisNumber()) }
                .frame(height: 160)
                .accessibilityLabel("Aylık kâr ve zarar")

                Chart {
                    ForEach(months, id: \.self) { month in
                        LineMark(x: .value("Ay", short(month)), y: .value("Bakiye", Double(ledger.closing(month)) / 100))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(Color.primary)
                        PointMark(x: .value("Ay", short(month)), y: .value("Bakiye", Double(ledger.closing(month)) / 100))
                            .symbolSize(ledger.isEstimate(month) ? 20 : 30)
                            .foregroundStyle(ledger.isEstimate(month) ? Color.secondary : Color.primary)
                    }
                }
                .chartYAxis { AxisMarks(format: AxisNumber()) }
                .frame(height: 140)
                .accessibilityLabel("Ay sonu bakiyesi")

                let completed = ledger.completedMonths(year: year)
                if let first = completed.first, let last = completed.last {
                    let span = first == last ? TurkishFormat.monthName(first.month) : "\(TurkishFormat.monthName(first.month))–\(TurkishFormat.monthName(last.month))"
                    AmountRow("Ortalama gelir", ledger.average(.income, year: year) ?? 0)
                    AmountRow("Ortalama gider", ledger.average(.expense, year: year) ?? 0)
                    Text("\(span) \(String(year)), tamamlanan \(completed.count) ay")
                        .font(.footnote)
                        .foregroundStyle(FinanceColor.muted)
                }
            } header: {
                Text("\(String(year)) yılı")
            }

            if !lived.isEmpty {
                Section {
                    YearRow(name: "Ay", income: nil, expense: nil, net: nil)
                        .font(.caption)
                        .foregroundStyle(FinanceColor.muted)
                    ForEach(lived.reversed(), id: \.self) { month in
                        NavigationLink {
                            MonthTableView(month: month)
                                .navigationTitle("Aylık tablo")
                                .navigationBarTitleDisplayMode(.inline)
                        } label: {
                            YearRow(name: TurkishFormat.monthName(month.month), income: ledger.total(.income, in: month), expense: ledger.total(.expense, in: month), net: ledger.net(in: month))
                        }
                        .accessibilityIdentifier("year-row-\(month.key)")
                    }
                    YearRow(
                        name: "Toplam",
                        income: lived.reduce(0) { $0 + ledger.total(.income, in: $1) },
                        expense: lived.reduce(0) { $0 + ledger.total(.expense, in: $1) },
                        net: yearNet
                    )
                    .fontWeight(.bold)
                } header: {
                    Text("Ay ay")
                } footer: {
                    Text("Tutarlar TL. Bir aya dokununca o ayın tablosu açılır.")
                }
            }
        }
    }

    /// No year in the sentence, so no suffix to get wrong.
    private func yearTitle(_ net: Int64, _ year: Int) -> String {
        if net == 0 { return "Başa baş" }
        if year == clock.today.year { return net > 0 ? "Bu yıl kârdasın" : "Bu yıl zarardasın" }
        return net > 0 ? "Yıl kârla kapandı" : "Yıl zararla kapandı"
    }

    private func short(_ month: Month) -> String {
        String(TurkishFormat.monthName(month.month).prefix(3))
    }
}

/// A row of the year table: month, income in green, expense in red, net in
/// its result's colour. With no amounts it is the column titles.
private struct YearRow: View {
    let name: String
    let income: Int64?
    let expense: Int64?
    let net: Int64?

    var body: some View {
        HStack(spacing: 6) {
            Text(name).frame(width: 64, alignment: .leading)
            cell(income.map { Money.format($0, unit: false) } ?? "Gelir", income == nil ? nil : Color.primary)
            cell(expense.map { Money.format($0, unit: false) } ?? "Gider", expense == nil ? nil : Color.primary)
            cell(net.map { Money.signed($0, unit: false) } ?? "Net", net.map { $0 == 0 ? Color.primary : FinanceColor.result($0) })
                .fontWeight(net == nil ? nil : .semibold)
        }
        .font(.footnote.monospacedDigit())
        .accessibilityElement(children: .combine)
    }

    private func cell(_ text: String, _ color: Color?) -> some View {
        Text(text)
            .foregroundStyle(color.map(AnyShapeStyle.init) ?? AnyShapeStyle(FinanceColor.muted))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

/// Month-end reconciliation: the bank's total against the ledger's. More in
/// the bank is the month's interest; less means an expense never entered.
struct ReconcileSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]
    @Query private var settings: [LedgerSettings]
    let month: Month

    @State private var bankText = ""
    @State private var failure: String?
    @FocusState private var focused: Bool

    var body: some View {
        // Built from the queries: the store's ledger() may insert settings,
        // and a body must not write.
        let ledger = LedgerSnapshot(entries: entries, categories: [], settings: settings.first, today: clock.today).ledger
        let day = min(month.lastDay, clock.today)
        let own = ledger.balance(through: day)
        let difference = Money.parse(bankText).map { ledger.reconciliation(bankTotal: $0, on: day) }
        NavigationStack {
            Form {
                Section {
                    TextField("0", text: $bankText)
                        .font(.system(size: 44, weight: .semibold, design: .serif).monospacedDigit())
                        .keyboardType(.decimalPad)
                        .focused($focused)
                        .accessibilityLabel("Bankadaki toplam")
                } header: {
                    Text("Bankadaki toplam, \(TurkishFormat.fullDate(day))")
                }
                Section {
                    AmountRow("Uygulamadaki bakiye", own)
                    if let difference {
                        AmountRow("Fark", difference)
                    }
                } footer: {
                    if let difference {
                        if difference > 0 {
                            Text("Uygulamanın görmediği \(Money.format(difference)) var: büyük ihtimalle bu ayın vade getirisi.")
                        } else if difference < 0 {
                            Text("Bankada \(Money.format(-difference)) daha az var. Girilmemiş bir gider olabilir; hiçbir şey eklenmez.")
                        } else {
                            Text("Tutuyor.")
                        }
                    }
                }
                if let difference, difference > 0 {
                    Section {
                        Button("\(Money.format(difference)) vade getirisi olarak ekle") { add(difference) }
                            .accessibilityIdentifier("add-interest")
                    } footer: {
                        Text("\"\(TurkishFormat.monthName(month.month)) Vade Getirisi\" adıyla, Yatırımlar gelirine, \(TurkishFormat.dayMonth(min(month.lastDay, max(clock.today, month.firstDay)))) tarihli.")
                    }
                }
            }
            .navigationTitle("Ay sonu mutabakatı")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Kapat") { dismiss() } }
            }
            .onAppear { focused = true }
            .alert("Eklenemedi", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: {
                Text(failure ?? "")
            }
        }
    }

    private func add(_ amount: Int64) {
        do {
            try FinanceStore(context: context, today: clock.today).addInterest(amount, for: month)
            dismiss()
        } catch {
            failure = error.financeMessage
        }
    }
}
