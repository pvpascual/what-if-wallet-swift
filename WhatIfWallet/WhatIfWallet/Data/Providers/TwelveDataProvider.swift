import Foundation

/// Primary stock history and search provider; quote fallback (TRD Section 5.1).
/// Needs `TWELVE_DATA_API_KEY`; without it every call throws `.notConfigured` immediately.
struct TwelveDataProvider: MarketDataProvider {
    let name = "Twelve Data"
    var http = HTTPClient()
    var limiter: RateLimiter = .twelveData
    var apiKey: String? = APIKeys.twelveData

    private let base = "https://api.twelvedata.com"

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        guard type != .crypto else { return [] }
        let response: SymbolSearchResponse = try await get("symbol_search", ["symbol": query, "outputsize": "20"],
                                                           priority: .background)
        return response.data.filter { item in
            let kind = item.instrument_type?.lowercased() ?? ""
            return kind.contains("stock") || kind.contains("etf")
        }
        .map {
            AssetSearchResult(symbol: $0.symbol, providerID: $0.symbol, name: $0.instrument_name,
                              assetType: .stock, exchange: $0.exchange, currency: $0.currency ?? "USD")
        }
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        let response: QuoteResponse = try await get("quote", ["symbol": asset.providerID])
        guard let price = response.close?.providerDouble else { throw MarketDataError.notFound }
        let updated = response.timestamp.map { Date(timeIntervalSince1970: $0) } ?? .now
        return QuoteDTO(currentPrice: price, dailyChangeAbs: response.change?.providerDouble,
                        dailyChangePct: response.percent_change?.providerDouble, lastUpdated: updated)
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        let day = DateUtils.startOfDayUTC(date)
        // Look back a week so weekends and holidays resolve to the prior trading day (TRD 5.1.2).
        let points = try await historicalSeries(for: asset, from: DateUtils.addingDays(-7, to: day), to: day)
        guard let point = points.last(where: { $0.priceDate <= day }) else { throw MarketDataError.notFound }
        return point
    }

    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        let response: TimeSeriesResponse = try await get("time_series", [
            "symbol": asset.providerID,
            "interval": "1day",
            "start_date": DateUtils.dayString(from),
            // end_date is exclusive for daily bars, so ask for one extra day.
            "end_date": DateUtils.dayString(DateUtils.addingDays(1, to: to)),
            "order": "ASC",
            "outputsize": "5000",
        ])
        let upper = DateUtils.startOfDayUTC(to)
        return (response.values ?? []).compactMap { bar -> PricePointDTO? in
            guard let date = DateUtils.date(fromProviderTimestamp: bar.datetime),
                  date <= upper, let close = bar.close.providerDouble else { return nil }
            return PricePointDTO(priceDate: date, close: close, open: bar.open?.providerDouble,
                                 high: bar.high?.providerDouble, low: bar.low?.providerDouble,
                                 volume: bar.volume?.providerDouble)
        }
    }

    // MARK: Private

    enum Priority {
        /// Search-as-you-type: skipped (seed list is used instead) unless spare requests remain.
        case background
        /// Quotes, prices and charts the user is waiting on: waits briefly for a free request.
        case userInitiated
    }

    /// The free plan allows 8 requests/minute; search must leave this many for calculations.
    static let requestsReservedFromSearch = 3
    /// Longest a user-initiated request waits for the per-minute limit to free up.
    static let maxRateLimitWait: TimeInterval = 20

    private func get<T: Decodable>(_ path: String, _ query: [String: String],
                                   priority: Priority = .userInitiated) async throws -> T {
        guard let apiKey else { throw MarketDataError.notConfigured }
        switch priority {
        case .background:
            guard await limiter.tryAcquire(reserve: Self.requestsReservedFromSearch) else {
                throw MarketDataError.rateLimited
            }
        case .userInitiated:
            try await limiter.acquire(maxWait: Self.maxRateLimitWait)
        }
        var query = query
        query["apikey"] = apiKey
        guard let url = URL.api("\(base)/\(path)", query) else { throw MarketDataError.notFound }

        let data = try await http.getData(url)
        // Twelve Data reports errors as HTTP 200 with {"status":"error","code":…}.
        if let failure = try? JSONDecoder().decode(ErrorResponse.self, from: data), failure.status == "error" {
            switch failure.code {
            case 429: throw MarketDataError.rateLimited
            case 400, 404: throw MarketDataError.notFound
            case 401, 403: throw MarketDataError.notConfigured
            default: throw MarketDataError.server(statusCode: failure.code ?? -1)
            }
        }
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw MarketDataError.decoding
        }
    }

    // MARK: Response shapes (property names mirror Twelve Data's JSON keys)

    private struct ErrorResponse: Decodable {
        let status: String?
        let code: Int?
    }

    private struct SymbolSearchResponse: Decodable {
        struct Item: Decodable {
            let symbol: String
            let instrument_name: String
            let exchange: String?
            let currency: String?
            let instrument_type: String?
        }
        let data: [Item]
    }

    private struct QuoteResponse: Decodable {
        let close: String?
        let change: String?
        let percent_change: String?
        let timestamp: Double?
    }

    private struct TimeSeriesResponse: Decodable {
        struct Bar: Decodable {
            let datetime: String
            let open: String?
            let high: String?
            let low: String?
            let close: String
            let volume: String?
        }
        let values: [Bar]?
    }
}
