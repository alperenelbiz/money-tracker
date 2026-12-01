import SwiftData
import SwiftUI

/// The app's root: Hareketler, Aylık tablo, Özet and Ayarlar as tabs, and
/// "Yeni hareket" in the bar just above them, within the thumb's reach:
/// adding an expense is what the app is used for most. Each tab keeps its
/// own stack, so a month chosen in one survives a visit to another.
struct FinanceView: View {
    @Query(FinanceCategory.allDescriptor) private var categories: [FinanceCategory]
    @State private var adding = false

    var body: some View {
        Group {
            if categories.isEmpty {
                NavigationStack {
                    emptyState
                        .navigationTitle("Money Tracker")
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarLeading) {
                                NavigationLink { FinanceSettingsView() } label: {
                                    Label("Ayarlar", systemImage: "gearshape")
                                }
                            }
                        }
                }
            } else {
                TabView {
                    Tab("Hareketler", systemImage: "list.bullet") {
                        screen("Hareketler") { EntriesView() }
                    }
                    Tab("Aylık tablo", systemImage: "tablecells") {
                        screen("Aylık tablo") { MonthTableView() }
                    }
                    Tab("Özet", systemImage: "chart.bar.xaxis") {
                        screen("Özet") { SummaryView() }
                    }
                    Tab("Ayarlar", systemImage: "gearshape") {
                        NavigationStack { FinanceSettingsView() }
                    }
                }
                .tabViewBottomAccessory {
                    Button { adding = true } label: {
                        Label("Yeni hareket", systemImage: "plus")
                            .font(.body.weight(.semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .accessibilityIdentifier("add-entry")
                }
            }
        }
        .sheet(isPresented: $adding) { EntryFormView() }
        // The widget's +.
        .onOpenURL { url in
            if url.host == "new" && !categories.isEmpty { adding = true }
        }
        // The Control Center control.
        .onAppIntentExecution(NewEntryIntent.self) { _ in
            if !categories.isEmpty { adding = true }
        }
    }

    private func screen(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        NavigationStack {
            content()
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Henüz kategori yok", systemImage: "turkishlirasign.circle")
        } description: {
            Text("improve.me'den aldığın yedeği içe aktar ya da kategorilerini kendin kur.")
        } actions: {
            NavigationLink { FinanceDataView() } label: {
                // The accent is ink, near-white in dark mode, where the default white label vanished.
                Text("Verini içe aktar").foregroundStyle(Color(.systemBackground))
            }
            .buttonStyle(.borderedProminent)
            NavigationLink("Kategori ekle") { CategoriesView() }
        }
    }
}
