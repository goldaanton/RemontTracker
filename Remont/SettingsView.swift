import SwiftUI
import UniformTypeIdentifiers

struct DataDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

struct CSVDoc: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String
    init(text: String) { self.text = text }
    init(configuration: ReadConfiguration) throws {
        text = String(data: configuration.file.regularFileContents ?? Data(), encoding: .utf8) ?? ""
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: Data(text.utf8)) }
}

struct SettingsView: View {
    @Environment(Store.self) private var store
    @State private var title = ""
    @State private var budget: Double?
    @State private var budgetCur: Cur = .UAH
    @State private var savedNote = false

    @State private var exportingData = false
    @State private var importingData = false
    @State private var exportingCSV = false
    @State private var dataDoc = DataDoc(data: Data())
    @State private var csvDoc = CSVDoc(text: "")

    @State private var rDate = Date.now
    @State private var rUSD: Double?
    @State private var rEUR: Double?
    @State private var refreshing = false

    var body: some View {
        Form {
            SwiftUI.Section("Проєкт і бюджет") {
                TextField("Назва", text: $title)
                HStack {
                    TextField("Загальний бюджет", value: $budget, format: .number)
                    Picker("Валюта", selection: $budgetCur) {
                        ForEach(Cur.allCases) { c in Text(c.symbol).tag(c) }
                    }
                    .pickerStyle(.segmented).labelsHidden().frame(width: 140)
                }
                Button(savedNote ? "Збережено ✓" : "Зберегти") {
                    store.updateSettings(ProjectSettings(title: title.isEmpty ? "Ремонт" : title, budget: budget ?? 0, budgetCur: budgetCur))
                    savedNote = true
                }
            }

            syncSection

            ratesSection

            SwiftUI.Section {
                Button("Експортувати CSV…") {
                    csvDoc = CSVDoc(text: store.csv())
                    exportingCSV = true
                }
                .fileExporter(isPresented: $exportingCSV, document: csvDoc, contentType: .commaSeparatedText,
                              defaultFilename: "remont-\(Day.today).csv") { _ in }
            } header: {
                Text("Експорт")
            } footer: {
                Text("Усі витрати: сума в оригінальній валюті, у гривнях, доларах і євро, з курсом на дату. Відкривається в Excel чи Numbers.")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            title = store.settings.title
            budget = store.settings.budget > 0 ? store.settings.budget : nil
            budgetCur = store.settings.budgetCur
        }
        .onChange(of: title) { savedNote = false }
        .onChange(of: budget) { savedNote = false }
        .onChange(of: budgetCur) { savedNote = false }
    }

    // MARK: sync

    private var syncSection: some View {
        SwiftUI.Section {
            LabeledContent("Де зберігаються дані") {
                Text(store.usesExternalFile ? store.fileURL.lastPathComponent : "Лише на цьому пристрої")
                    .foregroundStyle(.secondary)
            }
            if let t = store.lastSync {
                LabeledContent("Остання синхронізація", value: t.formatted(date: .abbreviated, time: .shortened))
            }
            if let err = store.lastError {
                Text(err).foregroundStyle(.red).font(.footnote)
            }
            Button("Створити файл даних в iCloud Drive…") {
                let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601; enc.outputFormatting = [.prettyPrinted, .sortedKeys]
                dataDoc = DataDoc(data: (try? enc.encode(store.data)) ?? Data())
                exportingData = true
            }
            .fileExporter(isPresented: $exportingData, document: dataDoc, contentType: .json, defaultFilename: "Ремонт.json") { result in
                if case .success(let url) = result { store.useFile(url) }
            }
            Button("Відкрити наявний файл даних…") { importingData = true }
                .fileImporter(isPresented: $importingData, allowedContentTypes: [.json]) { result in
                    if case .success(let url) = result { store.useFile(url) }
                }
            if store.usesExternalFile {
                Button("Зберігати лише на цьому пристрої") { store.useLocalFile() }
            }
            Button("Синхронізувати зараз") { store.reload(); store.save() }
        } header: {
            Text("Синхронізація Mac ↔ iPhone")
        } footer: {
            Text("На першому пристрої створіть файл в iCloud Drive, на другому — відкрийте цей самий файл. Обидва пристрої читатимуть і записуватимуть один файл, iCloud сам його синхронізує. Поточні дані зливаються з файлом, нічого не губиться.")
        }
    }

    // MARK: rates

    private var ratesSection: some View {
        SwiftUI.Section {
            if let r = store.currentRate {
                LabeledContent("Актуальний курс (\(Day.pretty(r.date)))",
                               value: "1 $ = \(String(format: "%.4f", r.usd)) ₴ · 1 € = \(String(format: "%.4f", r.eur)) ₴")
            }
            Button {
                refreshing = true
                Task { await store.fixPendingRates(); refreshing = false }
            } label: {
                HStack {
                    Text("Оновити курси й перерахувати витрати")
                    if refreshing { Spacer(); ProgressView().controlSize(.small) }
                }
            }
            DisclosureGroup("Внести курс вручну") {
                DatePicker("Дата", selection: $rDate, displayedComponents: .date)
                TextField("1 $ = ₴", value: $rUSD, format: .number)
                TextField("1 € = ₴", value: $rEUR, format: .number)
                Button("Зберегти курс") {
                    guard let u = rUSD, let e = rEUR, u > 0, e > 0 else { return }
                    store.setRate(Rate(date: Day.string(rDate), usd: u, eur: e, src: "manual"))
                    rUSD = nil; rEUR = nil
                }
                .disabled((rUSD ?? 0) <= 0 || (rEUR ?? 0) <= 0)
            }
            DisclosureGroup("Збережені курси") {
                ForEach(store.data.rates.sorted { $0.date > $1.date }.prefix(40), id: \.date) { r in
                    HStack {
                        Text(Day.pretty(r.date)).monospacedDigit()
                        Spacer()
                        Text(String(format: "$ %.4f   € %.4f", r.usd, r.eur)).monospacedDigit()
                        Text(r.src == "manual" ? "вручну" : "НБУ").font(.caption).foregroundStyle(.secondary).frame(width: 48)
                    }
                }
            }
        } header: {
            Text("Курси НБУ")
        } footer: {
            Text("Курс береться з bank.gov.ua на дату покупки. Якщо його ще немає (немає інтернету чи НБУ ще не встановив), використовується найближчий попередній, а витрата перераховується автоматично, щойно курс з’явиться.")
        }
    }
}
