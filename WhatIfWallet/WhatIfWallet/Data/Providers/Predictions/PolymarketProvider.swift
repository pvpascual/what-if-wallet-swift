import Foundation

/// Polymarket public data — Gamma for discovery, CLOB for prices; no key needed for reads
/// (TRD Section 16.3.1). Used as the fallback because its prices can differ from
/// Robinhood/Kalshi, so the UI labels the source.
///
/// - NBA games: series 10345, games-only tag 100639 (check `GET /sports` if these change).
/// - `outcomes`, `outcomePrices` and `clobTokenIds` are JSON strings containing arrays.
/// - `bestBid` / `bestAsk` / `lastTradePrice` refer to the *first* outcome.
struct PolymarketProvider: PredictionMarketProvider {
    let provider = PredictionProvider.polymarket
    var http = HTTPClient()
    var limiter: RateLimiter = .polymarket
    var now: @Sendable () -> Date = { .now }

    private let gamma = "https://gamma-api.polymarket.com"
    private let clob = "https://clob.polymarket.com"
    static let nbaSeriesID = "10345"
    static let gamesTagID = "100639"

    // MARK: PredictionMarketProvider

    func games(league: League, from: Date, to: Date) async throws -> [PredictionEventDTO] {
        guard let url = URL.api("\(gamma)/events", [
            "series_id": Self.nbaSeriesID, "tag_id": Self.gamesTagID, "active": "true", "closed": "false",
            "limit": "60", "order": "startTime", "ascending": "true",
        ]) else { throw MarketDataError.notFound }
        let events: [Event] = try await get(url)
        return events.compactMap { Self.game(from: $0, now: now()) }
            .filter { $0.startTime >= from.addingTimeInterval(-6 * 3_600) && $0.startTime <= to }
    }

    func contractQuote(for marketID: String, teamCode: String) async throws -> ContractQuoteDTO {
        guard let url = URL.api("\(clob)/midpoint", ["token_id": marketID]) else { throw MarketDataError.notFound }
        let response: MidpointResponse = try await get(url)
        guard let mid = response.mid?.providerDouble, mid > 0 else { throw MarketDataError.notFound }
        return ContractQuoteDTO(marketID: marketID, teamCode: teamCode, lastPrice: mid, lastUpdated: now())
    }

    func priceHistory(for marketID: String, from: Date, to: Date) async throws -> [ContractPricePointDTO] {
        let span = to.timeIntervalSince(from)
        guard let url = URL.api("\(clob)/prices-history", [
            // Despite its name, `market` takes a token id.
            "market": marketID,
            "startTs": String(Int(from.timeIntervalSince1970)),
            "endTs": String(Int(to.timeIntervalSince1970)),
            "fidelity": span <= 6 * 3_600 ? "1" : "60",
        ]) else { throw MarketDataError.notFound }
        let response: HistoryResponse = try await get(url)
        return response.history
            .map { ContractPricePointDTO(time: Date(timeIntervalSince1970: $0.t), price: $0.p) }
            .sorted { $0.time < $1.time }
    }

    func settlement(for event: PredictionEventDTO) async throws -> SettlementDTO? {
        guard let url = URL(string: "\(gamma)/events/\(event.providerEventID)") else {
            throw MarketDataError.notFound
        }
        let response: Event = try await get(url)
        return Self.settlement(from: response)
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        try await limiter.acquire(maxWait: 10)
        return try await http.getJSON(url)
    }

    // MARK: Parsing (static for tests)

