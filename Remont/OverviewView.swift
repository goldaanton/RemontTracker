import SwiftUI
import Charts

struct OverviewView: View {
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui
    @AppStorage("displayCur") private var cur: Cur = .UAH

    var body: some View {
        let a = Analytics(store: store, cur: cur)
        ScrollView {
            VStack(spacing: 16) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: 16) {
                        hero(a).frame(minWidth: 420)
                        kpis(a).frame(width: 360)
                    }
                    VStack(spacing: 16) { hero(a); kpis(a) }
                }
                if store.expenses.isEmpty {
                    Card(title: "З чого почати") {
                        Text("Додайте першу витрату кнопкою «+». Суму можна вводити в гривнях, доларах чи євро — застосунок сам візьме курс НБУ на дату покупки й порахує інші валюти.")
                            .foregroundStyle(.secondary)
                        Button("Додати витрату") { ui.sheet = .new }
                            .buttonStyle(.borderedProminent)
                    }
                } else {
                    adaptive {
                        Card(title: "По місяцях") { monthlyChart(a) }
                        Card(title: "Накопичено і бюджет") { cumulativeChart(a) }
                    }
                    adaptive {
                        Card(title: "Категорії") { categoryRows(a) }
                        VStack(spacing: 16) {
                            Card(title: "Корисне") { insights(a) }
                            Card(title: "Найбільші витрати") { topRows(a) }
                            Card(title: "Приміщення") { roomRows(a) }
                        }
                    }
                }
            }
            .padding()
            .frame(maxWidth: 1240)
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private func adaptive<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 16) { content() }.frame(minWidth: 820)
            VStack(spacing: 16) { content() }
        }
    }

    // MARK: hero

    private func hero(_ a: Analytics) -> some View {
        Card {
            Text("Витрачено на ремонт").font(.subheadline).foregroundStyle(.secondary)
            Text(Money.format(a.totalPaid, cur, decimals: 0))
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.5).lineLimit(1)
                .contentTransition(.numericText())
            if a.budget > 0 {
                Meter(fraction: a.totalPaid / a.budget,
                      color: a.totalPaid > a.budget ? .red : .brand,
                      extra: a.totalPlanned / a.budget, height: 16)
                let left = a.budget - a.totalPaid - a.totalPlanned
                Text("Бюджет \(Money.format(a.budget, cur, decimals: 0)) · витрачено \(Int((a.totalPaid / a.budget * 100).rounded()))%"
                     + (a.totalPlanned > 0 ? " · заплановано ще \(Money.format(a.totalPlanned, cur, decimals: 0))" : ""))
                    .font(.footnote).foregroundStyle(.secondary)
                Text((left >= 0 ? "Залишок " : "Перевищення ") + Money.format(abs(left), cur, decimals: 0))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(left >= 0 ? Color.green : Color.red)
            } else {
                Text("Бюджет не задано — вкажіть його в налаштуваннях.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func kpis(_ a: Analytics) -> some View {
        let items: [(String, String)] = [
            ("Цього місяця", Money.format(a.thisMonth, cur, decimals: 0)),
            ("Середньо на місяць", Money.format(a.avgPerMonth, cur, decimals: 0)),
            ("Заплановано", Money.format(a.totalPlanned, cur, decimals: 0)),
            ("Покупок", "\(a.paid.count)")
        ]
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(items, id: \.0) { item in
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.0).font(.caption).foregroundStyle(.secondary)
                    Text(item.1).font(.title3.weight(.semibold)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    // MARK: charts

    private func monthlyChart(_ a: Analytics) -> some View {
        let cats = Array(Dictionary(grouping: a.monthly, by: \.category.id).values.compactMap(\.first?.category))
            .sorted { $0.order < $1.order }
        return Chart(a.monthly) { s in
            BarMark(x: .value("Місяць", Day.monthLabel(s.month)),
                    y: .value("Сума", s.value))
                .foregroundStyle(by: .value("Категорія", s.category.name))
        }
        .chartXScale(domain: a.months.map { Day.monthLabel($0) })
        .chartForegroundStyleScale(domain: cats.map(\.name), range: cats.map(\.color))
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Money.short(d, cur)) } }
            }
        }
        .chartLegend(position: .bottom, alignment: .leading)
        .frame(height: 260)
    }

    private func cumulativeChart(_ a: Analytics) -> some View {
        Chart {
            ForEach(a.cumulative) { p in
                AreaMark(x: .value("Дата", p.date), y: .value("Сума", p.value))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(Color.brand.opacity(0.12))
                LineMark(x: .value("Дата", p.date), y: .value("Сума", p.value))
                    .interpolationMethod(.stepEnd)
                    .foregroundStyle(Color.brand)
                    .lineStyle(StrokeStyle(lineWidth: 2.5))
            }
            if a.totalPlanned > 0, let last = a.cumulative.last {
                RuleMark(x: .value("Дата", last.date),
                         yStart: .value("Від", last.value),
                         yEnd: .value("До", last.value + a.totalPlanned))
                    .foregroundStyle(Color.tape)
                    .lineStyle(StrokeStyle(lineWidth: 6, lineCap: .round))
            }
            if a.budget > 0 {
                RuleMark(y: .value("Бюджет", a.budget))
                    .foregroundStyle(.red)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 4]))
                    .annotation(position: .top, alignment: .trailing) {
                        Text("бюджет \(Money.short(a.budget, cur))").font(.caption2).foregroundStyle(.red)
                    }
            }
        }
        .chartYAxis {
            AxisMarks { v in
                AxisGridLine()
                AxisValueLabel { if let d = v.as(Double.self) { Text(Money.short(d, cur)) } }
            }
        }
        .frame(height: 260)
    }

    // MARK: lists

    private func categoryRows(_ a: Analytics) -> some View {
        let maxV = max(1, a.byCategory.map { max($0.paid + $0.planned, $0.budget) }.max() ?? 1)
        return VStack(spacing: 14) {
            ForEach(a.byCategory) { t in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Circle().fill(t.category.color).frame(width: 10, height: 10)
                        Text(t.category.name)
                        if t.planned > 0 {
                            Text("+\(Money.short(t.planned, cur)) план")
                                .font(.caption2).padding(.horizontal, 6).padding(.vertical, 2)
                                .background(Color.tape.opacity(0.35), in: Capsule())
                        }
                        Spacer()
                        Text(Money.format(t.paid, cur, decimals: 0)).monospacedDigit()
                        Text(a.totalPaid > 0 ? "\(Int((t.paid / a.totalPaid * 100).rounded()))%" : "0%")
                            .font(.caption).foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
                    }
                    Meter(fraction: t.paid / maxV, color: t.category.color,
                          marker: t.budget > 0 ? t.budget / maxV : nil)
                    if t.budget > 0 {
                        Text("Бюджет \(Money.format(t.budget, cur, decimals: 0))")
                            .font(.caption)
                            .foregroundStyle(t.paid > t.budget ? Color.red : Color.secondary)
                    }
                }
            }
        }
    }

    private func insights(_ a: Analytics) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(a.warnings, id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red)
            }
            ForEach(a.insights, id: \.self) { t in
                Label(t, systemImage: "lightbulb").labelStyle(InsightLabelStyle())
            }
        }
        .font(.callout)
    }

    private func topRows(_ a: Analytics) -> some View {
        VStack(spacing: 10) {
            ForEach(a.top) { e in
                Button { ui.sheet = .edit(e) } label: {
                    HStack {
                        Circle().fill(store.category(e.category).color).frame(width: 10, height: 10)
                        Text(e.note.isEmpty ? store.category(e.category).name : e.note).lineLimit(1)
                        Text(Day.pretty(e.date)).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(Money.format(e.value(in: cur), cur, decimals: 0)).monospacedDigit()
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func roomRows(_ a: Analytics) -> some View {
        let maxV = max(1, a.rooms.first?.value ?? 1)
        return VStack(spacing: 12) {
            if a.rooms.count <= 1 && a.rooms.first?.name == "Не вказано" {
                Text("Вказуйте приміщення у витратах — тут з’явиться розподіл.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                ForEach(a.rooms, id: \.name) { r in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(r.name)
                            Spacer()
                            Text(Money.format(r.value, cur, decimals: 0)).monospacedDigit()
                        }
                        Meter(fraction: r.value / maxV, color: .brand)
                    }
                }
            }
        }
    }
}

struct InsightLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            configuration.icon.foregroundStyle(Color.tape)
            configuration.title
        }
    }
}
