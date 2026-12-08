import Foundation

/// Crypto fallback with full daily history (TRD Sections 5.1 and 5.1.1); looks coins up by
/// ticker (`AssetSearchResult.symbol`). CryptoCompare (now CoinDesk Data) requires an API key,
/// so without `CRYPTOCOMPARE_API_KEY` every call throws `.notConfigured` immediately and crypto
/// history is limited to CoinGecko's free window.
struct CryptoCompareProvider: MarketDataProvider {
    let name = "CryptoCompare"
    var http = HTTPClient()
    var limiter: RateLimiter = .cryptoCompare
    var apiKey: String? = APIKeys.cryptoCompare

    private let base = "https://min-api.cryptocompare.com/data"
    /// The histoday endpoint returns at most this many points per call.
    private let maxPoints = 2_000

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        throw MarketDataError.unsupported
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        let headers = try authorization()
        try await limiter.acquireOrThrow()
        let ticker = asset.symbol.uppercased()
        guard let url = URL.api("\(base)/pricemultifull", ["fsyms": ticker, "tsyms": "USD"]) else {
            throw MarketDataError.notFound
        }
        let response: PriceMultiFullResponse = try await get(url, headers: headers)
        guard let raw = response.RAW?[ticker]?["USD"], let price = raw.PRICE, price > 0 else {
            throw MarketDataError.notFound
        }
        let updated = raw.LASTUPDATE.map { Date(timeIntervalSince1970: $0) } ?? .now
        return QuoteDTO(currentPrice: price, dailyChangeAbs: raw.CHANGE24HOUR,
                        dailyChangePct: raw.CHANGEPCT24HOUR, lastUpdated: updated)
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        let day = DateUtils.startOfDayUTC(date)
        let points = try await histoday(asset, limit: 1, toTs: day)
        guard let point = points.first(where: { $0.priceDate == day }) else {
            throw MarketDataError.notFound
        }
        return point
    }

    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        let days = Int(from.distance(to: to) / 86_400) + 1
        let points = try await histoday(asset, limit: min(max(days, 1), maxPoints), toTs: min(to, .now),
                                        allData: days > maxPoints)
        let lower = DateUtils.startOfDayUTC(from)
        return points.filter { $0.priceDate >= lower }
    }

    // MARK: Private

    private func histoday(_ asset: AssetSearchResult, limit: Int, toTs: Date,
                          allData: Bool = false) async throws -> [PricePointDTO] {
        let headers = try authorization()
        try await limiter.acquireOrThrow()
        var query = [
            "fsym": asset.symbol.uppercased(),
            "tsym": "USD",
            "limit": String(limit),
            "toTs": String(Int(toTs.timeIntervalSince1970)),
        ]
        if allData { query["allData"] = "true" }
        guard let url = URL.api("\(base)/v2/histoday", query) else { throw MarketDataError.notFound }

        let response: HistodayResponse = try await get(url, headers: headers)
        guard response.Response == "Success", let rows = response.Data?.Data else {
            if response.Message?.localizedCaseInsensitiveContains("rate limit") == true {
                throw MarketDataError.rateLimited
            }
            throw MarketDataError.notFound
        }
        // Days before a coin was listed come back as all-zero rows.
        return rows.filter { $0.close > 0 }.map {
            PricePointDTO(priceDate: Date(timeIntervalSince1970: $0.time), close: $0.close,
                          open: $0.open, high: $0.high, low: $0.low, volume: $0.volumefrom)
        }
    }

    /// The key goes in a header so it doesn't appear in URLs / logs.
    private func authorization() throws -> [String: String] {
        guard let apiKey else { throw MarketDataError.notConfigured }
        return ["authorization": "Apikey \(apiKey)"]
    }

    private func get<T: Decodable>(_ url: URL, headers: [String: String]) async throws -> T {
        do {
            return try await http.getJSON(url, headers: headers)
        } catch MarketDataError.server(statusCode: 401), MarketDataError.server(statusCode: 403) {
            throw MarketDataError.notConfigured
        }
    }

    // MARK: Response shapes (property names mirror CryptoCompare's JSON keys)

    private struct PriceMultiFullResponse: Decodable {
        struct Raw: Decodable {
            let PRICE: Double?
            let CHANGE24HOUR: Double?
            let CHANGEPCT24HOUR: Double?
            let LASTUPDATE: Double?
        }
        let RAW: [String: [String: Raw]]?
    }

    private struct HistodayResponse: Decodable {
        struct Row: Decodable {
            let time: Double
            let open: Double?
            let high: Double?
            let low: Double?
            let close: Double
            let volumefrom: Double?
        }
        struct Payload: Decodable {
            let Data: [Row]?
        }
        let Response: String
        let Message: String?
        let Data: Payload?
    }
}
