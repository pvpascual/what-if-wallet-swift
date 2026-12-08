import Foundation
import SwiftData

/// Version 2 of the store: Phase IV prediction-market scenarios (TRD Section 16.3.4).
///
/// Phases II and III haven't shipped, so Phase IV takes the next free version. This contains
/// **copies** of every `SchemaV1` model (unchanged) plus `PredictionEvent`, `PredictionMarket`
/// and `PredictionScenario`. `SchemaV1` is left untouched so the two versions hash differently.
enum SchemaV2: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(2, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Asset.self, PricePoint.self, Quote.self, Scenario.self, WatchlistItem.self,
         PredictionEvent.self, PredictionMarket.self, PredictionScenario.self]
    }

    // MARK: Copied from SchemaV1 (unchanged)

    @Model final class Asset {
        #Unique<Asset>([\.symbol])

        /// Display ticker, e.g. "AAPL", "BTC".
        var symbol: String
        /// Provider lookup key, e.g. "AAPL" for Twelve Data, "bitcoin" for CoinGecko.
        var providerID: String
        var name: String
        /// `AssetType.rawValue`; raw strings keep `#Predicate` simple.
        var assetTypeRaw: String
        var exchange: String?
        var currency: String = "USD"
        var firstTrackedAt: Date = Date.now

        @Relationship(deleteRule: .cascade, inverse: \PricePoint.asset) var prices: [PricePoint] = []
        @Relationship(deleteRule: .cascade, inverse: \Quote.asset) var quote: Quote?
        @Relationship(deleteRule: .cascade, inverse: \WatchlistItem.asset) var watchlistItem: WatchlistItem?
        @Relationship(deleteRule: .deny, inverse: \Scenario.asset) var scenarios: [Scenario] = []

        var assetType: AssetType {
            get { AssetType(rawValue: assetTypeRaw) ?? .stock }
            set { assetTypeRaw = newValue.rawValue }
        }

        init(symbol: String, providerID: String, name: String, assetType: AssetType,
             exchange: String? = nil, currency: String = "USD") {
            self.symbol = symbol
            self.providerID = providerID
            self.name = name
            self.assetTypeRaw = assetType.rawValue
            self.exchange = exchange
            self.currency = currency
        }
    }

    @Model final class PricePoint {
        #Unique<PricePoint>([\.symbol, \.priceDate])
        #Index<PricePoint>([\.symbol, \.priceDate])

        /// Stored beside the relationship for the unique key.
        var symbol: String
        /// Start of day, UTC.
        var priceDate: Date
        var open: Double?
        var close: Double
        var high: Double?
        var low: Double?
        var volume: Double?
        var isIntraday: Bool = false
        var fetchedAt: Date = Date.now
        var asset: Asset?

        init(symbol: String, priceDate: Date, close: Double, open: Double? = nil,
             high: Double? = nil, low: Double? = nil, volume: Double? = nil,
             isIntraday: Bool = false) {
            self.symbol = symbol
            self.priceDate = priceDate
            self.close = close
            self.open = open
            self.high = high
            self.low = low
            self.volume = volume
            self.isIntraday = isIntraday
        }
    }

    @Model final class Quote {
        var currentPrice: Double
        var dailyChangeAbs: Double?
        var dailyChangePct: Double?
        var lastUpdated: Date = Date.now
        var asset: Asset?

        init(currentPrice: Double, dailyChangeAbs: Double? = nil, dailyChangePct: Double? = nil,
             lastUpdated: Date = .now) {
            self.currentPrice = currentPrice
            self.dailyChangeAbs = dailyChangeAbs
            self.dailyChangePct = dailyChangePct
            self.lastUpdated = lastUpdated
        }
    }

    @Model final class Scenario {
        #Unique<Scenario>([\.id])
        #Index<Scenario>([\.createdAt])

        var id: UUID = UUID()
        var scenarioTypeRaw: String
        var inputAmount: Double?
        var inputQuantity: Double?
        /// Retrospective only — the price date actually used (Section 5.1.2).
        var referenceDate: Date?
        /// Retrospective only.
        var referencePrice: Double?
        /// Prospective only.
        var targetPrice: Double?
        var currentPriceAtSave: Double
        var computedValue: Double
        var gainLossAbs: Double
        var gainLossPct: Double
        var cagrPct: Double?
        var isFavorite: Bool = false
        var notes: String?
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        var asset: Asset?

        var scenarioType: ScenarioType {
            get { ScenarioType(rawValue: scenarioTypeRaw) ?? .retrospective }
            set { scenarioTypeRaw = newValue.rawValue }
        }

        init(id: UUID = UUID(), scenarioType: ScenarioType, inputAmount: Double?,
             inputQuantity: Double?, referenceDate: Date? = nil, referencePrice: Double? = nil,
             targetPrice: Double? = nil, currentPriceAtSave: Double, computedValue: Double,
             gainLossAbs: Double, gainLossPct: Double, cagrPct: Double? = nil,
             isFavorite: Bool = false, notes: String? = nil, createdAt: Date = .now,
             updatedAt: Date = .now, asset: Asset? = nil) {
            self.id = id
            self.scenarioTypeRaw = scenarioType.rawValue
            self.inputAmount = inputAmount
            self.inputQuantity = inputQuantity
            self.referenceDate = referenceDate
            self.referencePrice = referencePrice
            self.targetPrice = targetPrice
            self.currentPriceAtSave = currentPriceAtSave
            self.computedValue = computedValue
            self.gainLossAbs = gainLossAbs
            self.gainLossPct = gainLossPct
            self.cagrPct = cagrPct
            self.isFavorite = isFavorite
            self.notes = notes
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.asset = asset
        }
    }

    @Model final class WatchlistItem {
        var sortOrder: Int = 0
        var addedAt: Date = Date.now
        var asset: Asset?

        init(sortOrder: Int, addedAt: Date = .now, asset: Asset? = nil) {
            self.sortOrder = sortOrder
            self.addedAt = addedAt
            self.asset = asset
        }
    }

    // MARK: New in V2 (Phase IV)

    /// One game. Manual games use `manual:<UUID>` keys.
    @Model final class PredictionEvent {
        #Unique<PredictionEvent>([\.eventKey])
        #Index<PredictionEvent>([\.startTime])

        /// "<provider>:<providerEventID>", e.g. "kalshi:KXNBAGAME-26OCT27PORLAL".
        var eventKey: String
        var leagueRaw: String = League.nba.rawValue
        var homeTeamCode: String
        var homeTeamName: String
        var awayTeamCode: String
        var awayTeamName: String
        /// Scheduled tip-off.
        var startTime: Date
        var statusRaw: String = PredictionEventStatus.scheduled.rawValue
        var winningTeamCode: String?
        var providerRaw: String
        var providerEventID: String?
        var lastUpdated: Date = Date.now

        @Relationship(deleteRule: .cascade, inverse: \PredictionMarket.event) var markets: [PredictionMarket] = []
        @Relationship(deleteRule: .deny, inverse: \PredictionScenario.event) var scenarios: [PredictionScenario] = []

        var status: PredictionEventStatus {
            get { PredictionEventStatus(rawValue: statusRaw) ?? .scheduled }
            set { statusRaw = newValue.rawValue }
        }

        var provider: PredictionProvider {
            get { PredictionProvider(rawValue: providerRaw) ?? .manual }
            set { providerRaw = newValue.rawValue }
        }

        var league: League { League(rawValue: leagueRaw) ?? .nba }

        init(eventKey: String, homeTeamCode: String, homeTeamName: String, awayTeamCode: String,
             awayTeamName: String, startTime: Date, status: PredictionEventStatus = .scheduled,
             provider: PredictionProvider, providerEventID: String? = nil, league: League = .nba) {
            self.eventKey = eventKey
            self.leagueRaw = league.rawValue
            self.homeTeamCode = homeTeamCode
            self.homeTeamName = homeTeamName
            self.awayTeamCode = awayTeamCode
            self.awayTeamName = awayTeamName
            self.startTime = startTime
            self.statusRaw = status.rawValue
            self.providerRaw = provider.rawValue
            self.providerEventID = providerEventID
        }
    }

    /// Price cache for one team's "wins" contract. Not backed up.
    @Model final class PredictionMarket {
        #Unique<PredictionMarket>([\.marketKey])

        /// "<provider>:<marketID>".
        var marketKey: String
        /// Kalshi market ticker or Polymarket token id.
        var providerMarketID: String
        var teamCode: String
        /// Price at tip-off. Locked once the game has started (TRD Section 16.3.1).
        var startingPrice: Double?
        /// Set when `startingPrice` was read from price history at tip-off and won't change again.
        var startingPriceLockedAt: Date?
        var lastPrice: Double?
        var yesBid: Double?
        var yesAsk: Double?
        var lastUpdated: Date = Date.now
        var event: PredictionEvent?

        init(marketKey: String, providerMarketID: String, teamCode: String) {
            self.marketKey = marketKey
            self.providerMarketID = providerMarketID
            self.teamCode = teamCode
        }
    }

    /// A frozen "what if I bet on this team at this price" result.
    @Model final class PredictionScenario {
        #Unique<PredictionScenario>([\.id])
        #Index<PredictionScenario>([\.teamCode, \.createdAt])

        var id: UUID = UUID()
        /// Shared by rows saved together from the ladder.
        var ladderID: UUID?
        /// Whose "wins" contract is bought.
        var teamCode: String
        var startingPrice: Double
        var entryPrice: Double
        var inputAmount: Double?
        var inputContracts: Int?
        /// `nil` = hold to settlement.
        var exitPrice: Double?
        var feeModelRaw: String
        var userWinProbability: Double?
        // Frozen at save time, like `Scenario`.
        var contracts: Int
        var totalFees: Double
        var totalCost: Double
        var profitIfWin: Double
        var lossIfLose: Double
        var breakEvenProbability: Double
        var profitIfSold: Double?
        var outcomeRaw: String = PredictionOutcome.pending.rawValue
        var isFavorite: Bool = false
        var notes: String?
        var createdAt: Date = Date.now
        var updatedAt: Date = Date.now
        var event: PredictionEvent?

        var outcome: PredictionOutcome {
            get { PredictionOutcome(rawValue: outcomeRaw) ?? .pending }
            set { outcomeRaw = newValue.rawValue }
        }

        var feeModel: FeeModel {
            get { FeeModel(rawValue: feeModelRaw) ?? .robinhood }
            set { feeModelRaw = newValue.rawValue }
        }

        init(id: UUID = UUID(), ladderID: UUID? = nil, teamCode: String, startingPrice: Double,
             entryPrice: Double, inputAmount: Double?, inputContracts: Int?, exitPrice: Double? = nil,
             feeModel: FeeModel, userWinProbability: Double? = nil, contracts: Int, totalFees: Double,
             totalCost: Double, profitIfWin: Double, lossIfLose: Double, breakEvenProbability: Double,
             profitIfSold: Double? = nil, outcome: PredictionOutcome = .pending, isFavorite: Bool = false,
             notes: String? = nil, createdAt: Date = .now, updatedAt: Date = .now,
             event: PredictionEvent? = nil) {
            self.id = id
            self.ladderID = ladderID
            self.teamCode = teamCode
            self.startingPrice = startingPrice
            self.entryPrice = entryPrice
            self.inputAmount = inputAmount
            self.inputContracts = inputContracts
            self.exitPrice = exitPrice
            self.feeModelRaw = feeModel.rawValue
            self.userWinProbability = userWinProbability
            self.contracts = contracts
            self.totalFees = totalFees
            self.totalCost = totalCost
            self.profitIfWin = profitIfWin
            self.lossIfLose = lossIfLose
            self.breakEvenProbability = breakEvenProbability
            self.profitIfSold = profitIfSold
            self.outcomeRaw = outcome.rawValue
            self.isFavorite = isFavorite
            self.notes = notes
            self.createdAt = createdAt
            self.updatedAt = updatedAt
            self.event = event
        }
    }
}
