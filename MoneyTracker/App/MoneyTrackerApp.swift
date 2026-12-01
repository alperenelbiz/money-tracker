import SwiftData
import SwiftUI
import UIKit

@main
struct MoneyTrackerApp: App {
    @Environment(\.scenePhase) private var scenePhase
    @State private var clock = Clock()

    init() {
        if AppSchema.isUITesting {
            UITestSeed.seedIfRequested(AppSchema.container.mainContext)
        }
    }

    var body: some Scene {
        WindowGroup {
            FinanceView()
                .environment(clock)
                .onAppear(perform: Self.raiseContrast)
        }
        .modelContainer(AppSchema.container)
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { clock.refresh() }
        }
    }

    /// The system greys (list headers and footers, values, chart axes) are
    /// about 3.4:1 on white; their Increase Contrast shades are 5.3-6:1. The app
    /// always takes those, whatever the phone's setting.
    private static func raiseContrast() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows { window.traitOverrides.accessibilityContrast = .high }
        }
    }
}

/// Sample data for UI tests, behind `-uiTesting -seedFinance`, or a real
/// export for screenshots, behind `-uiTesting -importFinanceFile <path>`
/// (debug builds only).
enum UITestSeed {
    static func seedIfRequested(_ context: ModelContext) {
        let arguments = ProcessInfo.processInfo.arguments
        #if DEBUG
        if let index = arguments.firstIndex(of: "-importFinanceFile"), arguments.indices.contains(index + 1),
           let data = FileManager.default.contents(atPath: arguments[index + 1]) {
            let service = FinanceBackupService(context: context)
            if let plan = try? service.plan(FinanceBackupService.decode(data)) { try? service.apply(plan, choices: plan.defaultChoices) }
        }
        #endif
        if arguments.contains("-seedFinance") { seedFinance(context) }
    }

    /// A small made-up ledger: two groups, a few entries this month, a
    /// receivable, one template due today so the approval row shows, and a
    /// paused one.
    private static func seedFinance(_ context: ModelContext) {
        let today = Day.today()
        let store = FinanceStore(context: context, today: today)
        guard let rent = try? store.addCategory(name: "Kira", kind: .expense, group: "Ev"),
              let market = try? store.addCategory(name: "Market", kind: .expense, group: "Günlük"),
              let food = try? store.addCategory(name: "Yemek", kind: .expense, group: "Günlük"),
              let salary = try? store.addCategory(name: "Maaş", kind: .income, group: "Ücretler")
        else { return }
        try? store.setStartingBalance(5_000_00, on: today.startOfYear)
        try? store.add(.income, amount: 40_000_00, on: today.startOfMonth, note: "Acme", category: salary)
        try? store.add(.expense, amount: 120_50, on: today, note: "Köşe Kafe", category: food)
        // Kept inside this month, so the month's totals hold on its first days too.
        try? store.add(.expense, amount: 845_20, on: max(today.adding(days: -1), today.startOfMonth), note: "Semt Pazarı", category: market)
        try? store.add(.expense, amount: 95_00, on: max(today.adding(days: -2), today.startOfMonth), note: "Köşe Kafe", category: food)
        try? store.add(.lent, amount: 300_00, on: today, note: "Konser Bileti", category: nil, counterparty: "Bora")
        if let template = try? store.addTemplate(title: "Kira", kind: .expense, category: rent, amount: 15_000_00, dayOfMonth: today.day) {
            template.createdAt = today.startOfMonth.date()
            try? context.save()
        }
        // Paused since three months ago, so turning it back on shows what a
        // pause leaves behind.
        if let dues = try? store.addCategory(name: "Aidat", kind: .expense, group: "Ev"),
           let template = try? store.addTemplate(title: "Aidat", kind: .expense, category: dues, amount: 1_250_00, dayOfMonth: 1) {
            template.createdAt = Month(today).adding(-3).firstDay.date()
            template.isActive = false
            try? context.save()
        }
    }
}
