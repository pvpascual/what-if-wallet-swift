import Foundation
import SwiftData

/// Caching and fallback policy for prediction markets on top of `PredictionProviderRouter`
/// (TRD Section 16.3.2):
/// - the game list is reused for 30 minutes;
/// - quotes are reused for 5 minutes before tip-off and 15 seconds during a live game;
/// - starting prices are locked once the game has started;
/// - on failure, cached values come back flagged as stale instead of an error.
struct PredictionService: Sendable {
    private let baseRouter: PredictionProviderRouter
    let store: PredictionStore

    /// The router with the user's preferred source from Settings applied.
    var router: PredictionProviderRouter {
        var router = baseRouter
        router.preferred = AppSettings.preferredPredictionProvider()
        return router
    }

    init(container: ModelContainer, router: PredictionProviderRouter = PredictionProviderRouter()) {
        self.baseRouter = router
        self.store = PredictionStore(modelContainer: container)
    }

    struct GamesOutcome: Sendable {
        var games: [PredictionEventDTO]
        /// True when the list came from the cache because providers couldn't be reached.
        var isStale: Bool
        var error: MarketDataError?
    }

    /// The default schedule window: games from now through the next 7 days.
    static func window(now: Date = .now) -> (from: Date, to: Date) {
        (now, now.addingTimeInterval(7 * 86_400))
    }

    // MARK: Games

    func games(league: League = .nba, forceRefresh: Bool = false) async -> GamesOutcome {
        let (from, to) = Self.window()
        let lastRefresh = try? await store.lastGamesRefresh()
        if !forceRefresh, let lastRefresh, Date.now.timeIntervalSince(lastRefresh) < PredictionStore.gamesTTL {
            let cached = (try? await store.cachedGames(from: from, to: to)) ?? []
            return GamesOutcome(games: cached, isStale: false, error: nil)
        }
        do {
            let fresh = try await router.games(league: league, from: from, to: to)
            try? await store.saveGames(fresh)
            // Re-read so manual games and locked starting prices are included.
            let merged = (try? await store.cachedGames(from: from, to: to)) ?? fresh
            return GamesOutcome(games: merged, isStale: false, error: nil)
        } catch {
            let cached = (try? await store.cachedGames(from: from, to: to)) ?? []
            return GamesOutcome(games: cached, isStale: true, error: MarketDataError.from(error))
        }
    }

    func cachedGame(eventKey: String) async -> PredictionEventDTO? {
        try? await store.cachedGame(eventKey: eventKey)
    }

    // MARK: Quotes

    /// Latest quote for one team's contract, honoring the TTLs above.
    func quote(for event: PredictionEventDTO, teamCode: String, forceRefresh: Bool = false) async throws -> ContractQuoteDTO {
        let cachedEvent = await cachedGame(eventKey: event.eventKey) ?? event
        guard let cached = cachedEvent.market(for: teamCode) else { throw MarketDataError.notFound }
        guard let provider = router.provider(for: event.provider) else { return cached }   // manual

        let ttl = cachedEvent.status == .live || (cachedEvent.hasStarted && cachedEvent.status != .final)
            ? PredictionStore.liveQuoteTTL : PredictionStore.preGameQuoteTTL
        if !forceRefresh, cached.displayPrice != nil, Date.now.timeIntervalSince(cached.lastUpdated) < ttl {
            return cached
        }
        do {
            var fresh = try await provider.contractQuote(for: cached.marketID, teamCode: teamCode)
            try? await store.saveQuote(fresh, eventKey: event.eventKey)
            fresh.startingPrice = await cachedGame(eventKey: event.eventKey)?.market(for: teamCode)?.startingPrice
            return fresh
        } catch {
            var stale = cached
            stale.isFromStaleCache = true
            if stale.displayPrice != nil { return stale }
            throw MarketDataError.from(error)
        }
    }

    /// The price at tip-off. Before tip-off this is the current price; after, it's read once
    /// from price history and locked. `nil` if it can't be determined (enter it manually).
    func startingPrice(for event: PredictionEventDTO, teamCode: String) async -> Double? {
        let current = await cachedGame(eventKey: event.eventKey) ?? event
        guard let market = current.market(for: teamCode) else { return nil }
        guard current.startTime <= .now else { return market.startingPrice ?? market.displayPrice }
        if market.isStartingPriceLocked, let locked = market.startingPrice { return locked }
        guard let provider = router.provider(for: event.provider) else { return market.startingPrice }
        if let price = try? await provider.startingPrice(for: market.marketID, startTime: current.startTime) {
            let key = PredictionStore.marketKey(provider: event.provider, marketID: market.marketID)
            try? await store.lockStartingPrice(price, marketKey: key)
            return price
        }
        return market.startingPrice
    }

    /// Price history for the Game Detail chart. Not cached; returns `[]` on failure.
    func history(for event: PredictionEventDTO, teamCode: String, hours: Double = 48) async -> [ContractPricePointDTO] {
        guard let provider = router.provider(for: event.provider),
              let market = event.market(for: teamCode) else { return [] }
        let to = Date.now
        return (try? await provider.priceHistory(for: market.marketID, from: to.addingTimeInterval(-hours * 3_600), to: to)) ?? []
    }

    // MARK: Settlement

    /// Checks every started, unsettled provider game and records results. Returns the number of
    /// saved scenarios whose outcome changed.
    @discardableResult
    func settlePendingGames() async -> Int {
        let pending = (try? await store.gamesAwaitingSettlement()) ?? []
        var changed = 0
        for event in pending {
            guard let provider = router.provider(for: event.provider),
                  let settlement = try? await provider.settlement(for: event) else { continue }
            changed += (try? await store.applySettlement(settlement, eventKey: event.eventKey)) ?? 0
        }
        return changed
    }

    func clearCache() async throws {
        try await store.clearCache()
    }
}
