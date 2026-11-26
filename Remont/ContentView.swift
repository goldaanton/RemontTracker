import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case overview, expenses, categories, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .overview: return "Огляд"
        case .expenses: return "Витрати"
        case .categories: return "Категорії"
        case .settings: return "Налаштування"
        }
    }
    var icon: String {
        switch self {
        case .overview: return "chart.bar.xaxis"
        case .expenses: return "list.bullet.rectangle"
        case .categories: return "square.grid.2x2"
        case .settings: return "gearshape"
        }
    }
}

struct ContentView: View {
    @Environment(Store.self) private var store
    @Environment(UIState.self) private var ui
    @Environment(\.scenePhase) private var phase
    @AppStorage("displayCur") private var cur: Cur = .UAH
    @State private var section: AppSection? = .overview

    var body: some View {
        @Bindable var ui = ui
        Group {
            #if os(macOS)
            NavigationSplitView {
                List(selection: $section) {
                    ForEach(AppSection.allCases) { s in
                        NavigationLink(value: s) { Label(s.title, systemImage: s.icon) }
                    }
                }
                .navigationSplitViewColumnWidth(min: 180, ideal: 200)
            } detail: {
                NavigationStack { page(section ?? .overview) }
            }
            #else
            TabView(selection: Binding(get: { section ?? .overview }, set: { section = $0 })) {
                ForEach(AppSection.allCases) { s in
                    NavigationStack { page(s) }
                        .tabItem { Label(s.title, systemImage: s.icon) }
                        .tag(s)
                }
            }
            #endif
        }
        .tint(.brand)
        .sheet(item: $ui.sheet) { sheet in
            ExpenseForm(sheet: sheet)
                .environment(store)
        }
        .overlay(alignment: .bottom) { undoBanner }
        .task { await store.fixPendingRates() }
        .onChange(of: phase) { _, p in
            if p == .active {
                store.reload()
                Task { await store.fixPendingRates() }
            }
        }
    }

    @ViewBuilder
    private func page(_ s: AppSection) -> some View {
        Group {
            switch s {
            case .overview: OverviewView()
            case .expenses: ExpensesView()
            case .categories: CategoriesView()
            case .settings: SettingsView()
            }
        }
        .navigationTitle(s == .overview ? store.settings.title : s.title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { ui.sheet = .new } label: { Label("Нова витрата", systemImage: "plus") }
            }
            if s != .settings {
                ToolbarItem(placement: currencyPlacement) {
                    Picker("Валюта", selection: $cur) {
                        ForEach(Cur.allCases) { c in Text(c.symbol).tag(c) }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 130)
                }
            }
        }
    }

    private var currencyPlacement: ToolbarItemPlacement {
        #if os(macOS)
        return .automatic
        #else
        return .topBarLeading
        #endif
    }

    @ViewBuilder
    private var undoBanner: some View {
        if let e = store.lastDeleted {
            HStack(spacing: 14) {
                Text("Витрату видалено")
                Button("Повернути") { store.restore(e) }
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.tape)
            }
            .padding(.horizontal, 18).padding(.vertical, 12)
            .background(.black.opacity(0.85), in: Capsule())
            .foregroundStyle(.white)
            .padding(.bottom, 70)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: e.id) {
                try? await Task.sleep(for: .seconds(6))
                if store.lastDeleted?.id == e.id { store.lastDeleted = nil }
            }
        }
    }
}

/// A rounded panel used across screens.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let title { Text(title).font(.headline) }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 14))
    }
}

struct Meter: View {
    var fraction: Double
    var color: Color
    var extra: Double = 0          // planned part, striped colour
    var marker: Double? = nil      // budget marker 0...1
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(color.opacity(0.15))
                if extra > 0 {
                    Capsule().fill(Color.tape).frame(width: g.size.width * min(1, fraction + extra))
                }
                Capsule().fill(color).frame(width: g.size.width * min(1, fraction))
                if let marker {
                    Rectangle().fill(.primary.opacity(0.6)).frame(width: 2, height: height + 6)
                        .offset(x: g.size.width * min(1, marker) - 1)
                }
            }
        }
        .frame(height: height)
    }
}
