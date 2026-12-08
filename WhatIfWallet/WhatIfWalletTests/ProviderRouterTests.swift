import Foundation
import SwiftData
import Testing
@testable import WhatIfWallet

/// A provider whose responses are scripted per test.
private struct MockProvider: MarketDataProvider {
    var name: String
    var quote: @Sendable () throws -> QuoteDTO = { throw MarketDataError.notFound }
    var price: @Sendable (Date) throws -> PricePointDTO = { _ in throw MarketDataError.notFound }
    var series: @Sendable () throws -> [PricePointDTO] = { throw MarketDataError.notFound }
    var search: @Sendable () throws -> [AssetSearchResult] = { [] }

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult] { try search() }
    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO { try quote() }
    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO { try price(date) }
    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO] { try series() }
}

private func failing(_ name: String, _ error: MarketDataError) -> MockProvider {
    MockProvider(name: name, quote: { throw error }, price: { _ in throw error }, series: { throw error },
                 search: { throw error })
}

/// Router fallback and cache-policy integration tests (TRD Sections 5.1, 5.3 and 11).
struct ProviderRouterTests {
    private let bitcoin = AssetSearchResult(symbol: "BTC", providerID: "bitcoin", name: "Bitcoin", assetType: .crypto)
    private let apple = AssetSearchResult(symbol: "AAPL", providerID: "AAPL", name: "Apple Inc.", assetType: .stock)

    @Test func cryptoQuoteFallsBackThroughChain() async throws {
        var router = ProviderRouter()
        router.coinGecko = failing("CoinGecko", .rateLimited)
        router.coinbase = failing("Coinbase", .notFound)
        router.cryptoCompare = MockProvider(name: "CryptoCompare", quote: { QuoteDTO(currentPrice: 42) })
        #expect(try await router.currentQuote(for: bitcoin).currentPrice == 42)
    }

    @Test func oldCryptoHistoryUsesCoinbaseWithoutKeys() async throws {
        var router = ProviderRouter()
        router.coinbase = MockProvider(name: "Coinbase", price: { PricePointDTO(priceDate: $0, close: 29_412.84) })
        router.cryptoCompare = failing("CryptoCompare", .notConfigured)
        router.coinGecko = failing("CoinGecko", .server(statusCode: 401))
        let day = try #require(DateUtils.date(fromDayString: "2021-01-01"))
        #expect(try await router.historicalPrice(for: bitcoin, on: day).close == 29_412.84)
    }

    @Test func coinbaseCandlesParse() throws {
        // Real response shape: [time, low, high, open, close, volume], newest first.
        let points = CoinbaseProvider.parseCandles([
            [1_609_545_600, 29_039, 33_300, 29_413.29, 32_225.91, 46_675.2],
            [1_609_459_200, 28_700, 29_688.88, 28_990.08, 29_412.84, 22_211.2],
            [1_609_372_800, 0, 0, 0, 0, 0],
        ])
        #expect(points.count == 2)
        let jan1 = try #require(points.first { DateUtils.dayString($0.priceDate) == "2021-01-01" })
        #expect(jan1.close == 29_412.84)
        #expect(jan1.open == 28_990.08)
        #expect(jan1.high == 29_688.88)
        #expect(jan1.low == 28_700)
    }

    @Test func offlineStopsTheChain() async throws {
        var router = ProviderRouter()
        router.coinGecko = failing("CoinGecko", .offline)
        router.cryptoCompare = MockProvider(name: "CryptoCompare", quote: { QuoteDTO(currentPrice: 42) })
        await #expect(throws: MarketDataError.offline) { try await router.currentQuote(for: bitcoin) }
    }

    @Test func stocksWithoutKeysReportNotConfigured() async throws {
        var router = ProviderRouter()
        router.finnhub = failing("Finnhub", .notConfigured)
        router.twelveData = failing("Twelve Data", .notConfigured)
        router.alphaVantage = failing("Alpha Vantage", .notConfigured)
        await #expect(throws: MarketDataError.notConfigured) { try await router.currentQuote(for: apple) }
    }

    @Test func historyChainRespectsFreeTierWindows() {
        let now = Date.now
        var router = ProviderRouter()
        router.now = { now }
        let recent = now.addingTimeInterval(-30 * 86_400)
        let old = now.addingTimeInterval(-1_000 * 86_400)

        #expect(router.historyChain(for: .crypto, earliest: recent).map(\.name) == ["CoinGecko", "Coinbase", "CryptoCompare"])
        #expect(router.historyChain(for: .crypto, earliest: old).map(\.name) == ["Coinbase", "CryptoCompare", "CoinGecko"])
        #expect(router.historyChain(for: .stock, earliest: recent).map(\.name) == ["Twelve Data", "Alpha Vantage"])
        #expect(router.historyChain(for: .stock, earliest: old).map(\.name) == ["Twelve Data"])
    }

