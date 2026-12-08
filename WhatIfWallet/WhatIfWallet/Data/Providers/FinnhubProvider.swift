import Foundation

/// Primary stock quote provider (TRD Section 5.1). Stock candles are premium on Finnhub's free
/// tier, so history calls throw `.unsupported` (TRD Section 5.1.1).
/// Needs `FINNHUB_API_KEY`; without it every call throws `.notConfigured` immediately.
struct FinnhubProvider: MarketDataProvider {
    let name = "Finnhub"
    var http = HTTPClient()
    var limiter: RateLimiter = .finnhub
    var apiKey: String? = APIKeys.finnhub

    private let base = "https://finnhub.io/api/v1"

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        guard type != .crypto else { return [] }
        let response: SearchResponse = try await get("search", ["q": query])
        return response.result
            .filter { ($0.type ?? "").localizedCaseInsensitiveContains("stock") || $0.type == "ETP" }
            .prefix(20)
            .map {
                AssetSearchResult(symbol: $0.displaySymbol, providerID: $0.symbol, name: $0.description,
                                  assetType: .stock, exchange: nil, currency: "USD")
            }
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        let quote: QuoteResponse = try await get("quote", ["symbol": asset.providerID])
        // Unknown symbols come back as all zeros rather than an HTTP error.
        guard let price = quote.c, price > 0 else { throw MarketDataError.notFound }
        let updated = quote.t.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil } ?? .now
        return QuoteDTO(currentPrice: price, dailyChangeAbs: quote.d, dailyChangePct: quote.dp,
                        lastUpdated: updated)
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        throw MarketDataError.unsupported
    }

    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        throw MarketDataError.unsupported
    }

    // MARK: Private

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        guard let apiKey else { throw MarketDataError.notConfigured }
        try await limiter.acquireOrThrow()
        guard let url = URL.api("\(base)/\(path)", query) else { throw MarketDataError.notFound }
        // Send the key as a header so it doesn't appear in URLs / logs.
        do {
            return try await http.getJSON(url, headers: ["X-Finnhub-Token": apiKey])
        } catch MarketDataError.server(statusCode: 401), MarketDataError.server(statusCode: 403) {
            throw MarketDataError.notConfigured
        }
    }

    // MARK: Response shapes (property names mirror Finnhub's JSON keys)

    private struct SearchResponse: Decodable {
        struct Item: Decodable {
            let description: String
            let displaySymbol: String
            let symbol: String
            let type: String?
        }
        let result: [Item]
    }

    private struct QuoteResponse: Decodable {
        let c: Double?
        let d: Double?
        let dp: Double?
        let t: Double?
    }
}
