import Foundation
import SwiftData

/// Version 1 of the store (TRD Section 4.2).
///
/// Models are declared *inside* the versioned schema and exposed through typealiases in
/// `Schema.swift`, so a future `SchemaV2` can copy and change them without both versions hashing
/// identically.
enum SchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }

    static var models: [any PersistentModel.Type] {
        [Asset.self, PricePoint.self, Quote.self, Scenario.self, WatchlistItem.self]
    }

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
}
