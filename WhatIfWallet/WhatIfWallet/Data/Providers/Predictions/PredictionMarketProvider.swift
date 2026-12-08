import Foundation

/// Prediction-market data source (TRD Section 16.3.2). Separate from `MarketDataProvider`
/// because events have two sides, prices are 0…1 and markets settle.
protocol PredictionMarketProvider: Sendable {
    var provider: PredictionProvider { get }

    /// Upcoming and live games with a start time in `from...to`.
    func games(league: League, from: Date, to: Date) async throws -> [PredictionEventDTO]
    /// Latest prices for one team's contract.
    func contractQuote(for marketID: String, teamCode: String) async throws -> ContractQuoteDTO
    /// Price history for one team's contract, oldest first.
    func priceHistory(for marketID: String, from: Date, to: Date) async throws -> [ContractPricePointDTO]
    /// The result once the game has settled, or `nil` while it's still open.
    func settlement(for event: PredictionEventDTO) async throws -> SettlementDTO?
}

extension PredictionMarketProvider {
    /// The last price at or before tip-off (TRD Section 16.3.1).
    func startingPrice(for marketID: String, startTime: Date) async throws -> Double {
        let points = try await priceHistory(for: marketID, from: startTime.addingTimeInterval(-3_600),
                                            to: startTime)
        guard let price = points.last(where: { $0.time <= startTime })?.price else {
            throw MarketDataError.notFound
        }
        return price
    }
}

/// Kalshi first (Robinhood routes event contracts there), Polymarket as fallback
/// (TRD Section 16.3.2). `preferred` lets Settings flip the order.
struct PredictionProviderRouter: Sendable {
    var kalshi: any PredictionMarketProvider = KalshiProvider()
    var polymarket: any PredictionMarketProvider = PolymarketProvider()
    var preferred: PredictionProvider = .kalshi

    var chain: [any PredictionMarketProvider] {
        preferred == .polymarket ? [polymarket, kalshi] : [kalshi, polymarket]
    }

    func provider(for source: PredictionProvider) -> (any PredictionMarketProvider)? {
        switch source {
        case .kalshi: kalshi
        case .polymarket: polymarket
        case .manual: nil
        }
    }

    /// Games from the first provider that returns any; errors fall through to the next.
    /// Being offline stops the chain, since every provider would fail the same way.
    func games(league: League, from: Date, to: Date) async throws -> [PredictionEventDTO] {
        var lastError: MarketDataError = .notFound
        for provider in chain {
            do {
                let games = try await provider.games(league: league, from: from, to: to)
                if !games.isEmpty { return games }
            } catch {
                lastError = MarketDataError.from(error)
                if lastError == .offline { throw lastError }
            }
        }
        if lastError == .notFound { return [] }
        throw lastError
    }
}
