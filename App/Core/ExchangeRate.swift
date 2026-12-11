import Foundation

/// USD-based cross rates from TCMB's daily indicative selling rates, with an API fallback.
enum ExchangeRate {
    static let tcmbURL = URL(string: "https://www.tcmb.gov.tr/kurlar/today.xml")!
    static let fallbackURL = URL(string: "https://open.er-api.com/v6/latest/USD")!

    static func fetch() async -> ExchangeRates? {
        let tcmb = await data(from: tcmbURL).flatMap(parseTCMB) ?? ExchangeRates()
        if Currency.secondaryChoices.allSatisfy({ tcmb.rate(for: $0) != nil }) { return tcmb }

        struct Response: Decodable {
            let result: String
            let base_code: String
            let rates: [String: Double]
        }
        guard let data = await data(from: fallbackURL),
              let response = try? JSONDecoder().decode(Response.self, from: data),
              response.result == "success", response.base_code == "USD" else {
            return tcmb.perUSD.isEmpty ? nil : tcmb
        }
        let fallback = ExchangeRates(perUSD: response.rates)
        var rates = tcmb
        for currency in Currency.secondaryChoices where rates.rate(for: currency) == nil {
            rates.perUSD[currency.rawValue] = fallback.rate(for: currency)
        }
        return rates.perUSD.isEmpty ? nil : rates
    }

    static func parseTCMB(_ data: Data) -> ExchangeRates? {
        let delegate = RateXML()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), let usdInTRY = delegate.tryPerUnit[.USD] else { return nil }

        var perUSD = [Currency.TRY.rawValue: usdInTRY]
        for currency in Currency.secondaryChoices where currency != .TRY {
            guard let price = delegate.tryPerUnit[currency] else { continue }
            let crossRate = usdInTRY / price
            if crossRate.isFinite, crossRate > 0 { perUSD[currency.rawValue] = crossRate }
        }
        return ExchangeRates(perUSD: perUSD)
    }

    private static func data(from url: URL) async -> Data? {
        guard let (data, response) = try? await HTTP.session.data(from: url),
              (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
        return data
    }
}

private final class RateXML: NSObject, XMLParserDelegate {
    private var currency: Currency?
    private var field: String?
    private var values: [String: String] = [:]
    private(set) var tryPerUnit: [Currency: Double] = [:]

    func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String]) {
        if element == "Currency" {
            currency = attributes["CurrencyCode"].flatMap(Currency.init(rawValue:))
            values.removeAll()
        } else if currency != nil, element == "Unit" || element == "ForexSelling" {
            field = element
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if let field { values[field, default: ""] += string }
    }

    func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
        if element == field { field = nil }
        guard element == "Currency", let currency else { return }
        self.currency = nil
        guard let unit = number(in: "Unit"), let selling = number(in: "ForexSelling") else { return }
        let price = selling / unit
        if price.isFinite, price > 0 { tryPerUnit[currency] = price }
    }

    private func number(in field: String) -> Double? {
        guard let value = values[field].flatMap({ Double($0.trimmingCharacters(in: .whitespacesAndNewlines)) }),
              value.isFinite, value > 0 else { return nil }
        return value
    }
}
