import SwiftUI

struct ExpensesView: View {
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui
    @AppStorage("displayCur") private var cur: Cur = .UAH
    @State private var query = ""
    @State private var catFilter: String = ""
    @State private var statusFilter: ExpenseStatus?
    @State private var monthFilter: String = ""

    private var filtered: [Expense] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return store.expenses.filter { e in
            (catFilter.isEmpty || e.category == catFilter)
            && (statusFilter == nil || e.status == statusFilter)
            && (monthFilter.isEmpty || e.date.hasPrefix(monthFilter))
            && (q.isEmpty || [e.note, e.vendor, e.room, store.category(e.category).name]
                    .joined(separator: " ").lowercased().contains(q))
        }
        .sorted { $0.date == $1.date ? $0.createdAt > $1.createdAt : $0.date > $1.date }
    }

    var body: some View {
        let rows = filtered
        let days = Dictionary(grouping: rows, by: \.date).keys.sorted(by: >)
        let months = Array(Set(store.expenses.map { String($0.date.prefix(7)) })).sorted(by: >)
        let paidSum = rows.filter(\.isPaid).reduce(0) { $0 + $1.value(in: cur) }

        List {
            if rows.isEmpty {
                ContentUnavailableView(store.expenses.isEmpty ? "Поки що порожньо" : "Нічого не знайдено",
                                       systemImage: "tray",
                                       description: Text(store.expenses.isEmpty ? "Натисніть «+», щоб додати першу витрату." : "Змініть пошук або фільтри."))
            } else {
                Text("\(rows.count) записів · оплачено \(Money.format(paidSum, cur, decimals: 0))")
                    .font(.footnote).foregroundStyle(.secondary)
                    .listRowSeparator(.hidden)
            }
            ForEach(days, id: \.self) { day in
                let items = rows.filter { $0.date == day }
                let dayTotal = items.filter(\.isPaid).reduce(0) { $0 + $1.value(in: cur) }
                Section {
                    ForEach(items) { e in
                        Button { ui.sheet = .edit(e) } label: { ExpenseRow(expense: e, cur: cur) }
                            .buttonStyle(.plain)
                            .swipeActions {
                                Button(role: .destructive) { store.delete(e) } label: { Label("Видалити", systemImage: "trash") }
                            }
                            .contextMenu {
                                Button("Редагувати") { ui.sheet = .edit(e) }
                                Button("Дублювати") {
                                    var copy = e
                                    copy.id = "e" + UUID().uuidString.prefix(10).lowercased()
                                    copy.createdAt = .now
                                    store.upsert(copy)
                                }
                                Button("Видалити", role: .destructive) { store.delete(e) }
                            }
                    }
                } header: {
                    HStack {
                        Text(Day.pretty(day))
                        Spacer()
                        if dayTotal > 0 { Text(Money.format(dayTotal, cur, decimals: 0)).monospacedDigit() }
                    }
                }
            }
        }
        .searchable(text: $query, prompt: "Опис, магазин, приміщення")
        .toolbar {
            ToolbarItem(placement: .automatic) {
                Menu {
                    Picker("Категорія", selection: $catFilter) {
                        Text("Усі категорії").tag("")
                        ForEach(store.categories) { c in Text(c.name).tag(c.id) }
                    }
                    Picker("Статус", selection: $statusFilter) {
                        Text("Усі").tag(ExpenseStatus?.none)
                        ForEach(ExpenseStatus.allCases) { s in Text(s.title).tag(ExpenseStatus?.some(s)) }
                    }
                    Picker("Місяць", selection: $monthFilter) {
                        Text("Увесь час").tag("")
                        ForEach(months, id: \.self) { m in Text(Day.monthLabel(m, full: true)).tag(m) }
                    }
                    if !catFilter.isEmpty || statusFilter != nil || !monthFilter.isEmpty {
                        Button("Скинути фільтри") { catFilter = ""; statusFilter = nil; monthFilter = "" }
                    }
                } label: {
                    Label("Фільтри", systemImage: (catFilter.isEmpty && statusFilter == nil && monthFilter.isEmpty)
                          ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
        }
    }
}

struct ExpenseRow: View {
    @Environment(Store.self) private var store
    let expense: Expense
    let cur: Cur

    var body: some View {
        let cat = store.category(expense.category)
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 3).fill(cat.color).frame(width: 12, height: 12)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(expense.note.isEmpty ? cat.name : expense.note).lineLimit(1)
                    if expense.status == .planned {
                        Text("план").font(.caption2).padding(.horizontal, 6).padding(.vertical, 1)
                            .background(Color.tape.opacity(0.35), in: Capsule())
                    }
                    if !expense.hasExactRate && !expense.manualRate {
                        Image(systemName: "clock.arrow.circlepath").font(.caption).foregroundStyle(.secondary)
                            .help("Курс на цю дату ще не завантажено — витрату буде перераховано автоматично")
                    }
                }
                Text([cat.name, expense.room, expense.vendor].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(Money.format(expense.value(in: cur), cur)).fontWeight(.semibold).monospacedDigit()
                if expense.currency != cur {
                    Text(Money.format(expense.amount, expense.currency)).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
        }
        .padding(.vertical, 4)
        .contentShape(Rectangle())
    }
}
