import SwiftData
import SwiftUI
import UniformTypeIdentifiers

/// Import and export. An import is read and checked in full, then shown with
/// every suggestion as a choice; nothing is written until it is confirmed.
struct FinanceDataView: View {
    @Environment(\.modelContext) private var context
    @Environment(Clock.self) private var clock

    @State private var importing = false
    @State private var exportingJSON = false
    @State private var exportingCSV = false
    @State private var jsonDocument: BackupDocument?
    @State private var csvDocument: CSVDocument?
    @State private var plan: FinanceImportPlan?
    @State private var message: String?
    @State private var failure: String?

    var body: some View {
        List {
            Section {
                Button("Dosyadan içe aktar") { importing = true }
            } header: {
                Text("İçe aktar")
            } footer: {
                Text("improve.me'den ya da Money Tracker'dan alınan gelir-gider yedeğini seç. Aynı dosyayı iki kez aktarmak çift kayıt oluşturmaz.")
            }
            Section {
                Button("Yedek dosyası oluştur") { prepareJSON() }
                Button("CSV olarak dışa aktar") { prepareCSV() }
            } header: {
                Text("Dışa aktar")
            } footer: {
                Text("Yedek her şeyi geri yüklenebilir biçimde tutar. CSV, Excel'de açmak için: noktalı virgülle ayrılmış, ondalık virgüllü.")
            }
            if let message {
                Section { Text(message) }
            }
        }
        .navigationTitle("İçe ve dışa aktar")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { read($0) }
        .fileExporter(isPresented: $exportingJSON, document: jsonDocument, contentType: .json,
                      defaultFilename: "money-tracker-\(clock.today.key)") { result in
            if case .success = result { message = "Yedek kaydedildi." }
        }
        .fileExporter(isPresented: $exportingCSV, document: csvDocument, contentType: .commaSeparatedText,
                      defaultFilename: "money-tracker-\(clock.today.key)") { result in
            if case .success = result { message = "CSV kaydedildi." }
        }
        .sheet(item: Binding(get: { plan.map(FinancePlanBox.init) }, set: { plan = $0?.plan })) { box in
            FinanceImportSheet(plan: box.plan) { choices in apply(box.plan, choices) }
        }
        .alert("İçe aktarılamadı", isPresented: .constant(failure != nil)) {
            Button("Tamam") { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var service: FinanceBackupService { FinanceBackupService(context: context, today: clock.today) }

    private func read(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            plan = try service.plan(FinanceBackupService.decode(Data(contentsOf: url)))
        } catch let error as FinanceBackupError {
            failure = error.errorDescription
        } catch {
            failure = FinanceBackupError.unreadable.errorDescription
        }
    }

    private func apply(_ plan: FinanceImportPlan, _ choices: FinanceImportPlan.Choices) {
        do {
            let count = try service.apply(plan, choices: choices)
            message = "İçe aktarıldı: \(count) yeni hareket."
        } catch {
            failure = "Kayıt sırasında bir sorun çıktı; hiçbir şey değişmedi. Tekrar dene."
        }
        self.plan = nil
    }

    private func prepareJSON() {
        do {
            jsonDocument = BackupDocument(data: try service.exportData())
            exportingJSON = true
        } catch {
            failure = "Yedek oluşturulamadı. Tekrar dene."
        }
    }

    private func prepareCSV() {
        do {
            csvDocument = CSVDocument(data: try service.exportCSV())
            exportingCSV = true
        } catch {
            failure = "CSV oluşturulamadı. Tekrar dene."
        }
    }
}

private struct FinancePlanBox: Identifiable {
    let plan: FinanceImportPlan
    var id: String { "\(plan.backup.exportedAt.timeIntervalSince1970)-\(plan.newEntries.count)" }
}

/// What the import will do, and each suggestion as a switch — all on to start.
struct FinanceImportSheet: View {
    @Environment(\.dismiss) private var dismiss
    let plan: FinanceImportPlan
    let onConfirm: (FinanceImportPlan.Choices) -> Void

    @State private var choices = FinanceImportPlan.Choices()
    @State private var blankTexts: [String: String] = [:]
    @State private var loaded = false

    var body: some View {
        let hints = plan.hints
        NavigationStack {
            List {
                Section {
                    LabeledContent("Yeni hareket", value: "\(plan.importedCount(choices))")
                    LabeledContent("Zaten olan", value: "\(plan.alreadyPresent)")
                    LabeledContent("Yeni kategori", value: "\(plan.newCategoryCount)")
                    LabeledContent("Taksit planı", value: "\(plan.backup.plans.count - plan.existingPlans.count)")
                    if let balance = plan.backup.startingBalance, let day = plan.backup.startingDay.flatMap(Day.init(key:)) {
                        LabeledContent("Başlangıç bakiyesi", value: "\(Money.format(balance)), \(TurkishFormat.fullDate(day))")
                    }
                } footer: {
                    Text("Dosya \(TurkishFormat.fullDate(Day(plan.backup.exportedAt))) tarihinde hazırlanmış.")
                }

                if !plan.twins.isEmpty {
                    Section {
                        ForEach(plan.twins.keys.sorted(), id: \.self) { index in
                            Toggle(isOn: binding(\.importTwins, index)) { twinLabel(plan.newEntries[index], plan.twins[index]!) }
                                .accessibilityIdentifier("twin-\(index)")
                        }
                    } header: {
                        Text("Telefonda zaten olabilir")
                    } footer: {
                        Text("Aynı gün aynı tutarda girilmiş bir hareket ya da o ay onaylanmış bir şablon var. Açık olanlar yine de aktarılır.")
                    }
                }

                if !hints.corrections.isEmpty {
                    Section("Düzeltilenler") {
                        ForEach(hints.corrections, id: \.sourceKey) { fix in
                            Text("\(fix.from) → \(fix.to)")
                        }
                    }
                }

                if !hints.blankAmounts.isEmpty {
                    Section {
                        ForEach(hints.blankAmounts, id: \.sourceKey) { blank in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(blank.note)
                                    Text(Day(key: blank.day).map(TurkishFormat.fullDate) ?? blank.day)
                                        .font(.subheadline).foregroundStyle(FinanceColor.muted)
                                }
                                Spacer()
                                TextField("Tutar", text: Binding(
                                    get: { blankTexts[blank.sourceKey] ?? "" },
                                    set: { text in
                                        blankTexts[blank.sourceKey] = text
                                        choices.blankAmounts[blank.sourceKey] = Money.parse(text)
                                    }
                                ))
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                                .frame(maxWidth: 120)
                            }
                        }
                    } header: {
                        Text("Tutarı boş satırlar")
                    } footer: {
                        Text("Boş bırakılırsa aktarılmaz. Vade getirisini sonra ay sonu mutabakatıyla da girebilirsin.")
                    }
                }

                if !hints.receivables.isEmpty {
                    Section {
                        ForEach(Array(hints.receivables.enumerated()), id: \.offset) { index, pair in
                            if plan.settledReceivables.contains(index) {
                                receivableLabel(pair).foregroundStyle(FinanceColor.muted)
                            } else {
                                Toggle(isOn: binding(\.receivables, index)) { receivableLabel(pair) }
                            }
                        }
                    } header: {
                        Text("Alacak önerileri")
                    } footer: {
                        Text("Başkası için ödenen para gider, geri gelen para gelir sayılmaz; bakiye değişmez.")
                    }
                }

                if !hints.templates.isEmpty {
                    Section("Tekrarlayan hareket önerileri") {
                        ForEach(Array(hints.templates.enumerated()), id: \.offset) { index, template in
                            if plan.existingTemplates.contains(template.ref) {
                                Text("\(template.title), zaten var").foregroundStyle(FinanceColor.muted)
                            } else {
                                Toggle(isOn: binding(\.templates, index)) {
                                    VStack(alignment: .leading) {
                                        Text(template.title)
                                        Text("Ayın \(template.dayOfMonth). günü, \(template.amount.map { Money.format($0) } ?? "tutar sorulur")")
                                            .font(.subheadline).foregroundStyle(FinanceColor.muted)
                                    }
                                }
                            }
                        }
                    }
                }

                if !hints.merges.isEmpty {
                    Section {
                        ForEach(Array(hints.merges.enumerated()), id: \.offset) { index, merge in
                            Toggle(isOn: binding(\.merges, index)) {
                                VStack(alignment: .leading) {
                                    Text(merge.to)
                                    Text(merge.from.joined(separator: ", ") + " de bu adla aktarılır")
                                        .font(.subheadline).foregroundStyle(FinanceColor.muted)
                                }
                            }
                        }
                    } header: {
                        Text("Aynı açıklamanın farklı yazılışları")
                    }
                }
            }
            .navigationTitle("İçe aktarma özeti")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Vazgeç") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("İçe aktar") { onConfirm(choices) }
                        .accessibilityIdentifier("confirm-finance-import")
                }
            }
            .onAppear {
                guard !loaded else { return }
                loaded = true
                choices = plan.defaultChoices
            }
        }
    }

    private func binding(_ path: WritableKeyPath<FinanceImportPlan.Choices, Set<Int>>, _ index: Int) -> Binding<Bool> {
        Binding(
            get: { choices[keyPath: path].contains(index) },
            set: { on in
                if on { choices[keyPath: path].insert(index) } else { choices[keyPath: path].remove(index) }
            }
        )
    }

    private func twinLabel(_ record: FinanceBackup.EntryRecord, _ twin: LedgerEntry) -> some View {
        let category = plan.backup.categories.first { $0.ref == record.categoryRef }?.name ?? record.kind.title
        let day = Day(key: record.day).map(TurkishFormat.dayMonth) ?? record.day
        return VStack(alignment: .leading) {
            Text("\(record.note.isEmpty ? category : record.note), \(Money.format(record.amount))")
            Text("\(day), \(category). Telefonda: \(twin.note.isEmpty ? twin.category?.name ?? twin.entryKind.title : twin.note), \(Money.format(twin.amount))")
                .font(.subheadline)
                .foregroundStyle(FinanceColor.muted)
        }
    }

    private func receivableLabel(_ pair: FinanceBackup.ReceivablePair) -> some View {
        let expense = plan.backup.entries.first { $0.sourceKey == pair.expenseKey }
        let people = pair.shares.map { "\($0.counterparty) \(Money.format($0.amount))" }.joined(separator: ", ")
        return VStack(alignment: .leading) {
            Text("\(expense?.note ?? "") \(expense.map { Money.format($0.amount) } ?? "")")
            Text("\(expense.flatMap { Day(key: $0.day) }.map(TurkishFormat.dayMonth) ?? ""): \(people)")
                .font(.subheadline).foregroundStyle(FinanceColor.muted)
        }
    }
}

struct CSVDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.commaSeparatedText]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct BackupDocument: FileDocument {
    static let readableContentTypes: [UTType] = [.json]
    let data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
