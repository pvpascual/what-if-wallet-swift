import Foundation
import SwiftData

/// History filter menu options (TRD Section 9.4).
enum ScenarioFilter: String, CaseIterable, Identifiable, Sendable {
    case all, retrospective, prospective, favorites

    var id: String { rawValue }

    var title: String {
        switch self {
        case .all: "All"
        case .retrospective: "Retrospective"
        case .prospective: "Prospective"
        case .favorites: "Favorites"
        }
    }

    func matches(typeRaw: String, isFavorite: Bool) -> Bool {
        switch self {
        case .all: true
        case .retrospective: typeRaw == ScenarioType.retrospective.rawValue
        case .prospective: typeRaw == ScenarioType.prospective.rawValue
        case .favorites: isFavorite
        }
    }

    /// Matches a scenario against this filter plus a symbol / name search (case-insensitive).
    func matches(_ scenario: Scenario, search: String) -> Bool {
        guard matches(typeRaw: scenario.scenarioTypeRaw, isFavorite: scenario.isFavorite) else {
            return false
        }
        let query = search.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return true }
        return (scenario.asset?.symbol.localizedStandardContains(query) ?? false)
            || (scenario.asset?.name.localizedStandardContains(query) ?? false)
    }
}

/// Thin CRUD over the main `ModelContext` for user edits (TRD Section 2.1).
@MainActor
struct ScenarioRepository {
    let context: ModelContext

    /// Saves a frozen retrospective result.
    @discardableResult
    func saveRetrospective(asset ref: AssetSearchResult, amount: Double?, quantity: Double?,
                           referencePoint: PricePointDTO, currentPrice: Double,
                           result: RetrospectiveResult) throws -> Scenario {
        let asset = try Asset.findOrCreate(ref, in: context)
        let scenario = Scenario(
            scenarioType: .retrospective, inputAmount: amount, inputQuantity: quantity,
            referenceDate: referencePoint.priceDate, referencePrice: referencePoint.close,
            currentPriceAtSave: currentPrice, computedValue: result.computedValue,
            gainLossAbs: result.gainLossAbs, gainLossPct: result.gainLossPct,
            cagrPct: result.cagrPct, asset: asset
        )
        context.insert(scenario)
        try context.save()
        return scenario
    }

    /// Saves a frozen prospective result.
    @discardableResult
    func saveProspective(asset ref: AssetSearchResult, amount: Double?, quantity: Double?,
                         targetPrice: Double, currentPrice: Double,
                         result: ProspectiveResult) throws -> Scenario {
        let asset = try Asset.findOrCreate(ref, in: context)
        let scenario = Scenario(
            scenarioType: .prospective, inputAmount: amount, inputQuantity: quantity,
            targetPrice: targetPrice, currentPriceAtSave: currentPrice,
            computedValue: result.projectedValue, gainLossAbs: result.gainLossAbs,
            gainLossPct: result.gainLossPct, asset: asset
        )
        context.insert(scenario)
        try context.save()
        return scenario
    }

    func toggleFavorite(_ scenario: Scenario) throws {
        scenario.isFavorite.toggle()
        scenario.updatedAt = .now
        try context.save()
    }

    func updateNotes(_ scenario: Scenario, notes: String) throws {
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        scenario.notes = trimmed.isEmpty ? nil : trimmed
        scenario.updatedAt = .now
        try context.save()
    }

    func delete(_ scenario: Scenario) throws {
        context.delete(scenario)
        try context.save()
    }
}
