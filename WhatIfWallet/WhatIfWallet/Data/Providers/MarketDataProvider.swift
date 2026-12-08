import Foundation

/// The only market data API the rest of the app talks to (TRD Section 5.2).
///
/// Methods take the full `AssetSearchResult` rather than a bare symbol string so each provider
/// can pick the lookup key it needs: CoinGecko uses `providerID` ("bitcoin"), while
/// ticker-based APIs (CryptoCompare, Twelve Data, …) use `symbol`.
protocol MarketDataProvider: Sendable {
    /// Short name used in logs and attribution.
    var name: String { get }

    func searchAssets(_ query: String, type: AssetType?) async throws -> [AssetSearchResult]
    func currentQuote(for asset: AssetSearchResult) async throws -> QuoteDTO
    /// The close on `date`, or the most recent earlier trading day's close (TRD 5.1.2).
    func historicalPrice(for asset: AssetSearchResult, on date: Date) async throws -> PricePointDTO
    func historicalSeries(for asset: AssetSearchResult, from: Date, to: Date) async throws -> [PricePointDTO]
}

/// Reads an API key from Info.plist (populated from `Secrets.xcconfig`, TRD Section 5.5), falling
/// back to a gitignored `Secrets.plist` bundled with the app. Neither is ever committed.
enum APIKeys {
    static func value(for key: String, bundle: Bundle = .main) -> String? {
        clean(bundle.object(forInfoDictionaryKey: key) as? String)
            ?? clean(localSecrets(in: bundle)[key] as? String)
    }

    /// An unset build variable can come through empty or as the literal "$(KEY)".
    private static func clean(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty, !trimmed.hasPrefix("$(") else { return nil }
        return trimmed
    }

    /// Contents of `Resources/Secrets.plist`, or empty when the file isn't present.
    private static func localSecrets(in bundle: Bundle) -> [String: Any] {
        guard let url = bundle.url(forResource: "Secrets", withExtension: "plist"),
              let dictionary = NSDictionary(contentsOf: url) as? [String: Any] else { return [:] }
        return dictionary
    }

    static var finnhub: String? { value(for: "FINNHUB_API_KEY") }
    static var twelveData: String? { value(for: "TWELVE_DATA_API_KEY") }
    static var alphaVantage: String? { value(for: "ALPHA_VANTAGE_API_KEY") }
    static var cryptoCompare: String? { value(for: "CRYPTOCOMPARE_API_KEY") }
}
