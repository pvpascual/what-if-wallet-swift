import Foundation

/// Last-resort stock provider: 25 calls/day on the free tier, and `TIME_SERIES_DAILY` only returns
/// the latest ~100 days (TRD Sections 5.1 and 5.1.1).
/// Needs `ALPHA_VANTAGE_API_KEY`; without it every call throws `.notConfigured` immediately.
struct AlphaVantageProvider: MarketDataProvider {
    let name = "Alpha Vantage"
    var http = HTTPClient()
    var limiter: RateLimiter = .alphaVantage
    var apiKey: String? = APIKeys.alphaVantage

    /// Free `TIME_SERIES_DAILY` (compact) covers roughly this many calendar days.
    static let historyWindowDays = 140
    private let base = "https://www.alphavantage.co/query"

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        guard type != .crypto else { return [] }
        let response: SearchResponse = try await get(["function": "SYMBOL_SEARCH", "keywords": query])
        return (response.bestMatches ?? []).map {
            AssetSearchResult(symbol: $0.symbol, providerID: $0.symbol, name: $0.name,
                              assetType: .stock, exchange: $0.region, currency: $0.currency ?? "USD")
        }
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        let response: GlobalQuoteResponse = try await get(["function": "GLOBAL_QUOTE", "symbol": asset.providerID])
        guard let quote = response.quote, let price = quote.price?.providerDouble else {
            throw MarketDataError.notFound
        }
        return QuoteDTO(currentPrice: price, dailyChangeAbs: quote.change?.providerDouble,
                        dailyChangePct: quote.changePercent?.providerDouble, lastUpdated: .now)
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        let day = DateUtils.startOfDayUTC(date)
        let points = try await historicalSeries(for: asset, from: DateUtils.addingDays(-7, to: day), to: day)
        guard let point = points.last(where: { $0.priceDate <= day }) else { throw MarketDataError.notFound }
        return point
    }

    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        let response: DailyResponse = try await get(["function": "TIME_SERIES_DAILY", "symbol": asset.providerID])
        let lower = DateUtils.startOfDayUTC(from)
        let upper = DateUtils.startOfDayUTC(to)
        return (response.series ?? [:]).compactMap { key, bar -> PricePointDTO? in
            guard let date = DateUtils.date(fromDayString: key), date >= lower, date <= upper,
                  let close = bar.close.providerDouble else { return nil }
            return PricePointDTO(priceDate: date, close: close, open: bar.open?.providerDouble,
                                 high: bar.high?.providerDouble, low: bar.low?.providerDouble,
                                 volume: bar.volume?.providerDouble)
        }
        .sorted { $0.priceDate < $1.priceDate }
    }

    // MARK: Private

    private func get<T: Decodable>(_ query: [String: String]) async throws -> T {
        guard let apiKey else { throw MarketDataError.notConfigured }
        try await limiter.acquireOrThrow()
        var query = query
        query["apikey"] = apiKey
        guard let url = URL.api(base, query) else { throw MarketDataError.notFound }

        let data = try await http.getData(url)
        // Rate limits and bad keys arrive as HTTP 200 with a "Note" / "Information" / "Error Message".
        if let notice = try? JSONDecoder().decode(NoticeResponse.self, from: data) {
            if notice.note != nil || notice.information != nil { throw MarketDataError.rateLimited }
            if notice.errorMessage != nil { throw MarketDataError.notFound }
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw MarketDataError.decoding
        }
    }

    // MARK: Response shapes

    private struct NoticeResponse: Decodable {
        let note: String?
        let information: String?
        let errorMessage: String?

        enum CodingKeys: String, CodingKey {
            case note = "Note", information = "Information", errorMessage = "Error Message"
        }
    }

    private struct SearchResponse: Decodable {
        struct Match: Decodable {
            let symbol: String
            let name: String
            let region: String?
            let currency: String?

            enum CodingKeys: String, CodingKey {
                case symbol = "1. symbol", name = "2. name", region = "4. region", currency = "8. currency"
            }
        }
        let bestMatches: [Match]?
    }

    private struct GlobalQuoteResponse: Decodable {
        struct Quote: Decodable {
            let price: String?
            let change: String?
            let changePercent: String?

            enum CodingKeys: String, CodingKey {
                case price = "05. price", change = "09. change", changePercent = "10. change percent"
            }
        }
        let quote: Quote?

        enum CodingKeys: String, CodingKey { case quote = "Global Quote" }
    }

    private struct DailyResponse: Decodable {
        struct Bar: Decodable {
            let open: String?
            let high: String?
            let low: String?
            let close: String
            let volume: String?

            enum CodingKeys: String, CodingKey {
                case open = "1. open", high = "2. high", low = "3. low", close = "4. close", volume = "5. volume"
            }
        }
        let series: [String: Bar]?

        enum CodingKeys: String, CodingKey { case series = "Time Series (Daily)" }
    }
}
