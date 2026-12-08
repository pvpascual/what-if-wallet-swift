import Foundation

/// Leagues with prediction-market game contracts (TRD Section 16.3). NBA only for Phase IV.
enum League: String, Codable, Sendable, CaseIterable {
    case nba

    var title: String { "NBA" }
}

enum PredictionEventStatus: String, Codable, Sendable {
    case scheduled, live, final, canceled

    var title: String {
        switch self {
        case .scheduled: "Scheduled"
        case .live: "Live"
        case .final: "Final"
        case .canceled: "Canceled"
        }
    }
}

/// What happened to a saved prediction scenario once its game settled.
enum PredictionOutcome: String, Codable, Sendable, CaseIterable, Identifiable {
    case pending, won, lost, void

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pending: "Pending"
        case .won: "Won"
        case .lost: "Lost"
        case .void: "Void"
        }
    }
}

/// Where a game's prices came from. Shown as "Source: …" so users know prices may differ
/// from what they see in Robinhood (TRD Section 16.3.1).
enum PredictionProvider: String, Codable, Sendable, CaseIterable, Identifiable {
    case kalshi, polymarket, manual

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kalshi: "Kalshi"
        case .polymarket: "Polymarket"
        case .manual: "Entered manually"
        }
    }
}

/// A game (event) with one "Team wins" contract per side.
struct PredictionEventDTO: Sendable, Equatable, Hashable {
    var provider: PredictionProvider
    /// e.g. "KXNBAGAME-26OCT27PORLAL" (Kalshi) or a Gamma event id (Polymarket).
    var providerEventID: String
    var league: League = .nba
    var homeTeamCode: String
    var homeTeamName: String
    var awayTeamCode: String
    var awayTeamName: String
    /// Scheduled tip-off.
    var startTime: Date
    var status: PredictionEventStatus
    var markets: [ContractQuoteDTO]
    var winningTeamCode: String?

    var eventKey: String { "\(provider.rawValue):\(providerEventID)" }

    var hasStarted: Bool { startTime <= .now || status == .live || status == .final }

    func market(for teamCode: String) -> ContractQuoteDTO? {
        markets.first { $0.teamCode == teamCode }
    }

    func teamName(_ code: String) -> String {
        code == homeTeamCode ? homeTeamName : code == awayTeamCode ? awayTeamName : code
    }

    /// "LAL @ POR"-style matchup label (away @ home).
    var matchup: String { "\(awayTeamCode) @ \(homeTeamCode)" }
}

/// Latest prices for one team's "wins" contract, in dollars from 0 to 1.
struct ContractQuoteDTO: Sendable, Equatable, Hashable {
    /// Kalshi market ticker or Polymarket CLOB token id.
    var marketID: String
    var teamCode: String
    var lastPrice: Double?
    var yesBid: Double?
    var yesAsk: Double?
    var lastUpdated: Date = .now
    /// Price at tip-off once known. Before tip-off the cache stores the latest pre-game price
    /// here; after tip-off it's locked (TRD Section 16.3.1).
    var startingPrice: Double?
    var isStartingPriceLocked = false
    /// True when served from the cache after a failed refresh.
    var isFromStaleCache = false

    /// Best single number to show: last trade, else bid/ask midpoint.
    var displayPrice: Double? {
        if let lastPrice, lastPrice > 0 { return lastPrice }
        if let yesBid, let yesAsk, yesBid > 0, yesAsk > 0 { return (yesBid + yesAsk) / 2 }
        return yesAsk ?? yesBid
    }
}

struct ContractPricePointDTO: Sendable, Equatable, Hashable {
    var time: Date
    var price: Double
}

/// A settled game. `winningTeamCode` is `nil` when the market was voided (e.g. canceled game).
struct SettlementDTO: Sendable, Equatable {
    var winningTeamCode: String?
}
