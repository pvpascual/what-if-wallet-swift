import Foundation
import SwiftData

/// Background price / quote cache (TRD Sections 2.1 and 5.3).
///
/// Only `Sendable` DTOs cross this actor's boundary — never `@Model` objects.
@ModelActor
actor MarketDataStore {
    /// Current quotes are reused for this long before refetching.
    static let quoteTTL: TimeInterval = 15 * 60

    // MARK: Quotes

    /// The cached quote, regardless of age. Callers decide freshness with `quoteTTL`.
    func cachedQuote(symbol: String) throws -> QuoteDTO? {
        guard let quote = try asset(symbol: symbol)?.quote else { return nil }
        return QuoteDTO(currentPrice: quote.currentPrice, dailyChangeAbs: quote.dailyChangeAbs,
                        dailyChangePct: quote.dailyChangePct, lastUpdated: quote.lastUpdated)
    }

    /// Updates the asset's quote in place (assigning a new `Quote` would orphan the old row).
    func saveQuote(_ dto: QuoteDTO, for ref: AssetSearchResult) throws {
        let asset = try Asset.findOrCreate(ref, in: modelContext)
        if let quote = asset.quote {
            quote.currentPrice = dto.currentPrice
            quote.dailyChangeAbs = dto.dailyChangeAbs
            quote.dailyChangePct = dto.dailyChangePct
            quote.lastUpdated = dto.lastUpdated
        } else {
            let quote = Quote(currentPrice: dto.currentPrice, dailyChangeAbs: dto.dailyChangeAbs,
                              dailyChangePct: dto.dailyChangePct, lastUpdated: dto.lastUpdated)
            modelContext.insert(quote)
            asset.quote = quote
        }
        try modelContext.save()
    }

    // MARK: Historical prices

    /// The cached close for `date`. For stocks on weekends, accepts the preceding Friday's close
    /// (TRD Section 5.1.2). Today's price is never served from here — it isn't final yet.
    func cachedPrice(symbol: String, on date: Date, assetType: AssetType) throws -> PricePointDTO? {
        let day = DateUtils.startOfDayUTC(date)
        guard day < DateUtils.startOfDayUTC(.now) else { return nil }

        let earliest: Date
        if assetType == .stock, DateUtils.isWeekend(day) {
            earliest = DateUtils.addingDays(-2, to: day)
        } else {
            earliest = day
        }
        var descriptor = FetchDescriptor<PricePoint>(
            predicate: #Predicate { $0.symbol == symbol && $0.priceDate >= earliest && $0.priceDate <= day },
            sortBy: [SortDescriptor(\.priceDate, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first.map(Self.dto)
    }

    func cachedSeries(symbol: String, from start: Date, to end: Date) throws -> [PricePointDTO] {
        let lower = DateUtils.startOfDayUTC(start)
        let descriptor = FetchDescriptor<PricePoint>(
            predicate: #Predicate { $0.symbol == symbol && $0.priceDate >= lower && $0.priceDate <= end },
            sortBy: [SortDescriptor(\.priceDate)]
        )
        return try modelContext.fetch(descriptor).map(Self.dto)
    }

    /// Upserts daily prices. Existing rows in the range are updated rather than re-inserted.
    func savePrices(_ points: [PricePointDTO], for ref: AssetSearchResult) throws {
        guard let first = points.map(\.priceDate).min(),
              let last = points.map(\.priceDate).max() else { return }
        let asset = try Asset.findOrCreate(ref, in: modelContext)
        let symbol = ref.symbol
        let existing = try modelContext.fetch(FetchDescriptor<PricePoint>(
            predicate: #Predicate { $0.symbol == symbol && $0.priceDate >= first && $0.priceDate <= last }
        ))
        var byDate = Dictionary(existing.map { ($0.priceDate, $0) }, uniquingKeysWith: { lhs, _ in lhs })
        let now = Date.now

        for point in points {
            if let row = byDate[point.priceDate] {
                row.close = point.close
                row.open = point.open
                row.high = point.high
                row.low = point.low
                row.volume = point.volume
                row.isIntraday = point.isIntraday
                row.fetchedAt = now
            } else {
                let row = PricePoint(symbol: symbol, priceDate: point.priceDate, close: point.close,
                                     open: point.open, high: point.high, low: point.low,
                                     volume: point.volume, isIntraday: point.isIntraday)
                modelContext.insert(row)
                row.asset = asset
                byDate[point.priceDate] = row
            }
        }
        try modelContext.save()
    }

    /// Settings › Clear price cache. Removes cached prices and quotes; user data is untouched.
    func clearPriceCache() throws {
        for point in try modelContext.fetch(FetchDescriptor<PricePoint>()) {
            modelContext.delete(point)
        }
        for quote in try modelContext.fetch(FetchDescriptor<Quote>()) {
            modelContext.delete(quote)
        }
        try modelContext.save()
    }

    // MARK: Helpers

    private func asset(symbol: String) throws -> Asset? {
        var descriptor = FetchDescriptor<Asset>(predicate: #Predicate { $0.symbol == symbol })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private static func dto(_ point: PricePoint) -> PricePointDTO {
        PricePointDTO(priceDate: point.priceDate, close: point.close, open: point.open,
                      high: point.high, low: point.low, volume: point.volume,
                      isIntraday: point.isIntraday)
    }
}
