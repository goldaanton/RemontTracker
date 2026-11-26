import SwiftUI
import Observation

enum ExpenseSheet: Identifiable {
    case new
    case edit(Expense)
    var id: String {
        switch self {
        case .new: return "new"
        case .edit(let e): return e.id
        }
    }
}

@MainActor
@Observable
final class UIState {
    var sheet: ExpenseSheet?
}

@main
struct RemontApp: App {
    @State private var store = Store()
    @State private var ui = UIState()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environment(ui)
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 800)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Нова витрата") { ui.sheet = .new }
                    .keyboardShortcut("n")
            }
            CommandGroup(after: .newItem) {
                Button("Оновити курси НБУ") { Task { await store.fixPendingRates() } }
                    .keyboardShortcut("r")
            }
        }
        #endif
    }
}
