import Foundation

/// Official exchange rates of the National Bank of Ukraine.
/// API: https://bank.gov.ua/NBUStatService/v1/statdirectory/exchange?date=YYYYMMDD&json
enum NBU {
    private struct Item: Decodable {
        let cc: String
        let rate: Double
        let exchangedate: String   // dd.MM.yyyy
    }

    /// Returns the rate NBU set for `day` (yyyy-MM-dd), or nil if NBU has not published it yet.
    static func fetch(day: String) async throws -> Rate? {
        let compact = day.replacingOccurrences(of: "-", with: "")
        guard let url = URL(string: "https://bank.gov.ua/NBUStatService/v1/statdirectory/exchange?date=\(compact)&json") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        let items = try JSONDecoder().decode([Item].self, from: data)
        guard let usd = items.first(where: { $0.cc == "USD" }),
              let eur = items.first(where: { $0.cc == "EUR" }) else { return nil }
        // NBU answers with the latest available rate for future dates; keep only an exact match.
        let parts = usd.exchangedate.split(separator: ".")
        guard parts.count == 3 else { return nil }
        let returnedDay = "\(parts[2])-\(parts[1])-\(parts[0])"
        guard returnedDay == day else { return nil }
        return Rate(date: day, usd: usd.rate, eur: eur.rate, src: "nbu")
    }
}
