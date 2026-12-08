import Foundation
import SwiftData
import Testing
@testable import WhatIfWallet

/// Prediction calculator and fee tests (TRD Sections 16.3.3 and 16.3.8).
struct PredictionCalculatorTests {
    private let robinhood = FeeModel.robinhood.schedule

    /// The worked example in TRD Section 16.3.3: $100 on the Lakers, starting price 55¢.
    @Test(arguments: [
        (0.45, 212, 99.64, 112.36, 0.470),
        (0.55, 175, 99.75, 75.25, 0.570),
        (0.62, 156, 99.84, 56.16, 0.640),
        (0.70, 138, 99.36, 38.64, 0.720),
    ])
    func workedExample(entry: Double, contracts: Int, totalCost: Double, profit: Double, breakEven: Double) {
        let result = PredictionCalculator.calculate(amount: 100, contracts: nil, startingPrice: 0.55,
                                                    entryPrice: entry, fees: robinhood)
        #expect(result.contracts == contracts)
        #expect(abs(result.totalCost - totalCost) < 0.0001)
        #expect(abs(result.profitIfWin - profit) < 0.0001)
        #expect(abs(result.lossIfLose + totalCost) < 0.0001)
        #expect(abs(result.breakEvenProbability - breakEven) < 0.0005)
        #expect(abs(result.payoutIfWin - Double(contracts)) < 0.0001)
        #expect(abs(result.priceChangeFromStart - (entry - 0.55)) < 1e-9)
    }

    @Test func robinhoodFeeIsCappedAndExact() {
        // 0.10 × 0.62 × 0.38 × 156 = $3.68 uncapped; the cap is $1.56; plus $1.56 exchange fee.
        // Decimal math keeps $1.56 from rounding up to $1.57.
        #expect(robinhood.fee(contracts: 156, price: 0.62) == 3.12)
    }

    @Test func robinhoodFeeBelowCapRoundsUp() {
        // 0.10 × 0.05 × 0.95 = 0.475¢ → 1¢ commission + 1¢ exchange.
        #expect(robinhood.fee(contracts: 1, price: 0.05) == 0.02)
        // × 100 = $0.475 → $0.48, under the $1.00 cap; + $1.00 exchange.
        #expect(robinhood.fee(contracts: 100, price: 0.05) == 1.48)
    }

    @Test func goldFeeIsCappedNearEvenOdds() {
        // 0.05 × 0.25 × 100 = $1.25, capped at $1.00; + $1.00 exchange.
        #expect(FeeModel.robinhoodGold.schedule.fee(contracts: 100, price: 0.50) == 2.00)
    }

    @Test func kalshiTakerFee() {
        // 0.07 × 156 × 0.62 × 0.38 = $2.5728 → $2.58.
        #expect(FeeModel.kalshi.schedule.fee(contracts: 156, price: 0.62) == 2.58)
    }

    @Test func noFeesIsPureContractMath() {
        let result = PredictionCalculator.calculate(amount: nil, contracts: 10, startingPrice: 0.40,
                                                    entryPrice: 0.40, fees: FeeModel.none.schedule)
        #expect(result.totalCost == 4)
        #expect(result.profitIfWin == 6)
        #expect(result.returnPctIfWin == 150)
        #expect(abs(result.breakEvenProbability - 0.40) < 1e-9)
    }

    @Test func amountTooSmallBuysNothing() {
        #expect(PredictionCalculator.contractsAffordable(amount: 0.5, price: 0.62, fees: robinhood) == 0)
    }

    @Test func sellingEarly() {
        // 156 at 62¢ ($99.84) sold at 80¢: $124.80 − $3.12 fees = $121.68 → +$21.84.
        let result = PredictionCalculator.calculate(amount: 100, contracts: nil, startingPrice: 0.55,
                                                    entryPrice: 0.62, exitPrice: 0.80, fees: robinhood)
        #expect(abs((result.profitIfSold ?? 0) - 21.84) < 0.0001)
    }

    @Test func expectedValueFromUserProbability() {
        // 0.7 × 56.16 + 0.3 × −99.84 = 9.36.
        let result = PredictionCalculator.calculate(amount: 100, contracts: nil, startingPrice: 0.55,
                                                    entryPrice: 0.62, userWinProbability: 0.7, fees: robinhood)
        #expect(abs((result.expectedValue ?? 0) - 9.36) < 0.0001)
    }

