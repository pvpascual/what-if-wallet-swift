import Foundation
import SwiftData

/// Background cache for prediction-market games and prices, plus settlement updates
/// (TRD Section 16.3.2). Only `Sendable` DTOs cross this actor's boundary.
@ModelActor
actor PredictionStore {
    static let gamesTTL: TimeInterval = 30 * 60
    static let preGameQuoteTTL: TimeInterval = 5 * 60
    static let liveQuoteTTL: TimeInterval = 15

    // MARK: Games

    /// Cached games (provider and manual) starting in `from...to`, plus any unsettled game that
    /// started within the last 6 hours (still live), soonest first.
    func cachedGames(from: Date, to: Date) throws -> [PredictionEventDTO] {
        let lower = from.addingTimeInterval(-6 * 3_600)
        let descriptor = FetchDescriptor<PredictionEvent>(
            predicate: #Predicate { $0.startTime >= lower && $0.startTime <= to },
            sortBy: [SortDescriptor(\.startTime)]
        )
        return try modelContext.fetch(descriptor).map(Self.dto)
    }

    func cachedGame(eventKey: String) throws -> PredictionEventDTO? {
        try event(eventKey: eventKey).map(Self.dto)
    }

    /// When provider games were last refreshed, or `nil` if never.
    func lastGamesRefresh() throws -> Date? {
        let manual = PredictionProvider.manual.rawValue
        var descriptor = FetchDescriptor<PredictionEvent>(
            predicate: #Predicate { $0.providerRaw != manual },
            sortBy: [SortDescriptor(\.lastUpdated, order: .reverse)]
        )
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first?.lastUpdated
    }

    /// Upserts games and their markets. Starting prices track the live price until tip-off,
    /// then stay locked (TRD Section 16.3.1).
    func saveGames(_ games: [PredictionEventDTO], now: Date = .now) throws {
        for dto in games {
            let event = try findOrCreate(dto)
            // A provider can report a game as scheduled for a while after it has settled
            // locally; never move a final game backwards.
            if event.status != .final { event.status = dto.status }
            event.startTime = dto.startTime
            event.lastUpdated = now
            for quote in dto.markets {
                try upsert(quote, in: event, now: now)
            }
        }
        try modelContext.save()
    }

    func saveQuote(_ quote: ContractQuoteDTO, eventKey: String, now: Date = .now) throws {
        guard let event = try event(eventKey: eventKey) else { return }
        try upsert(quote, in: event, now: now)
        try modelContext.save()
    }

    /// Records the price at tip-off once it's known from price history.
    func lockStartingPrice(_ price: Double, marketKey: String) throws {
        guard let market = try market(marketKey: marketKey) else { return }
        market.startingPrice = price
        market.startingPriceLockedAt = .now
        try modelContext.save()
    }

    // MARK: Settlement

    /// Provider games that have started but aren't final yet.
    func gamesAwaitingSettlement(now: Date = .now) throws -> [PredictionEventDTO] {
        let final = PredictionEventStatus.final.rawValue
        let canceled = PredictionEventStatus.canceled.rawValue
        let manual = PredictionProvider.manual.rawValue
        let descriptor = FetchDescriptor<PredictionEvent>(
            predicate: #Predicate {
                $0.startTime <= now && $0.statusRaw != final && $0.statusRaw != canceled && $0.providerRaw != manual
            }
        )
        return try modelContext.fetch(descriptor).map(Self.dto)
    }

    /// Marks the game final and updates its scenarios' outcomes. Returns how many scenarios changed.
    @discardableResult
    func applySettlement(_ settlement: SettlementDTO, eventKey: String) throws -> Int {
        guard let event = try event(eventKey: eventKey) else { return 0 }
        let changed = Self.settle(event, winningTeamCode: settlement.winningTeamCode)
        try modelContext.save()
        return changed
    }

    /// Shared with manual "Set winner": marks `event` final (or canceled when voided) and sets
    /// each scenario's outcome. Returns the number of scenarios updated.
    @discardableResult
    nonisolated static func settle(_ event: PredictionEvent, winningTeamCode: String?) -> Int {
        event.winningTeamCode = winningTeamCode
        event.status = winningTeamCode == nil ? .canceled : .final
        event.lastUpdated = .now
        for scenario in event.scenarios {
            scenario.outcome = winningTeamCode == nil ? .void : scenario.teamCode == winningTeamCode ? .won : .lost
            scenario.updatedAt = .now
        }
        return event.scenarios.count
    }

    // MARK: Cache

    /// Settings › Clear price cache: removes cached contract prices and any game that no saved
    /// scenario references (TRD Section 16.3.4).
    func clearCache() throws {
        for event in try modelContext.fetch(FetchDescriptor<PredictionEvent>()) where event.scenarios.isEmpty {
            modelContext.delete(event)
        }
        for market in try modelContext.fetch(FetchDescriptor<PredictionMarket>()) where market.event?.scenarios.isEmpty == false {
            market.lastPrice = nil
            market.yesBid = nil
            market.yesAsk = nil
            market.lastUpdated = .distantPast
        }
        try modelContext.save()
    }

    // MARK: Helpers

    private func findOrCreate(_ dto: PredictionEventDTO) throws -> PredictionEvent {
        if let existing = try event(eventKey: dto.eventKey) { return existing }
        let event = PredictionEvent(
            eventKey: dto.eventKey, homeTeamCode: dto.homeTeamCode, homeTeamName: dto.homeTeamName,
            awayTeamCode: dto.awayTeamCode, awayTeamName: dto.awayTeamName, startTime: dto.startTime,
            status: dto.status, provider: dto.provider, providerEventID: dto.providerEventID, league: dto.league
        )
        modelContext.insert(event)
        return event
    }

    private func upsert(_ quote: ContractQuoteDTO, in event: PredictionEvent, now: Date) throws {
        let key = Self.marketKey(provider: event.provider, marketID: quote.marketID)
        let market: PredictionMarket
        if let existing = try self.market(marketKey: key) {
            market = existing
        } else {
            market = PredictionMarket(marketKey: key, providerMarketID: quote.marketID, teamCode: quote.teamCode)
            modelContext.insert(market)
            market.event = event
        }
        market.lastPrice = quote.lastPrice ?? market.lastPrice
        market.yesBid = quote.yesBid
        market.yesAsk = quote.yesAsk
        market.lastUpdated = quote.lastUpdated
        // Before tip-off, the starting price is simply the current price.
        if event.startTime > now, let price = quote.displayPrice {
            market.startingPrice = price
        }
    }

    private func event(eventKey: String) throws -> PredictionEvent? {
        var descriptor = FetchDescriptor<PredictionEvent>(predicate: #Predicate { $0.eventKey == eventKey })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func market(marketKey: String) throws -> PredictionMarket? {
        var descriptor = FetchDescriptor<PredictionMarket>(predicate: #Predicate { $0.marketKey == marketKey })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    nonisolated static func marketKey(provider: PredictionProvider, marketID: String) -> String {
        "\(provider.rawValue):\(marketID)"
    }

    nonisolated static func dto(_ event: PredictionEvent) -> PredictionEventDTO {
        PredictionEventDTO(
            provider: event.provider,
            providerEventID: event.providerEventID ?? event.eventKey,
            league: event.league,
            homeTeamCode: event.homeTeamCode, homeTeamName: event.homeTeamName,
            awayTeamCode: event.awayTeamCode, awayTeamName: event.awayTeamName,
            startTime: event.startTime, status: event.status,
            markets: event.markets
                .sorted { ($0.teamCode == event.awayTeamCode ? 0 : 1) < ($1.teamCode == event.awayTeamCode ? 0 : 1) }
                .map { market in
                    ContractQuoteDTO(marketID: market.providerMarketID, teamCode: market.teamCode,
                                     lastPrice: market.lastPrice, yesBid: market.yesBid, yesAsk: market.yesAsk,
                                     lastUpdated: market.lastUpdated, startingPrice: market.startingPrice,
                                     isStartingPriceLocked: market.startingPriceLockedAt != nil)
                },
            winningTeamCode: event.winningTeamCode
        )
    }
}
