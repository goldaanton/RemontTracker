import Foundation
import SwiftUI
import Observation

/// Watches the data file for changes written by another device (iCloud Drive) or another process.
final class FileWatcher: NSObject, NSFilePresenter {
    let presentedItemURL: URL?
    let presentedItemOperationQueue = OperationQueue.main
    private let onChange: () -> Void

    init(url: URL, onChange: @escaping () -> Void) {
        self.presentedItemURL = url
        self.onChange = onChange
        super.init()
        NSFileCoordinator.addFilePresenter(self)
    }

    func stop() { NSFileCoordinator.removeFilePresenter(self) }
    func presentedItemDidChange() { onChange() }
}

@MainActor
@Observable
final class Store {
    var data = DataFile()
    private(set) var fileURL: URL
    private(set) var usesExternalFile = false
    var lastError: String?
    var lastSync: Date?
    var lastDeleted: Expense?

    @ObservationIgnored private var watcher: FileWatcher?
    @ObservationIgnored private var scopedURL: URL?
    @ObservationIgnored private var fetchingDays: Set<String> = []

    private static let bookmarkKey = "dataFileBookmark"

    static var localURL: URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return dir.appendingPathComponent("Remont.json")
    }

    init() {
        fileURL = Store.localURL
        if let bm = UserDefaults.standard.data(forKey: Store.bookmarkKey), let url = Store.resolve(bookmark: bm) {
            fileURL = url
            usesExternalFile = true
            startAccess(url)
        }
        reload()
        if data.categories.isEmpty && data.expenses.isEmpty {
            seedCategories()
            save()
        }
        watch()
    }

    // MARK: - File access

    private static func resolve(bookmark: Data) -> URL? {
        var stale = false
        #if os(macOS)
        let url = try? URL(resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil, bookmarkDataIsStale: &stale)
        #else
        let url = try? URL(resolvingBookmarkData: bookmark, options: [], relativeTo: nil, bookmarkDataIsStale: &stale)
        #endif
        return url
    }

    private static func makeBookmark(_ url: URL) throws -> Data {
        #if os(macOS)
        return try url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)
        #else
        return try url.bookmarkData(options: [.minimalBookmark], includingResourceValuesForKeys: nil, relativeTo: nil)
        #endif
    }

    private func startAccess(_ url: URL) {
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = url.startAccessingSecurityScopedResource() ? url : nil
    }

    private func watch() {
        watcher?.stop()
        watcher = FileWatcher(url: fileURL) { [weak self] in
            Task { @MainActor in self?.reload() }
        }
    }

    private func readDisk() -> DataFile? {
        var result: DataFile?
        var coordError: NSError?
        let url = fileURL
        if usesExternalFile { try? FileManager.default.startDownloadingUbiquitousItem(at: url) }
        NSFileCoordinator(filePresenter: watcher).coordinate(readingItemAt: url, options: [], error: &coordError) { u in
            guard let d = try? Data(contentsOf: u) else { return }
            let dec = JSONDecoder()
            dec.dateDecodingStrategy = .iso8601
            result = try? dec.decode(DataFile.self, from: d)
        }
        return result
    }

    private func writeDisk(_ file: DataFile) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .iso8601
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let bytes = try? enc.encode(file) else { return }
        var coordError: NSError?
        var writeError: Error?
        NSFileCoordinator(filePresenter: watcher).coordinate(writingItemAt: fileURL, options: [], error: &coordError) { u in
            do { try bytes.write(to: u, options: .atomic) } catch { writeError = error }
        }
        if let e = (coordError as Error?) ?? writeError {
            lastError = "Не вдалося зберегти: \(e.localizedDescription)"
        } else {
            lastError = nil
            lastSync = .now
        }
    }

    /// Reads the file and merges it into memory.
    func reload() {
        guard let disk = readDisk() else { return }
        data = DataFile.merge(data, disk)
        lastSync = .now
    }

    /// Merges with whatever is on disk (another device may have written) and writes back.
    func save() {
        if let disk = readDisk() { data = DataFile.merge(data, disk) }
        writeDisk(data)
    }

    /// Switch to a file the user picked (e.g. in iCloud Drive). Current data is merged into it.
    func useFile(_ url: URL) {
        let accessing = url.startAccessingSecurityScopedResource()
        do {
            let bm = try Store.makeBookmark(url)
            UserDefaults.standard.set(bm, forKey: Store.bookmarkKey)
        } catch {
            if accessing { url.stopAccessingSecurityScopedResource() }
            lastError = "Немає доступу до файлу: \(error.localizedDescription)"
            return
        }
        if accessing { scopedURL?.stopAccessingSecurityScopedResource(); scopedURL = url }
        fileURL = url
        usesExternalFile = true
        watch()
        save()
    }

    func useLocalFile() {
        UserDefaults.standard.removeObject(forKey: Store.bookmarkKey)
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
        let current = data
        fileURL = Store.localURL
        usesExternalFile = false
        watch()
        data = current
        save()
    }

    // MARK: - Lookups

    var settings: ProjectSettings { data.settings }
    var categories: [Category] { data.categories.sorted { $0.order < $1.order } }
    var expenses: [Expense] { data.expenses }

    func category(_ id: String) -> Category {
        data.categories.first { $0.id == id } ?? Category(id: id, name: "Без категорії", colorHex: "#8A8F91")
    }

    func rate(exact day: String) -> Rate? { data.rates.first { $0.date == day } }

    /// The latest stored rate on or before `day` (falls back to the earliest one).
    func rate(onOrBefore day: String) -> Rate? {
        let sorted = data.rates.sorted { $0.date < $1.date }
        return sorted.last { $0.date <= day } ?? sorted.first
    }

    var currentRate: Rate? { rate(onOrBefore: Day.today) }

    /// Converts an amount in UAH to `c` at today's rate.
    func nowValue(uah: Double, in c: Cur) -> Double {
        guard c != .UAH, let r = currentRate else { return uah }
        return uah / r.uah(per: c)
    }

    func convertBudget(_ amount: Double, to c: Cur) -> Double {
        guard amount > 0 else { return 0 }
        let from = data.settings.budgetCur
        if from == c { return amount }
        guard let r = currentRate else { return 0 }
        return amount * r.uah(per: from) / r.uah(per: c)
    }

    // MARK: - Mutations

    func upsert(_ e: Expense) {
        var e = e
        e.updatedAt = .now
        if let i = data.expenses.firstIndex(where: { $0.id == e.id }) { data.expenses[i] = e } else { data.expenses.append(e) }
        save()
    }

    func delete(_ e: Expense) {
        data.expenses.removeAll { $0.id == e.id }
        data.deleted[e.id] = .now
        lastDeleted = e
        save()
    }

    func restore(_ e: Expense) {
        data.deleted.removeValue(forKey: e.id)
        lastDeleted = nil
        upsert(e)
    }

    @discardableResult
    func addCategory(_ name: String) -> String? {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return nil }
        if let ex = data.categories.first(where: { $0.name.lowercased() == n.lowercased() }) { return ex.id }
        let used = Set(data.categories.map { $0.colorHex.uppercased() })
        let color = categoryPalette.first { !used.contains($0) } ?? categoryPalette[data.categories.count % categoryPalette.count]
        let c = Category(id: "c" + UUID().uuidString.prefix(8).lowercased(), name: n, colorHex: color,
                         order: (data.categories.map(\.order).max() ?? -1) + 1)
        data.categories.append(c)
        save()
        return c.id
    }

    func update(_ c: Category) {
        var c = c
        c.updatedAt = .now
        if let i = data.categories.firstIndex(where: { $0.id == c.id }) { data.categories[i] = c }
        save()
    }

    func delete(_ c: Category) {
        data.categories.removeAll { $0.id == c.id }
        data.deleted[c.id] = .now
        save()
    }

    func moveCategories(from: IndexSet, to: Int) {
        var list = categories
        list.move(fromOffsets: from, toOffset: to)
        for (i, var c) in list.enumerated() where c.order != i {
            c.order = i
            c.updatedAt = .now
            if let j = data.categories.firstIndex(where: { $0.id == c.id }) { data.categories[j] = c }
        }
        save()
    }

    func updateSettings(_ s: ProjectSettings) {
        var s = s
        s.updatedAt = .now
        data.settings = s
        save()
    }

    func setRate(_ r: Rate) {
        var r = r
        r.updatedAt = .now
        data.rates.removeAll { $0.date == r.date }
        data.rates.append(r)
        data.rates.sort { $0.date < $1.date }
        save()
    }

    private func seedCategories() {
        let names = ["Електрика", "Опалення", "Стеля", "Сантехніка", "Стіни", "Підлога",
                     "Вікна і двері", "Роботи майстрів", "Меблі й техніка", "Інше"]
        data.categories = names.enumerated().map { i, n in
            Category(id: "c\(i + 1)", name: n, colorHex: categoryPalette[i], order: i, updatedAt: .distantPast)
        }
    }

    // MARK: - Rates

    /// Returns the stored rate for `day`; if missing, downloads it from NBU and stores it.
    func ensureRate(_ day: String) async -> Rate? {
        if let r = rate(exact: day), r.src == "nbu" { return r }
        guard !fetchingDays.contains(day) else { return rate(exact: day) }
        fetchingDays.insert(day)
        defer { fetchingDays.remove(day) }
        do {
            if let r = try await NBU.fetch(day: day) {
                setRate(r)
                return r
            }
        } catch {
            // offline or NBU unavailable: caller falls back to the nearest stored rate
        }
        return rate(exact: day)
    }

    /// Recalculates expenses that were saved with a fallback rate once the exact rate is available.
    func fixPendingRates() async {
        _ = await ensureRate(Day.today)
        let pending = Set(data.expenses.filter { e in
            !e.manualRate && (!e.hasExactRate || rate(exact: e.date)?.src != "nbu")
        }.map(\.date))
        for day in pending.sorted() { _ = await ensureRate(day) }
        var changed = false
        for i in data.expenses.indices {
            let e = data.expenses[i]
            guard !e.manualRate, let r = rate(exact: e.date),
                  !e.hasExactRate || r.usd != e.rateUSD || r.eur != e.rateEUR else { continue }
            data.expenses[i] = Store.recalculated(e, with: r)
            changed = true
        }
        if changed { save() }
    }

    static func convert(_ amount: Double, _ cur: Cur, usd: Double, eur: Double) -> (uah: Double, usd: Double, eur: Double) {
        let uah: Double
        switch cur {
        case .UAH: uah = amount
        case .USD: uah = amount * usd
        case .EUR: uah = amount * eur
        }
        func r2(_ x: Double) -> Double { (x * 100).rounded() / 100 }
        return (r2(uah), r2(uah / usd), r2(uah / eur))
    }

    static func recalculated(_ e: Expense, with r: Rate) -> Expense {
        var e = e
        let c = convert(e.amount, e.currency, usd: r.usd, eur: r.eur)
        e.uah = c.uah; e.usd = c.usd; e.eur = c.eur
        e.rateUSD = r.usd; e.rateEUR = r.eur; e.rateDate = r.date
        e.updatedAt = .now
        return e
    }

    // MARK: - CSV

    func csv() -> String {
        func q(_ v: String) -> String {
            v.contains(where: { ",;\"\n".contains($0) }) ? "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\"" : v
        }
        var lines = ["Дата;Категорія;Опис;Приміщення;Магазин/майстер;Статус;Сума;Валюта;UAH;USD;EUR;Курс USD;Курс EUR;Дата курсу"]
        for e in data.expenses.sorted(by: { $0.date < $1.date }) {
            let row: [String] = [e.date, category(e.category).name, e.note, e.room, e.vendor, e.status.title,
                                 String(e.amount), e.currency.rawValue, String(e.uah), String(e.usd), String(e.eur),
                                 String(e.rateUSD), String(e.rateEUR), e.rateDate]
            lines.append(row.map(q).joined(separator: ";"))
        }
        return "\u{FEFF}" + lines.joined(separator: "\n")
    }
}
