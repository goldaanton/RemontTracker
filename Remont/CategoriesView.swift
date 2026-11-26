import SwiftUI

struct CategoriesView: View {
    @Environment(Store.self) private var store
    @AppStorage("displayCur") private var cur: Cur = .UAH
    @State private var newName = ""
    @State private var editing: Category?
    @State private var message: String?

    var body: some View {
        let paid = Dictionary(grouping: store.expenses.filter(\.isPaid), by: \.category)
            .mapValues { $0.reduce(0) { $0 + $1.value(in: cur) } }
        let counts = Dictionary(grouping: store.expenses, by: \.category).mapValues(\.count)

        List {
            SwiftUI.Section {
                HStack {
                    TextField("Нова категорія, напр. «Плитка»", text: $newName)
                        .onSubmit(add)
                    Button("Додати", action: add)
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            SwiftUI.Section {
                ForEach(store.categories) { c in
                    Button { editing = c } label: {
                        HStack(spacing: 12) {
                            Circle().fill(c.color).frame(width: 14, height: 14)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.name)
                                Text("\(counts[c.id] ?? 0) записів" + (c.budget > 0 ? " · бюджет \(Money.format(c.budget, store.settings.budgetCur, decimals: 0))" : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(Money.format(paid[c.id] ?? 0, cur, decimals: 0)).monospacedDigit()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                .onMove { store.moveCategories(from: $0, to: $1) }
            } footer: {
                Text("Порядок можна змінити перетягуванням. Натисніть на категорію, щоб змінити назву, колір чи бюджет.")
            }
        }
        .sheet(item: $editing) { c in
            CategoryEditor(category: c, expenseCount: counts[c.id] ?? 0)
                .environment(store)
        }
    }

    private func add() {
        if store.addCategory(newName) != nil { newName = "" }
    }
}

struct CategoryEditor: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var category: Category
    let expenseCount: Int
    @State private var color: Color = .gray
    @State private var budget: Double?
    @State private var moveTo = ""
    @State private var confirmDelete = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Назва", text: $category.name)
                ColorPicker("Колір", selection: $color, supportsOpacity: false)
                TextField("Бюджет категорії, \(store.settings.budgetCur.symbol)", value: $budget, format: .number)
                SwiftUI.Section {
                    if expenseCount > 0 {
                        Picker("Перенести \(expenseCount) записів у", selection: $moveTo) {
                            Text("—").tag("")
                            ForEach(store.categories.filter { $0.id != category.id }) { c in Text(c.name).tag(c.id) }
                        }
                    }
                    Button("Видалити категорію", role: .destructive) { confirmDelete = true }
                        .disabled(expenseCount > 0 && moveTo.isEmpty)
                } footer: {
                    if expenseCount > 0 { Text("Щоб видалити категорію з записами, спершу виберіть, куди їх перенести.") }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Категорія")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Скасувати") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Зберегти") {
                        category.colorHex = color.hexString
                        category.budget = budget ?? 0
                        category.name = category.name.trimmingCharacters(in: .whitespaces)
                        if !category.name.isEmpty { store.update(category) }
                        dismiss()
                    }
                }
            }
            .confirmationDialog("Видалити «\(category.name)»?", isPresented: $confirmDelete) {
                Button("Видалити", role: .destructive) {
                    if !moveTo.isEmpty {
                        for var e in store.expenses where e.category == category.id {
                            e.category = moveTo
                            store.upsert(e)
                        }
                    }
                    store.delete(category)
                    dismiss()
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
        .onAppear {
            color = category.color
            budget = category.budget > 0 ? category.budget : nil
        }
    }
}
