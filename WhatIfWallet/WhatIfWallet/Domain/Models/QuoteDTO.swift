import Foundation

/// Latest price for an asset, in the shape every provider decodes into (TRD Section 5.2).
struct QuoteDTO: Codable, Sendable, Hashable {
    var currentPrice: Double
    var dailyChangeAbs: Double?
    var dailyChangePct: Double?
    var lastUpdated: Date

    /// True when this value came from the cache after a failed or rate-limited fetch (TRD 5.3).
    var isFromStaleCache: Bool = false

    init(currentPrice: Double, dailyChangeAbs: Double? = nil, dailyChangePct: Double? = nil,
         lastUpdated: Date = .now, isFromStaleCache: Bool = false) {
        self.currentPrice = currentPrice
        self.dailyChangeAbs = dailyChangeAbs
        self.dailyChangePct = dailyChangePct
        self.lastUpdated = lastUpdated
        self.isFromStaleCache = isFromStaleCache
    }

    /// Quotes older than an hour get the stale warning badge (TRD Section 5.4).
    func isStale(now: Date = .now) -> Bool {
        isFromStaleCache || now.timeIntervalSince(lastUpdated) > 3_600
    }
}