    @Test func defaultLadderClampsToValidPrices() {
        #expect(PredictionCalculator.defaultLadderPrices(around: 0.55) == [0.45, 0.50, 0.55, 0.60, 0.65])
        #expect(PredictionCalculator.defaultLadderPrices(around: 0.03) == [0.03, 0.08, 0.13])
    }

    @Test func priceValidation() {
        #expect(PredictionCalculator.isValidPrice(0.01))
        #expect(PredictionCalculator.isValidPrice(0.99))
        #expect(!PredictionCalculator.isValidPrice(0))
        #expect(!PredictionCalculator.isValidPrice(1))
    }

    @Test func teamAliases() {
        #expect(NBATeam.canonicalCode("GS") == "GSW")
        #expect(NBATeam.canonicalCode("mia") == "MIA")
        #expect(NBATeam.team(code: "PHO")?.name == "Suns")
        #expect(NBATeam.all.count == 30)
    }
}

/// Provider parsing against real response shapes (October 2026).
struct PredictionProviderTests {
    private static let kalshiMarkets = #"""
    {"cursor": "", "markets": [
      {"ticker": "KXNBAGAME-26OCT27PORLAL-POR", "event_ticker": "KXNBAGAME-26OCT27PORLAL", "status": "active",
       "result": "", "yes_sub_title": "Portland", "yes_bid_dollars": "0.3800", "yes_ask_dollars": "0.4200",
       "last_price_dollars": "0.4100", "occurrence_datetime": "2026-10-28T06:00:00Z", "market_type": "binary"},
      {"ticker": "KXNBAGAME-26OCT27PORLAL-LAL", "event_ticker": "KXNBAGAME-26OCT27PORLAL", "status": "active",
       "result": "", "yes_sub_title": "Los Angeles L", "yes_bid_dollars": "0.6000", "yes_ask_dollars": "0.6200",
       "last_price_dollars": "0.6100", "occurrence_datetime": "2026-10-28T06:00:00Z", "market_type": "binary"}
    ]}
    """#

    private static let kalshiMilestones = #"""
    {"cursor": "", "milestones": [
      {"title": "POR Trail Blazers at LA Lakers", "start_date": "2026-10-28T03:00:00Z", "type": "basketball_game",
       "primary_event_tickers": ["KXNBAGAME-26OCT27PORLAL", "KXNBASPREAD-26OCT27PORLAL"],
       "details": {"league": "NBA", "status": "scheduled"}}
    ]}
    """#

    private func decode<T: Decodable>(_ json: String, as type: T.Type = T.self) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    @Test func kalshiGamesJoinMarketsAndMilestones() throws {
        let markets: KalshiProvider.MarketsResponse = try decode(Self.kalshiMarkets)
        let milestones: KalshiProvider.MilestonesResponse = try decode(Self.kalshiMilestones)
        let now = try #require(KalshiProvider.parseDate("2026-10-24T12:00:00Z"))
        let games = KalshiProvider.assembleGames(markets: markets.markets, milestones: milestones.milestones,
                                                 from: now, to: now.addingTimeInterval(7 * 86_400), now: now)
        let game = try #require(games.first)
        #expect(games.count == 1)
        #expect(game.awayTeamCode == "POR")
        #expect(game.homeTeamCode == "LAL")
        #expect(game.homeTeamName == "Los Angeles Lakers")
        #expect(game.startTime == KalshiProvider.parseDate("2026-10-28T03:00:00Z"))
        #expect(game.status == .scheduled)
        #expect(game.eventKey == "kalshi:KXNBAGAME-26OCT27PORLAL")
        let lakers = try #require(game.market(for: "LAL"))
        #expect(lakers.lastPrice == 0.61)
        #expect(lakers.yesBid == 0.60)
        #expect(lakers.yesAsk == 0.62)
        #expect(lakers.marketID == "KXNBAGAME-26OCT27PORLAL-LAL")
    }

    @Test func kalshiFallsBackToOccurrenceTimeWithoutMilestone() throws {
        let markets: KalshiProvider.MarketsResponse = try decode(Self.kalshiMarkets)
        let now = try #require(KalshiProvider.parseDate("2026-10-24T12:00:00Z"))
        let games = KalshiProvider.assembleGames(markets: markets.markets, milestones: [], from: now,
                                                 to: now.addingTimeInterval(7 * 86_400), now: now)
        #expect(games.first?.startTime == KalshiProvider.parseDate("2026-10-28T03:00:00Z"))
    }

    @Test func kalshiSettlement() throws {
        let settled: KalshiProvider.MarketsResponse = try decode(#"""
        {"markets": [
          {"ticker": "KXNBAGAME-26OCT23LACLAL-LAL", "event_ticker": "KXNBAGAME-26OCT23LACLAL", "result": "yes"},
          {"ticker": "KXNBAGAME-26OCT23LACLAL-LAC", "event_ticker": "KXNBAGAME-26OCT23LACLAL", "result": "no"}
        ]}
        """#)
        #expect(KalshiProvider.settlement(from: settled.markets) == SettlementDTO(winningTeamCode: "LAL"))

        let open: KalshiProvider.MarketsResponse = try decode(Self.kalshiMarkets)
        #expect(KalshiProvider.settlement(from: open.markets) == nil)
    }

    @Test func kalshiCandlesUseCloseThenMidpoint() throws {
        let response: KalshiProvider.CandlesticksResponse = try decode(#"""
        {"candlesticks": [
          {"end_period_ts": 1792807200, "price": {"close_dollars": "0.7600"},
           "yes_bid": {"close_dollars": "0.7500"}, "yes_ask": {"close_dollars": "0.7600"}},
          {"end_period_ts": 1792807140, "price": {"close_dollars": null},
           "yes_bid": {"close_dollars": "0.7400"}, "yes_ask": {"close_dollars": "0.7600"}},
          {"end_period_ts": 1792807080, "price": {}, "yes_bid": {}, "yes_ask": {}}
        ]}
        """#)
        let points = KalshiProvider.points(from: response.candlesticks)
        #expect(points.count == 2)
        #expect(points.first?.price == 0.75)   // midpoint, older candle first
        #expect(points.last?.price == 0.76)
    }

    private static let polymarketEvent = #"""
    {"id": "1208439", "slug": "nba-mia-cha-2026-10-24", "title": "Heat vs. Hornets",
     "startTime": "2026-10-24T22:00:00Z", "closed": false,
     "teams": [{"name": "Heat", "alias": "Heat", "abbreviation": "mia", "ordering": "away"},
               {"name": "Hornets", "alias": "Hornets", "abbreviation": "cha", "ordering": "home"}],
     "markets": [
       {"question": "Heat vs. Hornets: Overtime?", "sportsMarketType": "basketball_game_overtime",
        "outcomes": "[\"Yes\", \"No\"]", "clobTokenIds": "[\"1\", \"2\"]"},
       {"question": "Heat vs. Hornets", "sportsMarketType": "moneyline",
        "outcomes": "[\"Heat\", \"Hornets\"]", "outcomePrices": "[\"0.565\", \"0.435\"]",
        "clobTokenIds": "[\"6049\", \"9353\"]", "bestBid": 0.56, "bestAsk": 0.57, "lastTradePrice": "0.57"}
     ]}
    """#

    @Test func polymarketGameParsesMoneyline() throws {
        let event: PolymarketProvider.Event = try decode(Self.polymarketEvent)
        let now = try #require(KalshiProvider.parseDate("2026-10-24T12:00:00Z"))
        let game = try #require(PolymarketProvider.game(from: event, now: now))
        #expect(game.awayTeamCode == "MIA")
        #expect(game.homeTeamCode == "CHA")
        #expect(game.homeTeamName == "Charlotte Hornets")
        #expect(game.status == .scheduled)
        let heat = try #require(game.market(for: "MIA"))
        #expect(heat.marketID == "6049")
        #expect(heat.lastPrice == 0.57)   // string-encoded number is accepted
        #expect(heat.yesBid == 0.56)
        let hornets = try #require(game.market(for: "CHA"))
        #expect(hornets.lastPrice == 0.435)
        #expect(abs((hornets.yesBid ?? 0) - 0.43) < 1e-9)   // complement of the first outcome's ask
        #expect(abs((hornets.yesAsk ?? 0) - 0.44) < 1e-9)
    }

    @Test func polymarketSettlement() throws {
        var event: PolymarketProvider.Event = try decode(Self.polymarketEvent)
        #expect(PolymarketProvider.settlement(from: event) == nil)
        event = try decode(Self.polymarketEvent
            .replacingOccurrences(of: #""closed": false"#, with: #""closed": true"#)
            .replacingOccurrences(of: #"[\"0.565\", \"0.435\"]"#, with: #"[\"0\", \"1\"]"#))
        #expect(PolymarketProvider.settlement(from: event) == SettlementDTO(winningTeamCode: "CHA"))
    }

    @Test func routerFallsBackToPolymarket() async throws {
        let game = PredictionEventDTO(provider: .polymarket, providerEventID: "1", homeTeamCode: "CHA",
                                      homeTeamName: "Charlotte Hornets", awayTeamCode: "MIA",
                                      awayTeamName: "Miami Heat", startTime: .now, status: .scheduled, markets: [])
        let router = PredictionProviderRouter(kalshi: MockPredictionProvider(provider: .kalshi, games: { throw MarketDataError.rateLimited }),
                                              polymarket: MockPredictionProvider(provider: .polymarket, games: { [game] }))
        #expect(try await router.games(league: .nba, from: .now, to: .now).first?.provider == .polymarket)
    }

    @Test func routerStopsWhenOffline() async {
        let router = PredictionProviderRouter(kalshi: MockPredictionProvider(provider: .kalshi, games: { throw MarketDataError.offline }),
                                              polymarket: MockPredictionProvider(provider: .polymarket, games: { [] }))
        await #expect(throws: MarketDataError.offline) { try await router.games(league: .nba, from: .now, to: .now) }
    }
}

private struct MockPredictionProvider: PredictionMarketProvider {
    var provider: PredictionProvider
    var games: @Sendable () throws -> [PredictionEventDTO] = { [] }
    var settlementResult: SettlementDTO?

    func games(league: League, from: Date, to: Date) async throws -> [PredictionEventDTO] { try games() }
    func contractQuote(for marketID: String, teamCode: String) async throws -> ContractQuoteDTO {
        throw MarketDataError.notFound
    }
    func priceHistory(for marketID: String, from: Date, to: Date) async throws -> [ContractPricePointDTO] { [] }
    func settlement(for event: PredictionEventDTO) async throws -> SettlementDTO? { settlementResult }
}

/// Prediction persistence, settlement, backup and CSV (TRD Sections 16.3.4 and 16.3.7).
@MainActor
struct PredictionPersistenceTests {
    private let startTime = Date.now.addingTimeInterval(-3 * 3_600)

    private var game: PredictionEventDTO {
        PredictionEventDTO(
            provider: .kalshi, providerEventID: "KXNBAGAME-26OCT27PORLAL", homeTeamCode: "LAL",
            homeTeamName: "Los Angeles Lakers", awayTeamCode: "POR", awayTeamName: "Portland Trail Blazers",
            startTime: startTime, status: .live,
            markets: [ContractQuoteDTO(marketID: "KXNBAGAME-26OCT27PORLAL-POR", teamCode: "POR", lastPrice: 0.41),
                      ContractQuoteDTO(marketID: "KXNBAGAME-26OCT27PORLAL-LAL", teamCode: "LAL", lastPrice: 0.61)]
        )
    }

    private func draft(team: String, entry: Double) -> PredictionScenarioRepository.Draft {
        let result = PredictionCalculator.calculate(amount: 100, contracts: nil, startingPrice: 0.55,
                                                    entryPrice: entry, fees: FeeModel.robinhood.schedule)
        return .init(teamCode: team, startingPrice: 0.55, amount: 100, contracts: nil, exitPrice: nil,
                     feeModel: .robinhood, userWinProbability: nil, result: result)
    }

    @Test func settlementMarksScenariosWonAndLost() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        let context = ModelContext(container)
        let repository = PredictionScenarioRepository(context: context)
        try repository.save([draft(team: "LAL", entry: 0.62), draft(team: "POR", entry: 0.40)], for: game)

        let store = PredictionStore(modelContainer: container)
        let pending = try await store.gamesAwaitingSettlement()
        #expect(pending.map(\.eventKey) == [game.eventKey])
        #expect(try await store.applySettlement(SettlementDTO(winningTeamCode: "LAL"), eventKey: game.eventKey) == 2)

        let check = ModelContext(container)
        let scenarios = try check.fetch(FetchDescriptor<PredictionScenario>())
        #expect(scenarios.first { $0.teamCode == "LAL" }?.outcome == .won)
        #expect(scenarios.first { $0.teamCode == "POR" }?.outcome == .lost)
        #expect(abs((scenarios.first { $0.teamCode == "LAL" }?.realizedProfit ?? 0) - 56.16) < 0.0001)
        #expect(scenarios.allSatisfy { $0.ladderID != nil && $0.ladderID == scenarios.first?.ladderID })
        #expect(try await store.gamesAwaitingSettlement().isEmpty)
    }

    @Test func gameWithScenariosCantBeDeleted() throws {
        let context = ModelContext(try StoreFactory.makeContainer(inMemory: true))
        let repository = PredictionScenarioRepository(context: context)
        let manual = try repository.addManualGame(
            homeTeam: try #require(NBATeam.team(code: "BOS")), awayTeam: try #require(NBATeam.team(code: "NYK")),
            startTime: .now, homeStartingPrice: 0.6, awayStartingPrice: 0.42
        )
        #expect(manual.market(for: "NYK")?.startingPrice == 0.42)
        #expect(manual.market(for: "NYK")?.isStartingPriceLocked == true)
        try repository.save([draft(team: "NYK", entry: 0.42)], for: manual)
        #expect(throws: PredictionEventDeletionError.self) { try repository.deleteGame(eventKey: manual.eventKey) }
    }

    @Test func startingPriceTracksLivePriceUntilTipOff() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        let store = PredictionStore(modelContainer: container)
        var upcoming = game
        upcoming.startTime = .now.addingTimeInterval(3_600)
        upcoming.status = .scheduled
        try await store.saveGames([upcoming])
        #expect(try await store.cachedGame(eventKey: upcoming.eventKey)?.market(for: "LAL")?.startingPrice == 0.61)

        // After tip-off, refreshed prices no longer move the starting price.
        var started = upcoming
        started.startTime = .now.addingTimeInterval(-60)
        started.markets[1].lastPrice = 0.80
        try await store.saveGames([started])
        let lakers = try await store.cachedGame(eventKey: upcoming.eventKey)?.market(for: "LAL")
        #expect(lakers?.startingPrice == 0.61)
        #expect(lakers?.lastPrice == 0.80)
    }

    @Test func backupRoundTripsPredictionScenarios() async throws {
        let source = try StoreFactory.makeContainer(inMemory: true)
        try PredictionScenarioRepository(context: ModelContext(source)).save([draft(team: "LAL", entry: 0.62)], for: game)
        let backup = try await BackupService(modelContainer: source)
            .makeBackup(settings: SettingsDTO(theme: "dark", currency: "USD", predictionFeeModel: "kalshi"), appVersion: "1.0")
        #expect(backup.data.predictionScenarios?.count == 1)
        #expect(backup.data.predictionEvents?.first?.eventKey == game.eventKey)

        let decoded = try BackupFile.decode(try backup.encoded())
        #expect(decoded.data.predictionScenarios?.first?.profitIfWin == backup.data.predictionScenarios?.first?.profitIfWin)
        #expect(decoded.data.settings.predictionFeeModel == "kalshi")

        let target = try StoreFactory.makeContainer(inMemory: true)
        let summary = try await BackupService(modelContainer: target).restore(decoded, strategy: .replaceAll)
        #expect(summary.predictionScenarios == 1)
        let restored = try ModelContext(target).fetch(FetchDescriptor<PredictionScenario>())
        #expect(restored.first?.event?.eventKey == game.eventKey)
        #expect(restored.first?.contracts == 156)

        // Merging the same file again keeps both copies with distinct ids.
        _ = try await BackupService(modelContainer: target).restore(decoded, strategy: .merge)
        let merged = try ModelContext(target).fetch(FetchDescriptor<PredictionScenario>())
        #expect(merged.count == 2)
        #expect(Set(merged.map(\.id)).count == 2)
    }

    @Test func olderBackupsWithoutPredictionsStillDecode() throws {
        let json = #"""
        {"backupFormatVersion": 1, "appVersion": "1.0.0", "exportedAt": "2026-09-06T18:32:00Z",
         "data": {"assets": [], "scenarios": [], "watchlist": [], "settings": {"theme": "dark", "currency": "USD"}}}
        """#
        let file = try BackupFile.decode(Data(json.utf8))
        #expect(file.data.predictionScenarios == nil)
        #expect(file.data.settings.predictionFeeModel == nil)
    }

    @Test func predictionCSVHasHeaderAndRow() async throws {
        let container = try StoreFactory.makeContainer(inMemory: true)
        try PredictionScenarioRepository(context: ModelContext(container)).save([draft(team: "LAL", entry: 0.62)], for: game)
        let rows = try await BackupService(modelContainer: container).predictionCSVRows()
        let lines = PredictionCSVExporter.csv(for: rows).components(separatedBy: "\r\n").filter { !$0.isEmpty }
        #expect(lines.count == 2)
        #expect(lines[0] == PredictionCSVExporter.columns.joined(separator: ","))
        #expect(lines[1].contains(",LAL,0.55,0.62,100.0,,156,robinhood,"))
    }
}
