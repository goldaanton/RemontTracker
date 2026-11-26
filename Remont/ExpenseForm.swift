import SwiftUI

struct ExpenseForm: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let sheet: ExpenseSheet

    @State private var amount: Double?
    @State private var currency: Cur = .UAH
    @State private var date = Date.now
    @State private var categoryId = ""
    @State private var newCategory = ""
    @State private var note = ""
    @State private var room = ""
    @State private var vendor = ""
    @State private var status: ExpenseStatus = .paid

    @State private var rate: Rate?
    @State private var loadingRate = false
    @State private var manual = false
    @State private var manualUSD: Double?
    @State private var manualEUR: Double?
    @State private var confirmDelete = false
    @AppStorage("lastCur") private var lastCur: Cur = .UAH
    @AppStorage("lastCat") private var lastCat = ""

    private static let newCatTag = "__new"
    private var editing: Expense? { if case .edit(let e) = sheet { return e } else { return nil } }
    private var day: String { Day.string(date) }

    private var effectiveRate: (usd: Double, eur: Double)? {
        if manual, let u = manualUSD, let e = manualEUR, u > 0, e > 0 { return (u, e) }
        if !manual, let r = rate { return (r.usd, r.eur) }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                SwiftUI.Section {
                    HStack {
                        TextField("Сума", value: $amount, format: .number)
                            .font(.system(size: 30, weight: .semibold, design: .rounded))
                            #if os(iOS)
                            .keyboardType(.decimalPad)
                            #endif
                        Picker("Валюта", selection: $currency) {
                            ForEach(Cur.allCases) { c in Text(c.symbol).tag(c) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 140)
                    }
                    Picker("Статус", selection: $status) {
                        ForEach(ExpenseStatus.allCases) { s in Text(s.title).tag(s) }
                    }
                    .pickerStyle(.segmented)
                }

                SwiftUI.Section {
                    Picker("Категорія", selection: $categoryId) {
                        ForEach(store.categories) { c in
                            Label { Text(c.name) } icon: { Image(systemName: "circle.fill").foregroundStyle(c.color) }
                                .tag(c.id)
                        }
                        Text("+ Нова категорія…").tag(Self.newCatTag)
                    }
                    if categoryId == Self.newCatTag {
                        TextField("Назва нової категорії", text: $newCategory)
                    }
                    DatePicker("Дата", selection: $date, displayedComponents: .date)
                        .environment(\.locale, Locale(identifier: "uk_UA"))
                    TextField("Опис (напр. кабель ВВГ 3×2.5, 100 м)", text: $note)
                    suggestField("Приміщення", text: $room, options: suggestions(\.room))
                    suggestField("Магазин / майстер", text: $vendor, options: suggestions(\.vendor))
                }

                SwiftUI.Section {
                    conversion
                    Toggle("Свій курс", isOn: $manual)
                    if manual {
                        HStack {
                            Text("1 $ =")
                            TextField("₴", value: $manualUSD, format: .number)
                            Text("1 € =")
                            TextField("₴", value: $manualEUR, format: .number)
                        }
                    }
                } header: {
                    Text("Курс")
                } footer: {
                    rateFooter
                }

                if editing != nil {
                    SwiftUI.Section {
                        Button("Видалити витрату", role: .destructive) { confirmDelete = true }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle(editing == nil ? "Нова витрата" : "Редагувати")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") { save() }.disabled(!canSave)
                }
            }
            .confirmationDialog("Видалити цю витрату?", isPresented: $confirmDelete) {
                Button("Видалити", role: .destructive) {
                    if let e = editing { store.delete(e) }
                    dismiss()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 620)
        #endif
        .onAppear(perform: fill)
        .task(id: day) { await loadRate() }
    }

    // MARK: pieces

    private var conversion: some View {
        HStack(spacing: 16) {
            if let r = effectiveRate {
                let c = Store.convert(amount ?? 0, currency, usd: r.usd, eur: r.eur)
                ForEach(Cur.allCases) { k in
                    let v = k == .UAH ? c.uah : (k == .USD ? c.usd : c.eur)
                    Text(Money.format(v, k, decimals: 2))
                        .fontWeight(.semibold).monospacedDigit()
                        .foregroundStyle(k == currency ? Color.secondary : Color.primary)
                }
            } else if loadingRate {
                ProgressView().controlSize(.small)
                Text("Завантажую курс НБУ…").foregroundStyle(.secondary)
            } else {
                Text("Немає курсу — увімкніть «Свій курс»").foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private var rateFooter: some View {
        if manual {
            Text("Курс збережеться для цієї дати й буде використаний для інших витрат того ж дня.")
        } else if let r = rate {
            if r.date == day {
                Text("Курс НБУ на \(Day.pretty(r.date)): 1 $ = \(String(format: "%.4f", r.usd)) ₴, 1 € = \(String(format: "%.4f", r.eur)) ₴")
            } else {
                Text("Курсу НБУ на \(Day.pretty(day)) ще немає (немає інтернету або НБУ ще не встановив). Поки що використано курс на \(Day.pretty(r.date)) — витрату буде перераховано автоматично, щойно курс з’явиться.")
            }
        }
    }

    private func suggestions(_ kp: KeyPath<Expense, String>) -> [String] {
        Array(Set(store.expenses.map { $0[keyPath: kp] }.filter { !$0.isEmpty })).sorted()
    }

    private func suggestField(_ title: String, text: Binding<String>, options: [String]) -> some View {
        HStack {
            TextField(title, text: text)
            if !options.isEmpty {
                Menu {
                    ForEach(options, id: \.self) { o in Button(o) { text.wrappedValue = o } }
                } label: { Image(systemName: "chevron.down.circle") }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .fixedSize()
            }
        }
    }

    private var canSave: Bool {
        guard let a = amount, a > 0, effectiveRate != nil else { return false }
        if categoryId == Self.newCatTag { return !newCategory.trimmingCharacters(in: .whitespaces).isEmpty }
        return !categoryId.isEmpty
    }

    // MARK: actions

    private func fill() {
        if let e = editing {
            amount = e.amount; currency = e.currency; date = Day.date(e.date)
            categoryId = e.category; note = e.note; room = e.room; vendor = e.vendor; status = e.status
            manual = e.manualRate
            if e.manualRate { manualUSD = e.rateUSD; manualEUR = e.rateEUR }
            rate = Rate(date: e.rateDate, usd: e.rateUSD, eur: e.rateEUR, src: "nbu")
        } else {
            currency = lastCur
            categoryId = store.categories.contains { $0.id == lastCat } ? lastCat : (store.categories.first?.id ?? Self.newCatTag)
        }
    }

    private func loadRate() async {
        // 1) already stored for this exact day → use it; 2) otherwise download from NBU and store; 3) fall back.
        if let r = store.rate(exact: day) { rate = r; prefillManual(r); return }
        loadingRate = true
        let fetched = await store.ensureRate(day)
        loadingRate = false
        rate = fetched ?? store.rate(onOrBefore: day)
        if let r = rate { prefillManual(r) }
    }

    private func prefillManual(_ r: Rate) {
        if manualUSD == nil { manualUSD = r.usd }
        if manualEUR == nil { manualEUR = r.eur }
    }

    private func save() {
        guard let a = amount, let r = effectiveRate else { return }
        var cat = categoryId
        if cat == Self.newCatTag { cat = store.addCategory(newCategory) ?? "" }
        guard !cat.isEmpty else { return }

        var isManual = manual
        var rateDay = rate?.date ?? day
        if manual {
            rateDay = day
            let existing = store.rate(exact: day)
            if existing == nil || existing?.src == "manual" {
                if existing?.usd != r.usd || existing?.eur != r.eur {
                    store.setRate(Rate(date: day, usd: r.usd, eur: r.eur, src: "manual"))
                }
                isManual = false   // stored as the day's rate; NBU will replace it when downloaded
            } else if existing?.usd == r.usd && existing?.eur == r.eur {
                isManual = false
            }
        }

        let c = Store.convert(a, currency, usd: r.usd, eur: r.eur)
        var e = editing ?? Expense(id: "e" + UUID().uuidString.prefix(10).lowercased(), date: day, amount: a, currency: currency,
                                   uah: 0, usd: 0, eur: 0, rateUSD: 0, rateEUR: 0, rateDate: day, category: cat)
        e.date = day; e.amount = a; e.currency = currency
        e.uah = c.uah; e.usd = c.usd; e.eur = c.eur
        e.rateUSD = r.usd; e.rateEUR = r.eur; e.rateDate = rateDay; e.manualRate = isManual
        e.category = cat
        e.note = note.trimmingCharacters(in: .whitespaces)
        e.room = room.trimmingCharacters(in: .whitespaces)
        e.vendor = vendor.trimmingCharacters(in: .whitespaces)
        e.status = status
        store.upsert(e)
        lastCur = currency
        lastCat = cat
        dismiss()
    }
}
