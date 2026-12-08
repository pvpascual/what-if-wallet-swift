import Foundation
import SwiftData

/// Applies the caching policy from TRD Section 5.3 on top of `ProviderRouter`:
/// - historical closes come from the cache once fetched (they never change);
/// - quotes are reused for 15 minutes;
/// - on failure, the last cached value is returned with a stale flag instead of an error.
struct MarketDataService: Sendable {
    let provider: any MarketDataProvider
    let store: MarketDataStore

    init(container: ModelContainer, provider: any MarketDataProvider = ProviderRouter()) {
        self.provider = provider
        self.store = MarketDataStore(modelContainer: container)
    }

    struct SearchOutcome: Sendable {
        var results: [AssetSearchResult]
        /// True when results came from the bundled seed list because the APIs couldn't be reached.
        var isFallback: Bool
        var error: MarketDataError?
    }

    struct SeriesOutcome: Sendable {
        var points: [PricePointDTO]
        var isStale: Bool
    }

    // MARK: Search

    func search(_ query: String, type: AssetType? = nil) async -> SearchOutcome {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SearchOutcome(results: SeedTickers.all.filter { type == nil || $0.assetType == type },
                                 isFallback: false, error: nil)
        }
        do {
            let remote = try await provider.searchAssets(trimmed, type: type)
            // Seed matches fill in stocks when no stock API key is configured.
            let seeds = SeedTickers.matching(trimmed, type: type)
            return SearchOutcome(results: Self.merge(remote, seeds), isFallback: false, error: nil)
        } catch {
            return SearchOutcome(results: SeedTickers.matching(trimmed, type: type), isFallback: true,
                                 error: MarketDataError.from(error))
        }
    }

    // MARK: Quotes

    func quote(for asset: AssetSearchResult, forceRefresh: Bool = false) async throws -> QuoteDTO {
        let cached = try? await store.cachedQuote(symbol: asset.symbol)
        if !forceRefresh, let cached, Date.now.timeIntervalSince(cached.lastUpdated) < MarketDataStore.quoteTTL {
            return cached
        }
        do {
            let fresh = try await provider.currentQuote(for: asset)
            try? await store.saveQuote(fresh, for: asset)
            return fresh
        } catch {
            if var cached {
                cached.isFromStaleCache = true
                return cached
            }
            throw MarketDataError.from(error)
        }
    }

    // MARK: History

    /// The close on `date` (or the prior trading day for stocks, TRD 5.1.2).
    func price(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO {
        if let cached = try? await store.cachedPrice(symbol: asset.symbol, on: date, assetType: asset.assetType) {
            return cached
        }
        do {
            let point = try await provider.historicalPrice(for: asset, on: date)
            try? await store.savePrices([point], for: asset)
            return point
        } catch {
            throw MarketDataError.from(error)
        }
    }

    /// Daily series for charts. Network first (so today's point is current), cache as fallback.
    func series(for asset: AssetSearchResult, from: Date, to: Date = .now) async throws -> SeriesOutcome {
        do {
            let points = try await provider.historicalSeries(for: asset, from: from, to: to)
            // Today's bar isn't final, so only completed days are cached.
            let today = DateUtils.startOfDayUTC(.now)
            try? await store.savePrices(points.filter { $0.priceDate < today && !$0.isIntraday }, for: asset)
            return SeriesOutcome(points: points, isStale: false)
        } catch {
            let cached = (try? await store.cachedSeries(symbol: asset.symbol, from: from, to: to)) ?? []
            if !cached.isEmpty { return SeriesOutcome(points: cached, isStale: true) }
            throw MarketDataError.from(error)
        }
    }

    func clearPriceCache() async throws {
        try await store.clearPriceCache()
    }

    // MARK: Helpers

    /// Merges remote and seed results, de-duplicated by asset id, remote first.
    static func merge(_ primary: [AssetSearchResult], _ secondary: [AssetSearchResult]) -> [AssetSearchResult] {
        var seen = Set<String>()
        return (primary + secondary).filter { seen.insert($0.id).inserted }
    }
}
