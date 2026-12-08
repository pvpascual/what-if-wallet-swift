import Foundation

/// One daily price, in the shape every provider decodes into (TRD Section 5.2).
struct PricePointDTO: Codable, Sendable, Hashable, Identifiable {
    /// Start of day, UTC.
    var priceDate: Date
    var close: Double
    var open: Double?
    var high: Double?
    var low: Double?
    var volume: Double?
    var isIntraday: Bool = false

    var id: Date { priceDate }

    init(priceDate: Date, close: Double, open: Double? = nil, high: Double? = nil,
         low: Double? = nil, volume: Double? = nil, isIntraday: Bool = false) {
        self.priceDate = DateUtils.startOfDayUTC(priceDate)
        self.close = close
        self.open = open
        self.high = high
        self.low = low
        self.volume = volume
        self.isIntraday = isIntraday
    }
}
