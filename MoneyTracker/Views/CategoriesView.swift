import SwiftData
import SwiftUI

/// Categories by kind and group. Drag to reorder within a group; a used
/// category is archived rather than deleted, so its months stay whole.
struct CategoriesView: View {
    @Environment(\.modelContext) private var context
    @Environment(Clock.self) private var clock
    @Query(FinanceCategory.allDescriptor) private var categories: [FinanceCategory]

    @State private var kind: CategoryKind = .expense
    @State private var adding = false
    @State private var renaming: FinanceCategory?
    @State private var newName = ""
    @State private var failure: String?

    var body: some View {
        let mine = categories.filter { $0.categoryKind == kind }
        let active = mine.filter { !$0.isArchived }
        let archived = mine.filter(\.isArchived)
        List {
            Picker("Tür", selection: $kind) {
                ForEach(CategoryKind.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())

            ForEach(groups(active), id: \.self) { group in
                let rows = active.filter { $0.group == group }
                Section {
                    ForEach(rows) { category in
                        row(category)
                    }
                    .onMove { from, to in
                        var reordered = rows
                        reordered.move(fromOffsets: from, toOffset: to)
                        run { try $0.reorder(reordered) }
                    }
                } header: {
                    HStack(spacing: 8) {
                        GroupMark(category: rows.first)
                        Text(group)
                    }
                }
            }
            if !archived.isEmpty {
                Section("Arşiv") {
                    ForEach(archived) { row($0).foregroundStyle(FinanceColor.muted) }
                }
            }
        }
        .navigationTitle("Kategoriler")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { EditButton() }
            ToolbarItem(placement: .topBarTrailing) {
                Button { adding = true } label: { Label("Kategori ekle", systemImage: "plus") }
            }
        }
        .sheet(isPresented: $adding) { CategoryFormSheet(kind: kind, groups: groups(active)) }
        .alert("Adını değiştir", isPresented: .constant(renaming != nil)) {
            TextField("Ad", text: $newName)
            Button("Vazgeç", role: .cancel) { renaming = nil }
            Button("Kaydet") {
                if let category = renaming { run { try $0.rename(category, to: newName) } }
                renaming = nil
            }
        }
        .alert("Yapılamadı", isPresented: .constant(failure != nil)) {
            Button("Tamam") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private func row(_ category: FinanceCategory) -> some View {
        HStack {
            Text(category.name)
            Spacer()
            Text("\(category.entries.count)")
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(FinanceColor.muted)
                .accessibilityLabel("\(category.entries.count) hareket")
        }
        .contentShape(.rect)
        .onTapGesture {
            newName = category.name
            renaming = category
        }
        .swipeActions {
            if category.entries.isEmpty {
                Button("Sil", role: .destructive) { run { try $0.deleteCategory(category) } }
            }
            Button(category.isArchived ? "Geri al" : "Arşivle") {
                run { try $0.setArchived(!category.isArchived, category) }
            }
            .tint(.gray)
        }
    }

    private func groups(_ categories: [FinanceCategory]) -> [String] {
        var seen: [String] = []
        for category in categories.sorted(by: { ($0.groupOrder, $0.sortOrder) < ($1.groupOrder, $1.sortOrder) }) where !seen.contains(category.group) {
            seen.append(category.group)
        }
        return seen
    }

    private func run(_ action: (FinanceStore) throws -> Void) {
        do { try action(FinanceStore(context: context, today: clock.today)) } catch { failure = error.financeMessage }
    }
}

struct CategoryFormSheet: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(Clock.self) private var clock
    let kind: CategoryKind
    let groups: [String]

    @State private var name = ""
    @State private var group = ""
    @State private var newGroup = ""
    @State private var failure: String?

    var body: some View {
        NavigationStack {
            Form {
                Section { TextField("Ad", text: $name) }
                Section("Grup") {
                    Picker("Grup", selection: $group) {
                        ForEach(groups, id: \.self) { Text($0).tag($0) }
                        Text("Yeni grup").tag("")
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                    if group.isEmpty { TextField("Grup adı", text: $newGroup) }
                }
            }
            .navigationTitle(kind == .expense ? "Gider kategorisi" : "Gelir kategorisi")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Ekle") { save() }
                        .disabled(FinanceStore.clean(name) == nil || FinanceStore.clean(group.isEmpty ? newGroup : group) == nil)
                }
            }
            .onAppear { group = groups.first ?? "" }
            .alert("Eklenemedi", isPresented: .constant(failure != nil)) {
                Button("Tamam") { failure = nil }
            } message: { Text(failure ?? "") }
        }
    }

    private func save() {
        do {
            try FinanceStore(context: context, today: clock.today).addCategory(name: name, kind: kind, group: group.isEmpty ? newGroup : group)
            dismiss()
        } catch {
            failure = error.financeMessage
        }
    }
}
