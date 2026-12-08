import Foundation

/// Primary crypto provider. Uses CoinGecko's public, key-less endpoints (TRD Section 5.1).
///
/// The free / public plan only serves roughly the past 365 days of history, so the router sends
/// older dates to `CryptoCompareProvider` (TRD Section 5.1.1).
struct CoinGeckoProvider: MarketDataProvider {
    let name = "CoinGecko"
    var http = HTTPClient()
    var limiter: RateLimiter = .coinGecko

    static let historyWindowDays = 365
    private let base = "https://api.coingecko.com/api/v3"

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        guard type != .stock else { return [] }
        try await limiter.acquireOrThrow()
        guard let url = URL.api("\(base)/search", ["query": query]) else { throw MarketDataError.notFound }
        let response: SearchResponse = try await http.getJSON(url)
        return response.coins.prefix(20).map {
            AssetSearchResult(symbol: $0.symbol.uppercased(), providerID: $0.id, name: $0.name,
                              assetType: .crypto, exchange: nil, currency: "USD")
        }
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        try await limiter.acquireOrThrow()
        guard let url = URL.api("\(base)/simple/price", [
            "ids": asset.providerID,
            "vs_currencies": "usd",
            "include_24hr_change": "true",
            "include_last_updated_at": "true",
        ]) else { throw MarketDataError.notFound }

        let response: [String: SimplePrice] = try await http.getJSON(url)
        guard let entry = response[asset.providerID], let price = entry.usd else {
            throw MarketDataError.notFound
        }
        let pct = entry.usd_24h_change
        let abs = pct.map { price - price / (1 + $0 / 100) }
        let updated = entry.last_updated_at.map { Date(timeIntervalSince1970: $0) } ?? .now
        return QuoteDTO(currentPrice: price, dailyChangeAbs: abs, dailyChangePct: pct, lastUpdated: updated)
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        let day = DateUtils.startOfDayUTC(date)
        // A small window around midnight UTC; pick the sample closest to the start of the day.
        let samples = try await chartRange(asset, from: day.addingTimeInterval(-3_600),
                                           to: day.addingTimeInterval(3 * 3_600))
        guard let closest = samples.min(by: {
            abs($0.time.timeIntervalSince(day)) < abs($1.time.timeIntervalSince(day))
        }) else { throw MarketDataError.notFound }
        return PricePointDTO(priceDate: day, close: closest.price, volume: closest.volume)
    }

    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        let samples = try await chartRange(asset, from: from, to: to)
        let today = DateUtils.startOfDayUTC(.now)

        // Collapse hourly / 5-minute samples into one point per UTC day: the sample nearest the
        // day's start, except today, which uses the latest sample.
        let byDay = Dictionary(grouping: samples) { DateUtils.startOfDayUTC($0.time) }
        return byDay.compactMap { day, daySamples -> PricePointDTO? in
            let pick = day == today
                ? daySamples.max { $0.time < $1.time }
                : daySamples.min { $0.time < $1.time }
            guard let pick else { return nil }
            return PricePointDTO(priceDate: day, close: pick.price, volume: pick.volume,
                                 isIntraday: day == today)
        }
        .sorted { $0.priceDate < $1.priceDate }
    }

    // MARK: Private

    private struct Sample {
        let time: Date
        let price: Double
        let volume: Double?
    }

    private func chartRange(_ asset: AssetSearchResult, from: Date, to: Date) async throws -> [Sample] {
        try await limiter.acquireOrThrow()
        guard let url = URL.api("\(base)/coins/\(asset.providerID)/market_chart/range", [
            "vs_currency": "usd",
            "from": String(Int(from.timeIntervalSince1970)),
            "to": String(Int(min(to, .now).timeIntervalSince1970)),
        ]) else { throw MarketDataError.notFound }

        let response: MarketChartResponse = try await http.getJSON(url)
        let volumes = Dictionary(
            response.total_volumes?.compactMap { pair -> (Double, Double)? in
                pair.count == 2 ? (pair[0], pair[1]) : nil
            } ?? [],
            uniquingKeysWith: { first, _ in first }
        )
        return response.prices.compactMap { pair in
            guard pair.count == 2, pair[1] > 0 else { return nil }
            return Sample(time: Date(timeIntervalSince1970: pair[0] / 1_000), price: pair[1],
                          volume: volumes[pair[0]])
        }
    }

    // MARK: Response shapes

    private struct SearchResponse: Decodable {
        struct Coin: Decodable {
            let id: String
            let name: String
            let symbol: String
        }
        let coins: [Coin]
    }

    // Property names mirror CoinGecko's JSON keys.
    private struct SimplePrice: Decodable {
        let usd: Double?
        let usd_24h_change: Double?
        let last_updated_at: Double?
    }

    private struct MarketChartResponse: Decodable {
        let prices: [[Double]]
        let total_volumes: [[Double]]?
    }
}
