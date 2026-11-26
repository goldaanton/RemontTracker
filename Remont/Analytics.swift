import Foundation

struct CategoryTotal: Identifiable {
    let category: Category
    let paid: Double
    let planned: Double
    let budget: Double
    var id: String { category.id }
}

struct MonthSlice: Identifiable {
    let month: String       // yyyy-MM
    let category: Category
    let value: Double
    var id: String { month + category.id }
}

struct CumPoint: Identifiable {
    let date: Date
    let value: Double
    var id: Date { date }
}

/// All figures for the overview screen, in one display currency.
struct Analytics {
    let cur: Cur
    let paid: [Expense]
    let planned: [Expense]
    let totalPaid: Double
    let totalPlanned: Double
    let budget: Double
    let thisMonth: Double
    let avgPerMonth: Double
    let last30: Double
    let byCategory: [CategoryTotal]
    let months: [String]
    let monthly: [MonthSlice]
    let cumulative: [CumPoint]
    let top: [Expense]
    let rooms: [(name: String, value: Double)]
    let insights: [String]
    let warnings: [String]

    @MainActor
    init(store: Store, cur: Cur) {
        self.cur = cur
        let all = store.expenses
        paid = all.filter(\.isPaid)
        planned = all.filter { !$0.isPaid }
        totalPaid = paid.reduce(0) { $0 + $1.value(in: cur) }
        totalPlanned = planned.reduce(0) { $0 + $1.value(in: cur) }
        budget = store.convertBudget(store.settings.budget, to: cur)

        let monthKey: (String) -> String = { String($0.prefix(7)) }
        let nowMonth = monthKey(Day.today)
        thisMonth = paid.filter { monthKey($0.date) == nowMonth }.reduce(0) { $0 + $1.value(in: cur) }
        let paidMonths = Set(paid.map { monthKey($0.date) })
        avgPerMonth = paidMonths.isEmpty ? 0 : totalPaid / Double(paidMonths.count)
        let since = Day.string(Date.now.addingTimeInterval(-30 * 86400))
        last30 = paid.filter { $0.date >= since }.reduce(0) { $0 + $1.value(in: cur) }

        var paidBy: [String: Double] = [:], planBy: [String: Double] = [:]
        for e in paid { paidBy[e.category, default: 0] += e.value(in: cur) }
        for e in planned { planBy[e.category, default: 0] += e.value(in: cur) }
        let ids = Set(store.categories.map(\.id)).union(paidBy.keys).union(planBy.keys)
        byCategory = ids.map { id in
            let c = store.category(id)
            return CategoryTotal(category: c, paid: paidBy[id] ?? 0, planned: planBy[id] ?? 0,
                                 budget: store.convertBudget(c.budget, to: cur))
        }
        .filter { $0.paid > 0 || $0.planned > 0 || $0.budget > 0 }
        .sorted { $0.paid > $1.paid }

        // months from the first expense to now (max 18)
        var ms: [String] = []
        if let first = all.map(\.date).min() {
            let cal = Calendar(identifier: .gregorian)
            var d = cal.date(from: cal.dateComponents([.year, .month], from: Day.date(first))) ?? .now
            let lastDay = max(all.map(\.date).max() ?? Day.today, Day.today)
            let end = Day.date(lastDay)
            while d <= end {
                ms.append(String(Day.string(d).prefix(7)))
                d = cal.date(byAdding: .month, value: 1, to: d) ?? end.addingTimeInterval(1)
            }
        }
        months = Array(ms.suffix(18))
        var slices: [MonthSlice] = []
        for m in months {
            var byCat: [String: Double] = [:]
            for e in paid where monthKey(e.date) == m { byCat[e.category, default: 0] += e.value(in: cur) }
            for (cid, v) in byCat { slices.append(MonthSlice(month: m, category: store.category(cid), value: v)) }
        }
        monthly = slices.sorted { $0.category.order < $1.category.order }

        var acc = 0.0
        var pts: [CumPoint] = []
        for e in paid.sorted(by: { $0.date < $1.date }) {
            acc += e.value(in: cur)
            let d = Day.date(e.date)
            if let last = pts.last, last.date == d { pts[pts.count - 1] = CumPoint(date: d, value: acc) }
            else { pts.append(CumPoint(date: d, value: acc)) }
        }
        if let last = pts.last, last.date < Day.date(Day.today) { pts.append(CumPoint(date: Day.date(Day.today), value: acc)) }
        cumulative = pts

        top = Array(paid.sorted { $0.value(in: cur) > $1.value(in: cur) }.prefix(5))

        var roomTotals: [String: Double] = [:]
        for e in paid {
            let r = e.room.trimmingCharacters(in: .whitespaces)
            roomTotals[r.isEmpty ? "Не вказано" : r, default: 0] += e.value(in: cur)
        }
        rooms = roomTotals.sorted { $0.value > $1.value }.map { (name: $0.key, value: $0.value) }

        // insights
        var ins: [String] = [], warn: [String] = []
        if !paid.isEmpty {
            if let r = store.currentRate {
                let uahTotal = paid.reduce(0) { $0 + $1.uah }
                let usdHist = paid.reduce(0) { $0 + $1.usd }
                let usdNow = uahTotal / r.usd
                let diff = usdNow - usdHist
                ins.append("У доларах за курсом на день оплати ви витратили \(Money.format(usdHist, .USD, decimals: 0)); за сьогоднішнім курсом це \(Money.format(usdNow, .USD, decimals: 0)) (\(diff >= 0 ? "+" : "−")\(Money.format(abs(diff), .USD, decimals: 0)) курсової різниці).")
            }
            var mix: [Cur: Double] = [:]
            for e in paid { mix[e.currency, default: 0] += e.uah }
            let mt = max(1, mix.values.reduce(0, +))
            func pct(_ c: Cur) -> Int { Int(((mix[c] ?? 0) / mt * 100).rounded()) }
            ins.append("Оплачено в гривнях \(pct(.UAH))%, у доларах \(pct(.USD))%, у євро \(pct(.EUR))%.")
            if last30 > 0 { ins.append("За останні 30 днів: \(Money.format(last30, cur, decimals: 0)).") }
            if budget > 0, totalPaid < budget, let first = paid.map(\.date).min() {
                let days = max(1, Date.now.timeIntervalSince(Day.date(first)) / 86400)
                let perDay = totalPaid / days
                if perDay > 0 {
                    let end = Date.now.addingTimeInterval((budget - totalPaid) / perDay * 86400)
                    let f = DateFormatter(); f.locale = Locale(identifier: "uk_UA"); f.dateFormat = "d MMMM yyyy"
                    ins.append("При поточному темпі (\(Money.format(perDay * 30, cur, decimals: 0)) на місяць) бюджет закінчиться приблизно \(f.string(from: end)).")
                }
            }
            if budget > 0, totalPaid + totalPlanned > budget {
                warn.append("З урахуванням запланованого бюджет буде перевищено на \(Money.format(totalPaid + totalPlanned - budget, cur, decimals: 0)).")
            }
            for t in byCategory where t.budget > 0 && t.paid > t.budget {
                warn.append("«\(t.category.name)» перевищила свій бюджет на \(Money.format(t.paid - t.budget, cur, decimals: 0)).")
            }
            if let topCat = byCategory.first, topCat.paid > 0, totalPaid > 0 {
                ins.append("Найбільша стаття — «\(topCat.category.name)»: \(Int((topCat.paid / totalPaid * 100).rounded()))% усіх витрат.")
            }
        }
        insights = ins
        warnings = warn
    }
}
