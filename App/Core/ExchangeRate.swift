import Foundation

/// USD → TRY rate. Primary source: TCMB (Central Bank of Turkey) daily XML, ForexSelling.
/// Fallback: open.er-api.com. The last good value is cached.
enum ExchangeRate {
    static let tcmbURL = URL(string: "https://www.tcmb.gov.tr/kurlar/today.xml")!
    static let fallbackURL = URL(string: "https://open.er-api.com/v6/latest/USD")!

    static func fetchUSDTRY() async -> Double? {
        if let rate = await tcmb() { return rate }
        return await fallback()
    }

    private static func tcmb() async -> Double? {
        guard let (data, _) = try? await HTTP.session.data(from: tcmbURL),
              let xml = String(data: data, encoding: .utf8) else { return nil }
        // <Currency ... CurrencyCode="USD"> ... <ForexSelling>34.1234</ForexSelling>
        guard let start = xml.range(of: "CurrencyCode=\"USD\"") else { return nil }
        let tail = xml[start.upperBound...]
        guard let open = tail.range(of: "<ForexSelling>"), let close = tail.range(of: "</ForexSelling>"),
              open.upperBound < close.lowerBound else { return nil }
        return Double(tail[open.upperBound..<close.lowerBound].trimmingCharacters(in: .whitespaces))
    }

    private static func fallback() async -> Double? {
        guard let (data, _) = try? await HTTP.session.data(from: fallbackURL),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rates = json["rates"] as? [String: Any], let rate = rates["TRY"] as? NSNumber else { return nil }
        return rate.doubleValue
    }
}
