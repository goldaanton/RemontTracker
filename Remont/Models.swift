import Foundation
import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum Cur: String, Codable, CaseIterable, Identifiable {
    case UAH, USD, EUR
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .UAH: return "₴"
        case .USD: return "$"
        case .EUR: return "€"
        }
    }
}

enum ExpenseStatus: String, Codable, CaseIterable, Identifiable {
    case paid, planned
    var id: String { rawValue }
    var title: String { self == .paid ? "Оплачено" : "Заплановано" }
}

struct Category: Codable, Identifiable, Hashable {
    var id: String
    var name: String
    var colorHex: String
    var budget: Double = 0
    var order: Int = 0
    var updatedAt: Date = .now

    var color: Color { Color(hex: colorHex) }
}

struct Expense: Codable, Identifiable, Hashable {
    var id: String
    var date: String              // yyyy-MM-dd
    var amount: Double
    var currency: Cur
    var uah: Double
    var usd: Double
    var eur: Double
    var rateUSD: Double
    var rateEUR: Double
    var rateDate: String
    var manualRate: Bool = false
    var category: String
    var note: String = ""
    var room: String = ""
    var vendor: String = ""
    var status: ExpenseStatus = .paid
    var createdAt: Date = .now
    var updatedAt: Date = .now

    func value(in c: Cur) -> Double {
        switch c {
        case .UAH: return uah
        case .USD: return usd
        case .EUR: return eur
        }
    }

    var isPaid: Bool { status == .paid }
    var hasExactRate: Bool { rateDate == date }
}

struct Rate: Codable, Hashable {
    var date: String
    var usd: Double
    var eur: Double
    var src: String               // "nbu" | "manual"
    var updatedAt: Date = .now

    func uah(per c: Cur) -> Double {
        switch c {
        case .UAH: return 1
        case .USD: return usd
        case .EUR: return eur
        }
    }
}

struct ProjectSettings: Codable, Hashable {
    var title: String = "Ремонт"
    var budget: Double = 0
    var budgetCur: Cur = .UAH
    var updatedAt: Date = .distantPast
}

struct DataFile: Codable {
    var version: Int = 1
    var settings = ProjectSettings()
    var categories: [Category] = []
    var expenses: [Expense] = []
    var rates: [Rate] = []
    var deleted: [String: Date] = [:]   // tombstones: id -> deletedAt

    /// Merges two copies record by record: the newer `updatedAt` wins, deletions win over older edits.
    static func merge(_ a: DataFile, _ b: DataFile) -> DataFile {
        var out = DataFile()
        out.deleted = a.deleted.merging(b.deleted) { max($0, $1) }
        out.settings = a.settings.updatedAt >= b.settings.updatedAt ? a.settings : b.settings

        func pick<T>(_ x: [T], _ y: [T], id: (T) -> String, ts: (T) -> Date) -> [T] {
            var dict: [String: T] = [:]
            for item in x + y {
                let k = id(item)
                if let cur = dict[k], ts(cur) >= ts(item) { continue }
                dict[k] = item
            }
            return dict.values.filter { item in
                guard let del = out.deleted[id(item)] else { return true }
                return ts(item) > del
            }
        }
        out.categories = pick(a.categories, b.categories, id: \.id, ts: \.updatedAt).sorted { $0.order < $1.order }
        out.expenses = pick(a.expenses, b.expenses, id: \.id, ts: \.updatedAt)
        out.rates = pick(a.rates, b.rates, id: { "rate-" + $0.date }, ts: \.updatedAt).sorted { $0.date < $1.date }
        return out
    }
}

// MARK: - Helpers

enum Day {
    static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    static func string(_ d: Date) -> String { fmt.string(from: d) }
    static func date(_ s: String) -> Date { fmt.date(from: s) ?? .now }
    static var today: String { string(.now) }

    static let display: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "uk_UA")
        f.dateFormat = "dd.MM.yyyy"
        return f
    }()
    static func pretty(_ s: String) -> String { display.string(from: date(s)) }

    static let monthNames = ["січ", "лют", "бер", "кві", "тра", "чер", "лип", "сер", "вер", "жов", "лис", "гру"]
    static func monthLabel(_ key: String, full: Bool = false) -> String {
        let parts = key.split(separator: "-")
        guard parts.count >= 2, let m = Int(parts[1]) else { return key }
        return monthNames[m - 1] + (full ? " \(parts[0])" : " '\(parts[0].suffix(2))")
    }
}

enum Money {
    static func format(_ v: Double, _ c: Cur, decimals: Int? = nil) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.locale = Locale(identifier: "uk_UA")
        let d = decimals ?? (abs(v) >= 1000 ? 0 : 2)
        f.maximumFractionDigits = d
        f.minimumFractionDigits = 0
        let s = f.string(from: NSNumber(value: v)) ?? String(format: "%.2f", v)
        return c == .UAH ? "\(s) ₴" : "\(c.symbol)\(s)"
    }

    static func short(_ v: Double, _ c: Cur) -> String {
        let n = abs(v)
        let s: String
        if n >= 1_000_000 { s = String(format: "%.1f млн", v / 1_000_000) }
        else if n >= 10_000 { s = String(format: "%.0f тис", v / 1000) }
        else if n >= 1000 { s = String(format: "%.1f тис", v / 1000) }
        else { s = String(format: "%.0f", v) }
        return c == .UAH ? "\(s) ₴" : "\(c.symbol)\(s)"
    }
}

let categoryPalette = ["#E0A100", "#C2410C", "#2563EB", "#0891B2", "#7C3AED", "#78716C", "#16A34A",
                       "#0B7A80", "#DB2777", "#65A30D", "#9333EA", "#EA580C", "#0D9488", "#4F46E5"]

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(.sRGB,
                  red: Double((v >> 16) & 0xFF) / 255,
                  green: Double((v >> 8) & 0xFF) / 255,
                  blue: Double(v & 0xFF) / 255,
                  opacity: 1)
    }

    var hexString: String {
        #if os(macOS)
        let c = NSColor(self).usingColorSpace(.sRGB) ?? .gray
        let r = c.redComponent, g = c.greenComponent, b = c.blueComponent
        #else
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        #endif
        return String(format: "#%02X%02X%02X",
                      Int((max(0, min(1, r)) * 255).rounded()),
                      Int((max(0, min(1, g)) * 255).rounded()),
                      Int((max(0, min(1, b)) * 255).rounded()))
    }
}

extension Color {
    static let brand = Color(red: 0.043, green: 0.365, blue: 0.388)   // #0B5D63
    static let tape = Color(red: 0.949, green: 0.761, blue: 0.188)    // #F2C230
}
