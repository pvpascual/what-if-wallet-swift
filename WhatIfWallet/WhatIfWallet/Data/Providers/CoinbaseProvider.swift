import Foundation

/// Key-less crypto fallback using Coinbase Exchange's public market data (added after the TRD:
/// CryptoCompare now requires a key). Daily history for major coins goes back to ~2015.
/// Looks coins up by ticker as a `<SYMBOL>-USD` product; unlisted coins report `.notFound`.
struct CoinbaseProvider: MarketDataProvider {
    let name = "Coinbase"
    var http = HTTPClient()
    var limiter: RateLimiter = .coinbase

    private let base = "https://api.exchange.coinbase.com"
    /// The candles endpoint returns at most this many buckets per request.
    static let maxCandlesPerRequest = 300
    /// Stops paging backward after this many requests (~12 years of daily data).
    private let maxPages = 15
    private static let secondsPerDay: TimeInterval = 86_400

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        throw MarketDataError.unsupported
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        try await limiter.acquireOrThrow()
        guard let url = URL(string: "\(base)/products/\(productID(asset))/stats") else {
            throw MarketDataError.notFound
        }
        let stats: StatsResponse = try await get(url)
        guard let last = stats.last?.providerDouble, last > 0 else { throw MarketDataError.notFound }
        let open = stats.open?.providerDouble
        let change = open.map { last - $0 }
        let pct = open.flatMap { $0 > 0 ? (last - $0) / $0 * 100 : nil }
        return QuoteDTO(currentPrice: last, dailyChangeAbs: change, dailyChangePct: pct, lastUpdated: .now)
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        let day = DateUtils.startOfDayUTC(date)
        let points = try await candles(asset, from: day, to: day.addingTimeInterval(Self.secondsPerDay))
        guard let point = points.first(where: { $0.priceDate == day }) else { throw MarketDataError.notFound }
        return point
    }

    /// Pages backward from `to` in 300-day windows until `from` is reached or a page comes back empty
    /// (the product didn't exist yet).
    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        let lower = DateUtils.startOfDayUTC(from)
        var windowEnd = min(to, .now)
        var collected: [Date: PricePointDTO] = [:]

        for _ in 0..<maxPages where windowEnd > lower {
            let windowStart = max(lower, windowEnd.addingTimeInterval(-Double(Self.maxCandlesPerRequest - 1) * Self.secondsPerDay))
            let page = try await candles(asset, from: windowStart, to: windowEnd)
            if page.isEmpty { break }
            for point in page { collected[point.priceDate] = point }
            windowEnd = windowStart.addingTimeInterval(-Self.secondsPerDay)
        }

        guard !collected.isEmpty else { throw MarketDataError.notFound }
        let today = DateUtils.startOfDayUTC(.now)
        return collected.values
            .filter { $0.priceDate >= lower }
            .map { point in
                var point = point
                point.isIntraday = point.priceDate == today
                return point
            }
            .sorted { $0.priceDate < $1.priceDate }
    }

    // MARK: Parsing

    /// Coinbase candles are `[time, low, high, open, close, volume]`, newest first.
    static func parseCandles(_ rows: [[Double]]) -> [PricePointDTO] {
        rows.compactMap { row -> PricePointDTO? in
            guard row.count >= 5, row[4] > 0 else { return nil }
            return PricePointDTO(priceDate: Date(timeIntervalSince1970: row[0]), close: row[4], open: row[3],
                                 high: row[2], low: row[1], volume: row.count > 5 ? row[5] : nil)
        }
    }

    // MARK: Private

    private func productID(_ asset: AssetSearchResult) -> String {
        "\(asset.symbol.uppercased())-USD"
    }

    private func candles(_ asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        try await limiter.acquireOrThrow()
        guard let url = URL.api("\(base)/products/\(productID(asset))/candles", [
            "granularity": "86400",
            "start": from.formatted(.iso8601),
            "end": to.formatted(.iso8601),
        ]) else { throw MarketDataError.notFound }
        let rows: [[Double]] = try await get(url)
        return Self.parseCandles(rows)
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        do {
            // Coinbase rejects requests without a User-Agent.
            return try await http.getJSON(url, headers: ["User-Agent": "WhatIfWallet/1.0"])
        } catch MarketDataError.server(statusCode: 400) {
            // Unknown products come back as 400 "NotFound" as well as 404.
            throw MarketDataError.notFound
        }
    }

    // MARK: Response shapes

    private struct StatsResponse: Decodable {
        let open: String?
        let last: String?
    }
}
