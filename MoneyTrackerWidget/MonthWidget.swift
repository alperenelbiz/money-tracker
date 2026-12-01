import SwiftData
import SwiftUI
import WidgetKit

@main
struct MoneyTrackerWidgetBundle: WidgetBundle {
    var body: some Widget {
        MonthWidget()
        NewEntryControl()
    }
}

/// "Yeni hareket" for Control Center and the Lock Screen's corners: it opens
/// the app's form (`NewEntryIntent`).
struct NewEntryControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "NewEntry") {
            ControlWidgetButton(action: NewEntryIntent()) {
                Label("Yeni hareket", systemImage: "plus")
            }
        }
        .displayName("Yeni hareket")
        .description("Money Tracker'da yeni hareket formunu açar.")
    }
}

struct MonthWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Month", provider: MonthProvider()) { entry in
            MonthWidgetView(entry: entry)
                .containerBackground(.background, for: .widget)
        }
        .configurationDisplayName("Bu ay")
        .description("Ayın kâr ya da zararı, geliri ve gideri. + yeni hareket formunu açar.")
        .supportedFamilies([.systemMedium, .accessoryRectangular])
    }
}

nonisolated struct MonthProvider: TimelineProvider {
    func placeholder(in context: Context) -> MonthEntry { .placeholder }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (MonthEntry) -> Void) {
        let isPreview = context.isPreview
        Task { @MainActor in completion(isPreview ? .placeholder : Self.load()[0]) }
    }

    /// This month and the next (see `MonthEntry.timeline`), reloaded once the
    /// next one starts; the app reloads it after every save.
    func getTimeline(in context: Context, completion: @escaping @Sendable (Timeline<MonthEntry>) -> Void) {
        Task { @MainActor in
            completion(Timeline(entries: Self.load(), policy: .atEnd))
        }
    }

    @MainActor
    static func load() -> [MonthEntry] {
        guard AppSchema.hasSharedStore else { return MonthEntry.timeline(nil, now: .now) }
        let today = Day.today()
        // Entries only: `FinanceStore.ledger()` would write settings on a fresh store,
        // and a month's totals do not depend on the starting balance.
        let entries = (try? FinanceStore(context: AppSchema.container.mainContext, today: today).allEntries()) ?? []
        return MonthEntry.timeline(Ledger(entries: entries.map(\.snapshot), today: today), now: .now)
    }
}

/// The month table's result card, small: the net in New York, green or red,
/// income and expense under it, and + for a new entry.
struct MonthWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: MonthEntry

    var body: some View {
        if family == .accessoryRectangular { lockScreen } else { home }
    }

    /// The Lock Screen draws in one tint, so the sign carries the result.
    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(entry.month.title).font(.caption.weight(.semibold))
            if entry.needsApp {
                Text("Uygulamayı bir kez aç").font(.caption)
            } else {
                Text(Money.signed(entry.net))
                    .font(.system(.title3, design: .serif).weight(.semibold).monospacedDigit())
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                Text("Gider \(Money.format(entry.expense))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(entry.month.title)
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Link(destination: URL(string: "moneytracker://new")!) {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.primary))
                }
                .accessibilityLabel("Yeni hareket")
            }
            Spacer(minLength: 4)
            if entry.needsApp {
                Text("Verini görmek için uygulamayı bir kez aç.")
                    .font(.subheadline)
                    .foregroundStyle(FinanceColor.muted)
            } else {
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(FinanceColor.muted)
                Text(Money.signed(entry.net))
                    .font(.system(size: 32, weight: .semibold, design: .serif).monospacedDigit())
                    .foregroundStyle(entry.net == 0 ? Color.primary : FinanceColor.result(entry.net))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                HStack(spacing: 20) {
                    total("Gelir", Money.format(entry.income))
                    total("Gider", Money.format(entry.expense))
                }
                .padding(.top, 6)
            }
        }
    }

    private var caption: String {
        entry.net == 0 ? "Başa baş" : entry.net > 0 ? "Bu ay kârdasın" : "Bu ay zarardasın"
    }

    private func total(_ title: String, _ amount: String) -> some View {
        HStack(spacing: 6) {
            Text(title).foregroundStyle(FinanceColor.muted)
            Text(amount).monospacedDigit()
        }
        .font(.footnote.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }
}

#Preview(as: .accessoryRectangular) {
    MonthWidget()
} timeline: {
    MonthEntry.placeholder
}

#Preview(as: .systemMedium) {
    MonthWidget()
} timeline: {
    MonthEntry.placeholder
    MonthEntry(date: .now, month: MonthEntry.placeholder.month, income: 0, expense: 300_00)
}
