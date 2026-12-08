import Foundation

/// Picks providers by asset type and walks a fallback chain when a call fails or is
/// rate-limited (TRD Sections 5.1, 5.1.1 and 5.2).
struct ProviderRouter: MarketDataProvider {
    let name = "Router"

    var coinGecko: any MarketDataProvider = CoinGeckoProvider()
    var coinbase: any MarketDataProvider = CoinbaseProvider()
    var cryptoCompare: any MarketDataProvider = CryptoCompareProvider()
    var finnhub: any MarketDataProvider = FinnhubProvider()
    var twelveData: any MarketDataProvider = TwelveDataProvider()
    var alphaVantage: any MarketDataProvider = AlphaVantageProvider()

    /// Injected so tests can check the history-window rules deterministically.
    var now: @Sendable () -> Date = { .now }

    // MARK: Chains

    func searchChain(for type: AssetType) -> [any MarketDataProvider] {
        switch type {
        case .crypto: [coinGecko]
        case .stock: [twelveData, finnhub, alphaVantage]
        }
    }

    func quoteChain(for type: AssetType) -> [any MarketDataProvider] {
        switch type {
        case .crypto: [coinGecko, coinbase, cryptoCompare]
        case .stock: [finnhub, twelveData, alphaVantage]
        }
    }

    /// History chain for data reaching back to `earliest`.
    func historyChain(for type: AssetType, earliest: Date) -> [any MarketDataProvider] {
        let daysBack = Int(earliest.distance(to: now()) / 86_400)
        switch type {
        case .crypto:
            // CoinGecko's free plan only reaches ~365 days back; Coinbase (key-less) covers older
            // dates, with CryptoCompare used when a key is configured.
            return daysBack < CoinGeckoProvider.historyWindowDays
                ? [coinGecko, coinbase, cryptoCompare]
                : [coinbase, cryptoCompare, coinGecko]
        case .stock:
            // Finnhub has no free history; Alpha Vantage only covers recent dates.
            return daysBack < AlphaVantageProvider.historyWindowDays
                ? [twelveData, alphaVantage]
                : [twelveData]
        }
    }

    // MARK: MarketDataProvider

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] {
        let types = type.map { [$0] } ?? AssetType.allCases
        // Search stocks and crypto concurrently; one side failing doesn't hide the other.
        return try await withThrowingTaskGroup(of: Result<[AssetSearchResult], MarketDataError>.self) { group in
            for assetType in types {
                group.addTask {
                    do {
                        return .success(try await firstSuccess(searchChain(for: assetType)) {
                            try await $0.searchAssets(query, type: assetType)
                        })
                    } catch {
                        return .failure(MarketDataError.from(error))
                    }
                }
            }
            var results: [AssetSearchResult] = []
            var lastError: MarketDataError?
            var anySuccess = false
            for try await outcome in group {
                switch outcome {
                case .success(let items):
                    anySuccess = true
                    results.append(contentsOf: items)
                case .failure(let error):
                    lastError = error
                }
            }
            if !anySuccess, let lastError { throw lastError }
            return results
        }
    }

    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO {
        try await firstSuccess(quoteChain(for: asset.assetType)) { try await $0.currentQuote(for: asset) }
    }

    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        try await firstSuccess(historyChain(for: asset.assetType, earliest: date)) {
            try await $0.historicalPrice(for: asset, on: date)
        }
    }

    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] {
        try await firstSuccess(historyChain(for: asset.assetType, earliest: from)) {
            let points = try await $0.historicalSeries(for: asset, from: from, to: to)
            guard !points.isEmpty else { throw MarketDataError.notFound }
            return points
        }
    }

    // MARK: Fallback

    /// Tries each provider in order. Stops early when offline, since no other provider can help.
    /// The error reported is the most meaningful one seen (e.g. `.notConfigured` beats `.unsupported`).
    private func firstSuccess<T: Sendable>(_ chain: [any MarketDataProvider],
                                           _ call: (any MarketDataProvider) async throws -> T) async throws -> T {
        var errors: [MarketDataError] = []
        for provider in chain {
            do {
                return try await call(provider)
            } catch {
                let mapped = MarketDataError.from(error)
                if mapped == .offline || error is CancellationError { throw error }
                errors.append(mapped)
            }
        }
        throw Self.mostRelevant(errors)
    }

    static func mostRelevant(_ errors: [MarketDataError]) -> MarketDataError {
        let priority: [MarketDataError] = [.notFound, .rateLimited, .timeout, .decoding, .notConfigured]
        for candidate in priority where errors.contains(candidate) {
            return candidate
        }
        return errors.first { if case .server = $0 { true } else { false } } ?? errors.first ?? .notFound
    }
}
