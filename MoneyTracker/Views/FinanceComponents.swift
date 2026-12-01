import SwiftData
import SwiftUI

/// Colour in this module means two things: green is income and profit, red
/// is expense and loss; a category group takes a palette hue in its table
/// order, so "Ev" is always the same colour. Groups skip the greenish hues
/// so they never read as a result. Everything else is ink.
nonisolated enum FinanceColor {
    static let groupSwatches = Palette.swatches.filter { !["#c8f23f", "#34d8c4"].contains($0.id) }

    static func group(order: Int) -> Color {
        let swatches = groupSwatches
        return Palette.color(for: swatches[((order % swatches.count) + swatches.count) % swatches.count].id)
    }

    // Light shades keep 4.5:1 on white and on the grouped grey (#F2F2F7).
    static let income = adaptive(light: (0x1A, 0x7A, 0x33), dark: (0x32, 0xD7, 0x4B))
    static let expense = adaptive(light: (0xC9, 0x25, 0x2F), dark: (0xFF, 0x45, 0x3A))

    /// Secondary text, used instead of `.secondary`: in a list row that one
    /// can stay 4:1 on white even with Increase Contrast on. This grey is 6.6:1
    /// there and the system's own in dark mode.
    static let muted = adaptive(light: (0x5C, 0x5C, 0x62), dark: (0x98, 0x98, 0x9F))

    /// A month's or year's net: green for profit, red for loss.
    static func result(_ net: Int64) -> Color {
        net < 0 ? expense : income
    }

    private static func adaptive(light: (Int, Int, Int), dark: (Int, Int, Int)) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(rgb.0) / 255, green: CGFloat(rgb.1) / 255, blue: CGFloat(rgb.2) / 255, alpha: 1)
        })
    }
}

extension FinanceCategory {
    var color: Color { FinanceColor.group(order: groupOrder) }
}

/// A label and an amount the screen is about: the amount in ink, since
/// `LabeledContent` greys its value and a grey figure reads as disabled.
/// A `result` (income minus expense) is signed and green or red, the one
/// place colour goes.
struct AmountRow: View {
    let title: String
    let amount: Int64
    var strong = false
    var result = false

    init(_ title: String, _ amount: Int64, strong: Bool = false, result: Bool = false) {
        self.title = title
        self.amount = amount
        self.strong = strong
        self.result = result
    }

    var body: some View {
        LabeledContent {
            Text(result ? Money.signed(amount) : Money.format(amount))
                .monospacedDigit()
                .fontWeight(strong ? .semibold : .regular)
                .foregroundStyle(result && amount != 0 ? FinanceColor.result(amount) : Color.primary)
        } label: {
            Text(title).fontWeight(strong ? .semibold : .regular)
        }
    }
}

/// A chart axis in Turkish digits with the minus sign the amounts use
/// ("−2.000"), not the locale's hyphen.
nonisolated struct AxisNumber: FormatStyle, Sendable {
    func format(_ value: Double) -> String {
        value.formatted(.number.locale(Locale(identifier: "tr_TR"))).replacingOccurrences(of: "-", with: "−")
    }
}

/// An amount as the lists show it: tabular digits, income marked with "+",
/// receivables quieter — they are neither income nor expense.
struct AmountText: View {
    let kind: EntryKind
    let amount: Int64
    var font: Font = .body

    var body: some View {
        Text(label)
            .font(font.monospacedDigit())
            .foregroundStyle(kind.isReceivable ? FinanceColor.muted : Color.primary)
            .accessibilityLabel(Text(accessibility))
    }

    private var label: String {
        let text = Money.format(amount)
        return kind.sign > 0 ? "+\(text)" : text
    }

    private var accessibility: String {
        "\(kind.title) \(Money.format(amount))"
    }
}

/// The small mark a row wears: its category group's colour, or a hollow ring
/// for a receivable, which has no category.
struct GroupMark: View {
    let category: FinanceCategory?
    var size: CGFloat = 10

    var body: some View {
        Group {
            if let category {
                Circle().fill(category.color)
            } else {
                Circle().strokeBorder(.secondary, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// "‹ Eylül 2026 ›" — month by month, never past the last month with data or
/// the current one. It sits in a List row, where a tap fires every
/// plain-styled button in the row; `.borderless` keeps each chevron its own.
struct MonthSwitcher: View {
    @Binding var month: Month
    let latest: Month

    var body: some View {
        HStack {
            Button { month = month.adding(-1) } label: {
                Image(systemName: "chevron.left").frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Önceki ay")
            Spacer()
            Text(month.title)
                .font(.system(.title2, design: .serif).weight(.semibold))
                .contentTransition(.numericText())
                .accessibilityAddTraits(.isHeader)
            Spacer()
            Button { month = month.adding(1) } label: {
                Image(systemName: "chevron.right").frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .disabled(month >= latest)
            .accessibilityLabel("Sonraki ay")
        }
        .font(.body.weight(.semibold))
        .animation(.snappy, value: month)
    }
}

/// The ledger as the screens read it, rebuilt from the queried models.
struct LedgerSnapshot {
    let ledger: Ledger
    let categories: [UUID: FinanceCategory]

    init(entries: [LedgerEntry], categories: [FinanceCategory], settings: LedgerSettings?, today: Day) {
        ledger = Ledger(
            entries: entries.map(\.snapshot),
            startingBalance: settings?.startingBalance ?? 0,
            startingDay: settings?.start ?? today.startOfYear,
            today: today
        )
        self.categories = Dictionary(uniqueKeysWithValues: categories.map { ($0.id, $0) })
    }

    /// The last month worth showing: today's, or a later one with planned entries.
    var latestMonth: Month {
        max(Month(ledger.today), ledger.planned.last.map { Month($0.day) } ?? Month(ledger.today))
    }
}

extension FinanceStore.StoreError {
    /// What went wrong, in the form's words.
    var message: String {
        switch self {
        case .nonPositiveAmount: "Tutar sıfırdan büyük olmalı."
        case .missingCategory: "Bir kategori seç."
        case .categoryKindMismatch: "Bu kategori bu türe ait değil. Başka bir kategori seç."
        case .missingCounterparty: "Kimin için olduğunu yaz."
        case .emptyName: "Ad boş olamaz."
        case .duplicateName: "Bu adda bir kategori zaten var."
        case .categoryInUse: "Bu kategori kullanılıyor (hareket, tekrarlayan hareket ya da taksit); silinemez, arşivlenebilir."
        case .badInstallmentCount: "Taksit sayısı 2 ile 36 arasında olmalı."
        case .nothingLeftToPay: "Bu kadar taksit zaten ödenmiş. Taksit sayısını artır."
        }
    }
}

extension Error {
    var financeMessage: String {
        (self as? FinanceStore.StoreError)?.message ?? "Kaydedilemedi. Tekrar dene."
    }
}
