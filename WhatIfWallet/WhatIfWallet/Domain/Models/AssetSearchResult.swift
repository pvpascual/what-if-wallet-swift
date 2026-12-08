import Foundation

/// A plain, `Sendable` description of an asset (TRD Section 5.2).
///
/// Besides search results, this is the asset reference passed to providers: each provider picks
/// the key it needs (`providerID` for CoinGecko's coin ids, `symbol` for ticker-based APIs).
struct AssetSearchResult: Codable, Sendable, Hashable, Identifiable {
    var symbol: String
    var providerID: String
    var name: String
    var assetType: AssetType
    var exchange: String?
    var currency: String = "USD"

    var id: String { "\(assetType.rawValue):\(providerID)" }

    init(symbol: String, providerID: String, name: String, assetType: AssetType,
         exchange: String? = nil, currency: String = "USD") {
        self.symbol = symbol
        self.providerID = providerID
        self.name = name
        self.assetType = assetType
        self.exchange = exchange
        self.currency = currency
    }
}
