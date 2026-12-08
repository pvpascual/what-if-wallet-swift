import Foundation

/// Kalshi public market data — no API key needed for reads (TRD Section 16.3.1).
///
/// - NBA game-winner markets are series `KXNBAGAME`: one event per game
///   (`KXNBAGAME-26OCT27PORLAL`, away team then home team) and one market per team (`…-LAL`).
/// - Tip-off times come from `/milestones`, whose `start_date` is the scheduled start.
/// - Prices arrive as fixed-point dollar strings (`"0.6100"`); integer-cent fields were removed
///   in March 2026.
struct KalshiProvider: PredictionMarketProvider {
    let provider = PredictionProvider.kalshi
    var http = HTTPClient()
    var limiter: RateLimiter = .kalshi
    var now: @Sendable () -> Date = { .now }

    static let gameSeries = "KXNBAGAME"
    private let base = "https://external-api.kalshi.com/trade-api/v2"
    private let maxPages = 5

    // MARK: PredictionMarketProvider

    func games(league: League, from: Date, to: Date) async throws -> [PredictionEventDTO] {
        async let milestones = gameMilestones(from: from, to: to)
        async let markets = openGameMarkets()
        return Self.assembleGames(markets: try await markets, milestones: try await milestones,
                                  from: from, to: to, now: now())
    }

    func contractQuote(for marketID: String, teamCode: String) async throws -> ContractQuoteDTO {
        guard let url = URL(string: "\(base)/markets/\(marketID)") else { throw MarketDataError.notFound }
        let response: MarketResponse = try await get(url)
        return Self.quote(from: response.market, teamCode: teamCode, now: now())
    }

    func priceHistory(for marketID: String, from: Date, to: Date) async throws -> [ContractPricePointDTO] {
        let series = marketID.split(separator: "-").first.map(String.init) ?? Self.gameSeries
        let span = to.timeIntervalSince(from)
        // Candle sizes Kalshi supports: 1 minute, 1 hour, 1 day.
        let interval = span <= 6 * 3_600 ? 1 : span <= 10 * 86_400 ? 60 : 1_440
        guard let url = URL.api("\(base)/series/\(series)/markets/\(marketID)/candlesticks", [
            "start_ts": String(Int(from.timeIntervalSince1970)),
            "end_ts": String(Int(to.timeIntervalSince1970)),
            "period_interval": String(interval),
        ]) else { throw MarketDataError.notFound }
        let response: CandlesticksResponse = try await get(url)
        return Self.points(from: response.candlesticks)
    }

    func settlement(for event: PredictionEventDTO) async throws -> SettlementDTO? {
        guard let url = URL.api("\(base)/markets", ["event_ticker": event.providerEventID]) else {
            throw MarketDataError.notFound
        }
        let response: MarketsResponse = try await get(url)
        return Self.settlement(from: response.markets)
    }

    // MARK: Requests

    private func gameMilestones(from: Date, to: Date) async throws -> [Milestone] {
        var collected: [Milestone] = []
        var cursor: String?
        for _ in 0..<maxPages {
            var query = ["limit": "100", "category": "Sports", "type": "basketball_game",
                         "minimum_start_date": from.formatted(.iso8601)]
            if let cursor { query["cursor"] = cursor }
            guard let url = URL.api("\(base)/milestones", query) else { break }
            let page: MilestonesResponse = try await get(url)
            collected += page.milestones
            // Milestones are listed by start date; stop once past the window.
            let pastWindow = page.milestones.last.flatMap { Self.parseDate($0.start_date) }.map { $0 > to } ?? true
            guard let next = page.cursor, !next.isEmpty, !pastWindow else { break }
            cursor = next
        }
        return collected
    }

    private func openGameMarkets() async throws -> [Market] {
        var collected: [Market] = []
        var cursor: String?
        for _ in 0..<maxPages {
            var query = ["series_ticker": Self.gameSeries, "status": "open", "limit": "1000"]
            if let cursor { query["cursor"] = cursor }
            guard let url = URL.api("\(base)/markets", query) else { break }
            let page: MarketsResponse = try await get(url)
            collected += page.markets
            guard let next = page.cursor, !next.isEmpty, !page.markets.isEmpty else { break }
            cursor = next
        }
        return collected
    }

    private func get<T: Decodable>(_ url: URL) async throws -> T {
        try await limiter.acquire(maxWait: 10)
        return try await http.getJSON(url)
    }

    // MARK: Parsing (static for tests)

