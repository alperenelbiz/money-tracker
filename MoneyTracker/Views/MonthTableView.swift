import Charts
import SwiftData
import SwiftUI

/// Aylık tablo: the Excel's month × category sheets, one month at a time —
/// twelve columns do not fit an upright phone. First the month's result
/// (green profit, red loss) and how it built up day by day, then the groups,
/// closed: a tap opens a group's categories, a category opens its year.
struct MonthTableView: View {
    @Environment(Clock.self) private var clock
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]
    @Query(FinanceCategory.allDescriptor) private var categories: [FinanceCategory]
    @Query private var settings: [LedgerSettings]

    /// nil follows today, so a screen left open past midnight moves on with it.
    @State private var month: Month?
    /// Open groups, keyed by kind and name; every group starts closed.
    @State private var expanded: Set<String> = []

    init(month: Month? = nil) {
        _month = State(initialValue: month)
    }

    /// Reads the state each time, so two writes in one tap build on each other
    /// rather than on the month the body was drawn with.
    private var shownMonth: Binding<Month> {
        Binding(get: { month ?? Month(clock.today) }, set: { month = $0 })
    }

    var body: some View {
        let snapshot = LedgerSnapshot(entries: entries, categories: categories, settings: settings.first, today: clock.today)
        let shown = month ?? Month(clock.today)
        let ledger = snapshot.ledger
        let totals = ledger.categoryTotals(in: shown)
        let income = ledger.total(.income, in: shown)
        let expense = ledger.total(.expense, in: shown)
        List {
            MonthSwitcher(month: shownMonth, latest: snapshot.latestMonth)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            if income > 0 || expense > 0 {
                Section {
                    MonthResult(title: resultTitle(income - expense, shown), income: income, expense: expense)
                }
                let points = ledger.runningNet(in: shown)
                if points.count > 1 {
                    Section {
                        RunningNetChart(points: points, month: shown)
                    } header: {
                        Text("Ay içinde kâr/zarar")
                    }
                }
            }
            ForEach([EntryKind.expense, .income], id: \.self) { kind in
                let groups = self.groups(kind.categoryKind!, totals)
                Section {
                    if groups.isEmpty {
                        Text(kind == .expense ? "Bu ay gider yok." : "Bu ay gelir yok.")
                            .foregroundStyle(FinanceColor.muted)
                    }
                    ForEach(groups, id: \.name) { group in
                        let key = "\(kind.rawValue)|\(group.name)"
                        let isOpen = expanded.contains(key)
                        Button {
                            withAnimation(.snappy) { toggle(key) }
                        } label: {
                            GroupRow(group: group, share: ledger.share(of: group.total, kind, in: shown), isOpen: isOpen)
                        }
                        .foregroundStyle(.primary)
                        .accessibilityIdentifier("group-\(group.name)")
                        if isOpen {
                            ForEach(group.rows, id: \.category.id) { row in
                                NavigationLink {
                                    CategoryDetailView(category: row.category, month: shown)
                                } label: {
                                    CategoryRow(name: row.category.name, total: row.total, share: ledger.share(of: row.total, kind, in: shown))
                                }
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text(kind == .expense ? "Giderler" : "Gelirler")
                        Spacer()
                        Text(Money.format(ledger.total(kind, in: shown)))
                            .monospacedDigit()
                    }
                    .font(.headline)
                    .foregroundStyle(.primary)
                }
            }
            let receivables = ledger.entries(in: shown).filter(\.kind.isReceivable)
            if !receivables.isEmpty {
                Section {
                    NavigationLink {
                        EntriesView(month: shown, kind: .receivable).navigationTitle("\(shown.title), alacaklar")
                    } label: {
                        Text("\(receivables.count) alacak hareketi gelir ve gidere girmedi")
                            .font(.subheadline)
                            .foregroundStyle(FinanceColor.muted)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
    }

    private func toggle(_ key: String) {
        if expanded.contains(key) { expanded.remove(key) } else { expanded.insert(key) }
    }

    /// No month name in the sentence: its suffix would change with the month.
    private func resultTitle(_ net: Int64, _ shown: Month) -> String {
        let current = Month(clock.today)
        if net == 0 { return "Başa baş" }
        if shown == current { return net > 0 ? "Bu ay kârdasın" : "Bu ay zarardasın" }
        if shown > current { return net > 0 ? "Plana göre kâr" : "Plana göre zarar" }
        return net > 0 ? "Kârla kapandı" : "Zararla kapandı"
    }

    fileprivate struct Group {
        let name: String
        let color: Color
        let total: Int64
        let rows: [(category: FinanceCategory, total: Int64)]
    }

    /// Only what moved this month: an empty category or group is left out.
    private func groups(_ kind: CategoryKind, _ totals: [UUID: Int64]) -> [Group] {
        let used = categories
            .filter { $0.categoryKind == kind && (totals[$0.id] ?? 0) > 0 }
            .sorted { ($0.groupOrder, $0.sortOrder, $0.name) < ($1.groupOrder, $1.sortOrder, $1.name) }
        var result: [Group] = []
        for category in used {
            let total = totals[category.id] ?? 0
            if let last = result.last, last.name == category.group {
                result[result.count - 1] = Group(name: last.name, color: last.color, total: last.total + total, rows: last.rows + [(category, total)])
            } else {
                result.append(Group(name: category.group, color: category.color, total: total, rows: [(category, total)]))
            }
        }
        return result
    }
}

private let turkish = Locale(identifier: "tr_TR")

/// The month's result, large and in its colour, then income against expense
/// as two bars on one scale.
private struct MonthResult: View {
    let title: String
    let income: Int64
    let expense: Int64

    var body: some View {
        let net = income - expense
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline)
                    .foregroundStyle(FinanceColor.muted)
                Text(Money.signed(net))
                    .font(.system(size: 40, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(net == 0 ? Color.primary : FinanceColor.result(net))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .accessibilityIdentifier("month-net")
                if income > 0 {
                    Text("Tasarruf oranı \(Double(net) / Double(income), format: .percent.precision(.fractionLength(1)).locale(turkish))")
                        .font(.subheadline)
                        .foregroundStyle(FinanceColor.muted)
                }
            }
            FlowBar(title: "Gelir", amount: income, scale: max(income, expense), color: FinanceColor.income)
            FlowBar(title: "Gider", amount: expense, scale: max(income, expense), color: FinanceColor.expense)
        }
        .padding(.vertical, 4)
    }
}

private struct FlowBar: View {
    let title: String
    let amount: Int64
    let scale: Int64
    let color: Color

    var body: some View {
        VStack(spacing: 5) {
            HStack {
                Text(title)
                Spacer()
                Text(Money.format(amount))
                    .fontWeight(.semibold)
                    .monospacedDigit()
            }
            .font(.subheadline)
            Capsule()
                .fill(Color(.tertiarySystemFill))
                .frame(height: 10)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Capsule()
                            .fill(color)
                            .frame(width: scale == 0 ? 0 : proxy.size.width * Double(amount) / Double(scale))
                    }
                }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Income minus expense from the first of the month to each day: green while
/// in profit, red while in loss, the colour changing where the line crosses 0.
private struct RunningNetChart: View {
    let points: [Ledger.DayNet]
    let month: Month

    var body: some View {
        let values = points.map { Double($0.net) / 100 }
        let high = max(0, values.max() ?? 0)
        let low = min(0, values.min() ?? 0)
        // Both marks' gradients span low…high, so zero sits at this fraction from the top.
        let zero = high == low ? 1 : high / (high - low)
        let split = LinearGradient(
            stops: [
                .init(color: FinanceColor.income, location: 0),
                .init(color: FinanceColor.income, location: zero),
                .init(color: FinanceColor.expense, location: zero),
                .init(color: FinanceColor.expense, location: 1),
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        let last = points.last!.net
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                ForEach(points, id: \.day) { point in
                    AreaMark(
                        x: .value("Gün", point.day.date()),
                        yStart: .value("Sıfır", 0),
                        yEnd: .value("Net", Double(point.net) / 100)
                    )
                    .foregroundStyle(split.opacity(0.15))
                    LineMark(x: .value("Gün", point.day.date()), y: .value("Net", Double(point.net) / 100))
                        .foregroundStyle(split)
                        .lineStyle(StrokeStyle(lineWidth: 2.4, lineJoin: .round))
                }
                RuleMark(y: .value("Sıfır", 0))
                    .foregroundStyle(Color.secondary.opacity(0.6))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 4]))
            }
            .chartXScale(domain: month.firstDay.date()...month.lastDay.date())
            .chartXAxis {
                AxisMarks(values: [1, 10, 20, month.lastDay.day].map { month.day($0).date() }) {
                    AxisGridLine()
                    AxisValueLabel(format: .dateTime.day().locale(turkish))
                }
            }
            .chartYAxis { AxisMarks(format: AxisNumber()) }
            .frame(height: 170)
            .accessibilityLabel("Ay içinde kâr ve zarar")
            .accessibilityValue("Son durum \(Money.signed(last))")
            Text("Ay başından o güne kadar gelir eksi gider.")
                .font(.footnote)
                .foregroundStyle(FinanceColor.muted)
        }
        .padding(.vertical, 4)
    }
}

/// A group, closed or open: its colour, name and category count, its share
/// of the month's income or expense, the total, and a chevron that turns.
private struct GroupRow: View {
    let group: MonthTableView.Group
    let share: Double
    let isOpen: Bool

    var body: some View {
        HStack(spacing: 10) {
            Circle().fill(group.color).frame(width: 10, height: 10)
            VStack(alignment: .leading, spacing: 1) {
                Text(group.name).font(.body.weight(.semibold))
                Text("\(group.rows.count) kategori")
                    .font(.caption)
                    .foregroundStyle(FinanceColor.muted)
            }
            Spacer()
            Text(share, format: .percent.precision(.fractionLength(1)).locale(turkish))
                .font(.caption.monospacedDigit())
                .foregroundStyle(FinanceColor.muted)
            Text(Money.format(group.total))
                .font(.body.weight(.semibold).monospacedDigit())
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(FinanceColor.muted)
                .rotationEffect(.degrees(isOpen ? 90 : 0))
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
        .accessibilityValue(isOpen ? "açık" : "kapalı")
        .accessibilityHint(isOpen ? "Kategorileri gizler" : "Kategorileri gösterir")
    }
}

private struct CategoryRow: View {
    let name: String
    let total: Int64
    let share: Double

    var body: some View {
        HStack {
            Text(name).padding(.leading, 20)
            Spacer()
            Text(share, format: .percent.precision(.fractionLength(1)).locale(turkish))
                .font(.caption.monospacedDigit())
                .foregroundStyle(FinanceColor.muted)
            Text(Money.format(total))
                .monospacedDigit()
        }
        .accessibilityElement(children: .combine)
    }
}

/// One category across its year: a bar per month (tap one to move to it),
/// then that month's entries.
struct CategoryDetailView: View {
    @Environment(Clock.self) private var clock
    @Query(LedgerEntry.allDescriptor) private var entries: [LedgerEntry]
    let category: FinanceCategory
    @State var month: Month
    @State private var selectedName: String?

    var body: some View {
        let ledger = Ledger(entries: entries.map(\.snapshot), today: clock.today)
        let year = (1...12).map { Month(year: month.year, month: $0) }
        let totals = year.map { ledger.categoryTotals(in: $0)[category.id] ?? 0 }
        List {
            Section {
                Chart {
                    ForEach(Array(zip(year, totals)), id: \.0) { item in
                        BarMark(
                            x: .value("Ay", TurkishFormat.monthName(item.0.month).prefix(3).description),
                            y: .value("Tutar", Double(item.1) / 100)
                        )
                        .foregroundStyle(item.0 == month ? category.color : category.color.opacity(0.3))
                        .cornerRadius(3)
                    }
                }
                .chartXSelection(value: $selectedName)
                .chartYAxis { AxisMarks(format: AxisNumber()) }
                .frame(height: 180)
                .onChange(of: selectedName) { _, name in
                    if let name, let index = year.firstIndex(where: { TurkishFormat.monthName($0.month).prefix(3).description == name }) {
                        month = year[index]
                    }
                }
                AmountRow("\(String(month.year)) toplamı", totals.reduce(0, +))
                if let average = ledger.average(category: category.id, year: month.year) {
                    AmountRow("Aylık ortalama", average)
                }
            }
            Section(month.title) {
                let shown = entries.filter { $0.category?.id == category.id && month.contains($0.date) }
                if shown.isEmpty {
                    Text("Bu ay hareket yok.").foregroundStyle(FinanceColor.muted)
                }
                ForEach(shown) { entry in
                    EntryRow(entry: entry, showsDay: true)
                }
            }
        }
        .navigationTitle(category.name)
    }
}