    @Test func searchMergesTypesAndToleratesOneSideFailing() async throws {
        var router = ProviderRouter()
        router.coinGecko = MockProvider(name: "CoinGecko", search: { [AssetSearchResult(
            symbol: "BTC", providerID: "bitcoin", name: "Bitcoin", assetType: .crypto)] })
        router.twelveData = failing("Twelve Data", .notConfigured)
        router.finnhub = failing("Finnhub", .notConfigured)
        router.alphaVantage = failing("Alpha Vantage", .notConfigured)
        let results = try await router.searchAssets("bit", type: nil)
        #expect(results.map(\.symbol) == ["BTC"])
    }

    @Test func mostRelevantErrorPrefersNotFoundOverNotConfigured() {
        #expect(ProviderRouter.mostRelevant([.notConfigured, .notFound]) == .notFound)
        #expect(ProviderRouter.mostRelevant([.unsupported, .notConfigured]) == .notConfigured)
        #expect(ProviderRouter.mostRelevant([]) == .notFound)
    }

    // MARK: MarketDataService cache policy

    @Test func historicalPriceIsServedFromCacheAfterFirstFetch() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        let calls = Counter()
        let day = try #require(DateUtils.date(fromDayString: "2021-01-01"))
        let provider = MockProvider(name: "Mock", price: { date in
            calls.increment()
            return PricePointDTO(priceDate: date, close: 29_000)
        })
        let service = MarketDataService(container: container, provider: provider)

        #expect(try await service.price(for: bitcoin, on: day).close == 29_000)
        #expect(try await service.price(for: bitcoin, on: day).close == 29_000)
        #expect(calls.value == 1)
    }

    @Test func failedQuoteFallsBackToStaleCache() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        let store = MarketDataStore(modelContainer: container)
        try await store.saveQuote(QuoteDTO(currentPrice: 10, lastUpdated: .now.addingTimeInterval(-7_200)), for: bitcoin)

        let service = MarketDataService(container: container, provider: failing("Mock", .rateLimited))
        let quote = try await service.quote(for: bitcoin)
        #expect(quote.currentPrice == 10)
        #expect(quote.isFromStaleCache)
        #expect(quote.isStale())
    }

    @Test func freshCachedQuoteSkipsNetwork() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        let store = MarketDataStore(modelContainer: container)
        try await store.saveQuote(QuoteDTO(currentPrice: 10), for: bitcoin)

        let service = MarketDataService(container: container, provider: MockProvider(name: "Mock", quote: {
            Issue.record("Network should not be called for a fresh quote")
            return QuoteDTO(currentPrice: 99)
        }))
        #expect(try await service.quote(for: bitcoin).currentPrice == 10)
    }

    @Test func searchFallsBackToSeedListWhenOffline() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        let service = MarketDataService(container: container, provider: failing("Mock", .offline))
        let outcome = await service.search("eth")
        #expect(outcome.isFallback)
        #expect(outcome.error == .offline)
        #expect(outcome.results.contains { $0.providerID == "ethereum" })
    }

    @Test func rateLimiterSlidingWindow() async {
        let limiter = RateLimiter(limit: 2, per: 60)
        let start = Date.now
        #expect(await limiter.tryAcquire(now: start))
        #expect(await limiter.tryAcquire(now: start.addingTimeInterval(30)))
        #expect(await !limiter.tryAcquire(now: start.addingTimeInterval(59)))
        // The first request leaves the window after 60 s; the second is still inside it.
        #expect(await limiter.tryAcquire(now: start.addingTimeInterval(60)))
        #expect(await !limiter.tryAcquire(now: start.addingTimeInterval(61)))
    }

    @Test func searchReserveLeavesRequestsForCalculations() async {
        let limiter = RateLimiter(limit: 8, per: 60)
        let now = Date.now
        var searches = 0
        while await limiter.tryAcquire(now: now, reserve: 3) { searches += 1 }
        #expect(searches == 5)
        // Calculations still get the reserved slots.
        for _ in 0..<3 { #expect(await limiter.tryAcquire(now: now)) }
        #expect(await !limiter.tryAcquire(now: now))
    }

    @Test func acquireWaitsForAFreeSlot() async throws {
        let limiter = RateLimiter(limit: 1, per: 0.3)
        try await limiter.acquire(maxWait: 1)
        let start = Date.now
        try await limiter.acquire(maxWait: 1)
        #expect(Date.now.timeIntervalSince(start) >= 0.2)
    }

    @Test func acquireGivesUpPastMaxWait() async throws {
        let limiter = RateLimiter(limit: 1, per: 60)
        try await limiter.acquire(maxWait: 1)
        await #expect(throws: MarketDataError.rateLimited) { try await limiter.acquire(maxWait: 1) }
    }
}

/// Thread-safe call counter for `@Sendable` mock closures.
private final class Counter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}