    /// Joins open markets (two per game) with milestones (tip-off and status).
    static func assembleGames(markets: [Market], milestones: [Milestone], from: Date, to: Date,
                              now: Date) -> [PredictionEventDTO] {
        var milestoneByEvent: [String: Milestone] = [:]
        for milestone in milestones where milestone.details?.league?.uppercased() == "NBA" {
            for ticker in milestone.primary_event_tickers ?? [] where ticker.hasPrefix("\(gameSeries)-") {
                milestoneByEvent[ticker] = milestone
            }
        }

        let grouped = Dictionary(grouping: markets, by: \.event_ticker)
        return grouped.compactMap { eventTicker, markets -> PredictionEventDTO? in
            guard markets.count == 2 else { return nil }
            let milestone = milestoneByEvent[eventTicker]
            // Without a milestone, `occurrence_datetime` runs ~3 hours after tip-off.
            guard let startTime = milestone.flatMap({ parseDate($0.start_date) })
                    ?? markets.first?.occurrence_datetime.flatMap(parseDate).map({ $0.addingTimeInterval(-3 * 3_600) }),
                  startTime >= from.addingTimeInterval(-6 * 3_600), startTime <= to else { return nil }

            let quotes = markets.map { quote(from: $0, teamCode: teamCode(fromMarketTicker: $0.ticker), now: now) }
            // The event ticker ends with the away team's code followed by the home team's.
            let matchup = String(eventTicker.split(separator: "-").last ?? "").dropFirst(7)
            let awayIndex = quotes.firstIndex { matchup.hasPrefix($0.teamCode) } ?? 0
            let away = markets[awayIndex], home = markets[1 - awayIndex]
            let awayCode = quotes[awayIndex].teamCode, homeCode = quotes[1 - awayIndex].teamCode

            return PredictionEventDTO(
                provider: .kalshi, providerEventID: eventTicker,
                homeTeamCode: NBATeam.canonicalCode(homeCode),
                homeTeamName: NBATeam.team(code: homeCode)?.fullName ?? home.yes_sub_title ?? homeCode,
                awayTeamCode: NBATeam.canonicalCode(awayCode),
                awayTeamName: NBATeam.team(code: awayCode)?.fullName ?? away.yes_sub_title ?? awayCode,
                startTime: startTime,
                status: status(milestoneStatus: milestone?.details?.status, startTime: startTime, now: now),
                markets: quotes.map { quote in
                    var quote = quote
                    quote.teamCode = NBATeam.canonicalCode(quote.teamCode)
                    return quote
                }
            )
        }
        .sorted { $0.startTime < $1.startTime }
    }

    static func teamCode(fromMarketTicker ticker: String) -> String {
        String(ticker.split(separator: "-").last ?? "")
    }

    static func quote(from market: Market, teamCode: String, now: Date) -> ContractQuoteDTO {
        ContractQuoteDTO(
            marketID: market.ticker,
            teamCode: teamCode,
            lastPrice: price(market.last_price_dollars),
            yesBid: price(market.yes_bid_dollars),
            yesAsk: price(market.yes_ask_dollars),
            lastUpdated: now
        )
    }

    /// Candle close (last trade), else the bid/ask midpoint; empty candles are skipped.
    static func points(from candles: [Candlestick]) -> [ContractPricePointDTO] {
        candles.compactMap { candle in
            let close = price(candle.price?.close_dollars)
            let bid = price(candle.yes_bid?.close_dollars), ask = price(candle.yes_ask?.close_dollars)
            let mid = bid.flatMap { bid in ask.map { (bid + $0) / 2 } }
            guard let value = close ?? mid else { return nil }
            return ContractPricePointDTO(time: Date(timeIntervalSince1970: TimeInterval(candle.end_period_ts)),
                                         price: value)
        }
        .sorted { $0.time < $1.time }
    }

    /// Settled once every market has a result: the "yes" market's team won. All-"no" or "void"
    /// results mean the market was voided (e.g. canceled game).
    static func settlement(from markets: [Market]) -> SettlementDTO? {
        let results = markets.map { ($0, $0.result ?? "") }
        guard !results.isEmpty, results.allSatisfy({ !$0.1.isEmpty }) else { return nil }
        let winner = results.first { $0.1.lowercased() == "yes" }?.0
        return SettlementDTO(winningTeamCode: winner.map { NBATeam.canonicalCode(teamCode(fromMarketTicker: $0.ticker)) })
    }

    static func status(milestoneStatus: String?, startTime: Date, now: Date) -> PredictionEventStatus {
        let raw = milestoneStatus?.lowercased() ?? ""
        if raw.contains("cancel") || raw.contains("postpone") { return .canceled }
        if raw.contains("closed") || raw.contains("final") || raw.contains("complete") { return .final }
        return startTime <= now ? .live : .scheduled
    }

    /// "0.6100" → 0.61. Zero means "no quote" on Kalshi, so it maps to `nil`.
    static func price(_ text: String?) -> Double? {
        guard let value = text?.providerDouble, value > 0 else { return nil }
        return value
    }

    static func parseDate(_ text: String?) -> Date? {
        guard let text else { return nil }
        return (try? Date.ISO8601FormatStyle().parse(text))
            ?? (try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text))
    }

    // MARK: Response shapes (snake_case, matching the API)

    struct MarketsResponse: Decodable {
        var markets: [Market]
        var cursor: String?
    }

    struct MarketResponse: Decodable {
        var market: Market
    }

    struct Market: Decodable {
        var ticker: String
        var event_ticker: String
        var status: String?
        var result: String?
        var yes_sub_title: String?
        var yes_bid_dollars: String?
        var yes_ask_dollars: String?
        var last_price_dollars: String?
        var occurrence_datetime: String?
    }

    struct MilestonesResponse: Decodable {
        var milestones: [Milestone]
        var cursor: String?
    }

    struct Milestone: Decodable {
        struct Details: Decodable {
            var league: String?
            var status: String?
        }
        var title: String?
        var start_date: String?
        var primary_event_tickers: [String]?
        var details: Details?
    }

    struct CandlesticksResponse: Decodable {
        var candlesticks: [Candlestick]
    }

    struct Candlestick: Decodable {
        struct Distribution: Decodable {
            var close_dollars: String?
        }
        var end_period_ts: Int
        var price: Distribution?
        var yes_bid: Distribution?
        var yes_ask: Distribution?
    }
}
