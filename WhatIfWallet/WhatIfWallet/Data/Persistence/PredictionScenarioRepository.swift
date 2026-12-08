import Foundation
import SwiftData

enum PredictionEventDeletionError: LocalizedError {
    case referencedByScenarios(count: Int)

    var errorDescription: String? {
        switch self {
        case .referencedByScenarios(let count):
            "This game is used by \(count) saved \(count == 1 ? "scenario" : "scenarios") and can't be removed."
        }
    }
}

/// CRUD for prediction scenarios and manual games over the main `ModelContext` (TRD Section 16.3.4).
@MainActor
struct PredictionScenarioRepository {
    let context: ModelContext

    /// What to save: the inputs plus the frozen calculator result.
    struct Draft {
        var teamCode: String
        var startingPrice: Double
        var amount: Double?
        var contracts: Int?
        var exitPrice: Double?
        var feeModel: FeeModel
        var userWinProbability: Double?
        var result: PredictionResult
    }

    /// Saves one scenario, or several sharing a `ladderID` when saved together from the ladder.
    @discardableResult
    func save(_ drafts: [Draft], for game: PredictionEventDTO) throws -> [PredictionScenario] {
        let event = try findOrCreateEvent(game)
        let ladderID = drafts.count > 1 ? UUID() : nil
        let scenarios = drafts.map { draft in
            let scenario = PredictionScenario(
                ladderID: ladderID, teamCode: draft.teamCode, startingPrice: draft.startingPrice,
                entryPrice: draft.result.entryPrice, inputAmount: draft.amount, inputContracts: draft.contracts,
                exitPrice: draft.exitPrice, feeModel: draft.feeModel, userWinProbability: draft.userWinProbability,
                contracts: draft.result.contracts, totalFees: draft.result.totalFees,
                totalCost: draft.result.totalCost, profitIfWin: draft.result.profitIfWin,
                lossIfLose: draft.result.lossIfLose, breakEvenProbability: draft.result.breakEvenProbability,
                profitIfSold: draft.result.profitIfSold,
                outcome: Self.outcome(for: draft.teamCode, in: event)
            )
            context.insert(scenario)
            scenario.event = event
            return scenario
        }
        try context.save()
        return scenarios
    }

    /// Adds a game typed in by hand. Starting prices are stored as locked.
    @discardableResult
    func addManualGame(homeTeam: NBATeam, awayTeam: NBATeam, startTime: Date,
                       homeStartingPrice: Double?, awayStartingPrice: Double?) throws -> PredictionEventDTO {
        let id = UUID().uuidString
        let event = PredictionEvent(
            eventKey: "\(PredictionProvider.manual.rawValue):\(id)", homeTeamCode: homeTeam.code,
            homeTeamName: homeTeam.fullName, awayTeamCode: awayTeam.code, awayTeamName: awayTeam.fullName,
            startTime: startTime, provider: .manual, providerEventID: id
        )
        context.insert(event)
        for (team, price) in [(awayTeam, awayStartingPrice), (homeTeam, homeStartingPrice)] {
            let marketID = "\(id)-\(team.code)"
            let market = PredictionMarket(
                marketKey: PredictionStore.marketKey(provider: .manual, marketID: marketID),
                providerMarketID: marketID, teamCode: team.code
            )
            market.startingPrice = price
            market.startingPriceLockedAt = price == nil ? nil : .now
            market.lastPrice = price
            context.insert(market)
            market.event = event
        }
        try context.save()
        return PredictionStore.dto(event)
    }

    /// Manual games: the user records the winner (or `nil` to void).
    func setWinner(_ teamCode: String?, eventKey: String) throws {
        guard let event = try event(eventKey: eventKey) else { return }
        PredictionStore.settle(event, winningTeamCode: teamCode)
        try context.save()
    }

    func toggleFavorite(_ scenario: PredictionScenario) throws {
        scenario.isFavorite.toggle()
        scenario.updatedAt = .now
        try context.save()
    }

    func updateNotes(_ scenario: PredictionScenario, notes: String) throws {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        scenario.notes = trimmed.isEmpty ? nil : trimmed
        scenario.updatedAt = .now
        try context.save()
    }

    func delete(_ scenario: PredictionScenario) throws {
        context.delete(scenario)
        try context.save()
    }

    /// Deletes a manual game only when no scenario references it (the `.deny` rule).
    func deleteGame(eventKey: String) throws {
        guard let event = try event(eventKey: eventKey) else { return }
        guard event.scenarios.isEmpty else {
            throw PredictionEventDeletionError.referencedByScenarios(count: event.scenarios.count)
        }
        context.delete(event)
        try context.save()
    }

    // MARK: Helpers

    func event(eventKey: String) throws -> PredictionEvent? {
        var descriptor = FetchDescriptor<PredictionEvent>(predicate: #Predicate { $0.eventKey == eventKey })
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    private func findOrCreateEvent(_ game: PredictionEventDTO) throws -> PredictionEvent {
        if let existing = try event(eventKey: game.eventKey) { return existing }
        let event = PredictionEvent(
            eventKey: game.eventKey, homeTeamCode: game.homeTeamCode, homeTeamName: game.homeTeamName,
            awayTeamCode: game.awayTeamCode, awayTeamName: game.awayTeamName, startTime: game.startTime,
            status: game.status, provider: game.provider, providerEventID: game.providerEventID, league: game.league
        )
        event.winningTeamCode = game.winningTeamCode
        context.insert(event)
        return event
    }

    /// A scenario saved after the game settled gets its outcome right away.
    private static func outcome(for teamCode: String, in event: PredictionEvent) -> PredictionOutcome {
        switch event.status {
        case .final: event.winningTeamCode == teamCode ? .won : .lost
        case .canceled: .void
        case .scheduled, .live: .pending
        }
    }
}

extension PredictionScenario {
    /// What actually happened (or would have): the early-exit profit if a sell price was set,
    /// otherwise the payout for a win or the full cost for a loss. `nil` while pending.
    var realizedProfit: Double? {
        if let profitIfSold { return profitIfSold }
        switch outcome {
        case .won: return profitIfWin
        case .lost: return lossIfLose
        case .void, .pending: return nil
        }
    }

    var teamName: String {
        if let event {
            if teamCode == event.homeTeamCode { return event.homeTeamName }
            if teamCode == event.awayTeamCode { return event.awayTeamName }
        }
        return NBATeam.team(code: teamCode)?.fullName ?? teamCode
    }

    var opponentCode: String? {
        guard let event else { return nil }
        return teamCode == event.homeTeamCode ? event.awayTeamCode : event.homeTeamCode
    }
}

extension PredictionEvent {
    var dto: PredictionEventDTO { PredictionStore.dto(self) }
}