    static func game(from event: Event, now: Date) -> PredictionEventDTO? {
        guard let teams = event.teams, teams.count == 2,
              let home = teams.first(where: { $0.ordering == "home" }) ?? teams.last,
              let away = teams.first(where: { $0.ordering == "away" }) ?? teams.first,
              let startTime = KalshiProvider.parseDate(event.startTime),
              let market = event.markets?.first(where: { $0.sportsMarketType == "moneyline" }) else { return nil }

        let outcomes = decodeStringArray(market.outcomes)
        let tokens = decodeStringArray(market.clobTokenIds)
        let prices = decodeStringArray(market.outcomePrices).map(\.providerDouble)
        guard outcomes.count == 2, tokens.count == 2 else { return nil }

        var quotes: [ContractQuoteDTO] = []
        for (index, outcome) in outcomes.enumerated() {
            guard let team = teams.first(where: { $0.name == outcome || $0.alias == outcome }) else { return nil }
            let first = index == 0
            // Book prices are quoted for the first outcome; the second is its complement.
            quotes.append(ContractQuoteDTO(
                marketID: tokens[index],
                teamCode: NBATeam.canonicalCode(team.abbreviation ?? outcome),
                lastPrice: first ? market.lastTradePrice : (index < prices.count ? prices[index] : nil),
                yesBid: first ? market.bestBid : market.bestAsk.map { 1 - $0 },
                yesAsk: first ? market.bestAsk : market.bestBid.map { 1 - $0 },
                lastUpdated: now
            ))
        }

        let status: PredictionEventStatus = event.closed == true ? .final : startTime <= now ? .live : .scheduled
        let homeCode = NBATeam.canonicalCode(home.abbreviation ?? home.name)
        let awayCode = NBATeam.canonicalCode(away.abbreviation ?? away.name)
        return PredictionEventDTO(
            provider: .polymarket, providerEventID: event.id,
            homeTeamCode: homeCode, homeTeamName: NBATeam.team(code: homeCode)?.fullName ?? home.name,
            awayTeamCode: awayCode, awayTeamName: NBATeam.team(code: awayCode)?.fullName ?? away.name,
            startTime: startTime, status: status, markets: quotes
        )
    }

    /// Settled when the event is closed: the outcome priced at 1 won; no winner means voided.
    static func settlement(from event: Event) -> SettlementDTO? {
        guard event.closed == true,
              let market = event.markets?.first(where: { $0.sportsMarketType == "moneyline" }) else { return nil }
        let outcomes = decodeStringArray(market.outcomes)
        let prices = decodeStringArray(market.outcomePrices).map(\.providerDouble)
        guard let winnerIndex = prices.firstIndex(where: { ($0 ?? 0) >= 0.99 }), winnerIndex < outcomes.count else {
            return SettlementDTO(winningTeamCode: nil)
        }
        let name = outcomes[winnerIndex]
        let team = event.teams?.first { $0.name == name || $0.alias == name }
        return SettlementDTO(winningTeamCode: NBATeam.canonicalCode(team?.abbreviation ?? name))
    }

    /// `"[\"Heat\", \"Hornets\"]"` → `["Heat", "Hornets"]`.
    static func decodeStringArray(_ text: String?) -> [String] {
        guard let data = text?.data(using: .utf8) else { return [] }
        return (try? JSONDecoder().decode([String].self, from: data)) ?? []
    }

    // MARK: Response shapes

    struct Event: Decodable {
        struct Team: Decodable {
            var name: String
            var alias: String?
            var abbreviation: String?
            var ordering: String?
        }

        var id: String
        var startTime: String?
        var closed: Bool?
        var teams: [Team]?
        var markets: [Market]?
    }

    struct Market: Decodable {
        var outcomes: String?
        var outcomePrices: String?
        var clobTokenIds: String?
        var sportsMarketType: String?
        var bestBid: Double?
        var bestAsk: Double?
        var lastTradePrice: Double?

        enum CodingKeys: String, CodingKey {
            case outcomes, outcomePrices, clobTokenIds, sportsMarketType, bestBid, bestAsk, lastTradePrice
        }

        // Numbers sometimes arrive as strings; a bad field shouldn't drop the whole event.
        init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            outcomes = try? container.decodeIfPresent(String.self, forKey: .outcomes)
            outcomePrices = try? container.decodeIfPresent(String.self, forKey: .outcomePrices)
            clobTokenIds = try? container.decodeIfPresent(String.self, forKey: .clobTokenIds)
            sportsMarketType = try? container.decodeIfPresent(String.self, forKey: .sportsMarketType)
            bestBid = Self.lossyDouble(container, .bestBid)
            bestAsk = Self.lossyDouble(container, .bestAsk)
            lastTradePrice = Self.lossyDouble(container, .lastTradePrice)
        }

        private static func lossyDouble(_ container: KeyedDecodingContainer<CodingKeys>, _ key: CodingKeys) -> Double? {
            if let value = try? container.decodeIfPresent(Double.self, forKey: key) { return value > 0 ? value : nil }
            if let text = try? container.decodeIfPresent(String.self, forKey: key) { return text.providerDouble }
            return nil
        }
    }

    struct MidpointResponse: Decodable {
        var mid: String?
    }

    struct HistoryResponse: Decodable {
        struct Point: Decodable {
            var t: TimeInterval
            var p: Double
        }
        var history: [Point]
    }
}
