import Foundation
import SwiftData

/// JSON backup export and restore, plus CSV row fetches, off the main thread (TRD Section 7.2).
@ModelActor
actor BackupService {
    enum RestoreStrategy: Sendable {
        /// Wipe scenarios and watchlist, then insert the backup's contents.
        case replaceAll
        /// Insert alongside existing data; colliding ids get new UUIDs, watched symbols are skipped.
        case merge
    }

    struct RestoreSummary: Sendable, Equatable {
        var scenarios = 0
        var watchlistItems = 0
        var assets = 0
        var predictionScenarios = 0
        var skipped = 0

        var message: String {
            var text = "Restored \(scenarios) \(scenarios == 1 ? "scenario" : "scenarios") and "
                + "\(watchlistItems) watchlist \(watchlistItems == 1 ? "item" : "items")."
            if predictionScenarios > 0 {
                text += " Also restored \(predictionScenarios) prediction \(predictionScenarios == 1 ? "scenario" : "scenarios")."
            }
            if skipped > 0 { text += " \(skipped) duplicate or unlinked \(skipped == 1 ? "entry was" : "entries were") skipped." }
            return text
        }
    }

    // MARK: Export

    func makeBackup(settings: SettingsDTO, appVersion: String) throws -> BackupFile {
        let scenarios = try modelContext.fetch(FetchDescriptor<Scenario>(sortBy: [SortDescriptor(\.createdAt)]))
        let watchlist = try modelContext.fetch(FetchDescriptor<WatchlistItem>(sortBy: [SortDescriptor(\.sortOrder)]))

        // Only assets that user data references; cached-only assets aren't user data.
        var assets: [String: Asset] = [:]
        for asset in scenarios.compactMap(\.asset) + watchlist.compactMap(\.asset) {
            assets[asset.symbol] = asset
        }

        var data = BackupData(
            assets: assets.values.sorted { $0.symbol < $1.symbol }.map {
                AssetDTO(symbol: $0.symbol, providerID: $0.providerID, name: $0.name,
                         assetType: $0.assetType, exchange: $0.exchange, currency: $0.currency)
            },
            scenarios: scenarios.compactMap { scenario in
                guard let symbol = scenario.asset?.symbol else { return nil }
                return ScenarioDTO(
                    id: scenario.id, symbol: symbol, scenarioType: scenario.scenarioType,
                    inputAmount: scenario.inputAmount, inputQuantity: scenario.inputQuantity,
                    referenceDate: scenario.referenceDate, referencePrice: scenario.referencePrice,
                    targetPrice: scenario.targetPrice, currentPriceAtSave: scenario.currentPriceAtSave,
                    computedValue: scenario.computedValue, gainLossAbs: scenario.gainLossAbs,
                    gainLossPct: scenario.gainLossPct, cagrPct: scenario.cagrPct,
                    isFavorite: scenario.isFavorite, notes: scenario.notes,
                    createdAt: scenario.createdAt, updatedAt: scenario.updatedAt
                )
            },
            watchlist: watchlist.compactMap { item in
                guard let symbol = item.asset?.symbol else { return nil }
                return WatchlistDTO(symbol: symbol, sortOrder: item.sortOrder, addedAt: item.addedAt)
            },
            settings: settings
        )
        let predictionScenarios = try modelContext.fetch(
            FetchDescriptor<PredictionScenario>(sortBy: [SortDescriptor(\.createdAt)])
        )
        if !predictionScenarios.isEmpty {
            // Only games that saved scenarios reference; `PredictionMarket` is a cache.
            var events: [String: PredictionEvent] = [:]
            for event in predictionScenarios.compactMap(\.event) { events[event.eventKey] = event }
            data.predictionEvents = events.values.sorted { $0.startTime < $1.startTime }.map(Self.backupDTO)
            data.predictionScenarios = predictionScenarios.compactMap(Self.backupDTO)
        }
        return BackupFile(backupFormatVersion: BackupFile.currentFormatVersion, appVersion: appVersion,
                          exportedAt: .now, data: data)
    }

    func predictionCSVRows() throws -> [PredictionCSVRow] {
        try modelContext.fetch(FetchDescriptor<PredictionScenario>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)]))
            .map(PredictionCSVRow.init)
    }

    private static func backupDTO(_ event: PredictionEvent) -> PredictionEventBackupDTO {
        PredictionEventBackupDTO(
            eventKey: event.eventKey, league: event.leagueRaw, homeTeamCode: event.homeTeamCode,
            homeTeamName: event.homeTeamName, awayTeamCode: event.awayTeamCode, awayTeamName: event.awayTeamName,
            startTime: event.startTime, status: event.statusRaw, winningTeamCode: event.winningTeamCode,
            provider: event.providerRaw, providerEventID: event.providerEventID
        )
    }

    private static func backupDTO(_ scenario: PredictionScenario) -> PredictionScenarioBackupDTO? {
        guard let eventKey = scenario.event?.eventKey else { return nil }
        return PredictionScenarioBackupDTO(
            id: scenario.id, eventKey: eventKey, ladderID: scenario.ladderID, teamCode: scenario.teamCode,
            startingPrice: scenario.startingPrice, entryPrice: scenario.entryPrice,
            inputAmount: scenario.inputAmount, inputContracts: scenario.inputContracts,
            exitPrice: scenario.exitPrice, feeModel: scenario.feeModelRaw,
            userWinProbability: scenario.userWinProbability, contracts: scenario.contracts,
            totalFees: scenario.totalFees, totalCost: scenario.totalCost, profitIfWin: scenario.profitIfWin,
            lossIfLose: scenario.lossIfLose, breakEvenProbability: scenario.breakEvenProbability,
            profitIfSold: scenario.profitIfSold, outcome: scenario.outcomeRaw, isFavorite: scenario.isFavorite,
            notes: scenario.notes, createdAt: scenario.createdAt, updatedAt: scenario.updatedAt
        )
    }

    /// Restores Phase IV data inside the caller's transaction (TRD Section 16.3.7).
    private func restorePredictions(_ data: BackupData, strategy: RestoreStrategy, summary: inout RestoreSummary) throws {
        if strategy == .replaceAll {
            for scenario in try modelContext.fetch(FetchDescriptor<PredictionScenario>()) {
                modelContext.delete(scenario)
            }
        }
        guard let scenarioDTOs = data.predictionScenarios, !scenarioDTOs.isEmpty else { return }

        // Upsert games first so scenarios can link by event key.
        var events = Dictionary(
            try modelContext.fetch(FetchDescriptor<PredictionEvent>()).map { ($0.eventKey, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        for dto in data.predictionEvents ?? [] {
            if let existing = events[dto.eventKey] {
                // Keep a local result if the backup predates settlement.
                if existing.winningTeamCode == nil, let winner = dto.winningTeamCode {
                    existing.winningTeamCode = winner
                    existing.statusRaw = dto.status
                }
            } else {
                let event = PredictionEvent(
                    eventKey: dto.eventKey, homeTeamCode: dto.homeTeamCode, homeTeamName: dto.homeTeamName,
                    awayTeamCode: dto.awayTeamCode, awayTeamName: dto.awayTeamName, startTime: dto.startTime,
                    status: PredictionEventStatus(rawValue: dto.status) ?? .scheduled,
                    provider: PredictionProvider(rawValue: dto.provider) ?? .manual,
                    providerEventID: dto.providerEventID, league: League(rawValue: dto.league) ?? .nba
                )
                event.winningTeamCode = dto.winningTeamCode
                modelContext.insert(event)
                events[dto.eventKey] = event
            }
        }

        let existingIDs: Set<UUID> = strategy == .replaceAll
            ? []
            : Set(try modelContext.fetch(FetchDescriptor<PredictionScenario>()).map(\.id))
        for dto in scenarioDTOs {
            guard let event = events[dto.eventKey] else {
                summary.skipped += 1
                continue
            }
            let scenario = PredictionScenario(
                id: existingIDs.contains(dto.id) ? UUID() : dto.id, ladderID: dto.ladderID,
                teamCode: dto.teamCode, startingPrice: dto.startingPrice, entryPrice: dto.entryPrice,
                inputAmount: dto.inputAmount, inputContracts: dto.inputContracts, exitPrice: dto.exitPrice,
                feeModel: FeeModel(rawValue: dto.feeModel) ?? .robinhood,
                userWinProbability: dto.userWinProbability, contracts: dto.contracts, totalFees: dto.totalFees,
                totalCost: dto.totalCost, profitIfWin: dto.profitIfWin, lossIfLose: dto.lossIfLose,
                breakEvenProbability: dto.breakEvenProbability, profitIfSold: dto.profitIfSold,
                outcome: PredictionOutcome(rawValue: dto.outcome) ?? .pending, isFavorite: dto.isFavorite,
                notes: dto.notes, createdAt: dto.createdAt, updatedAt: dto.updatedAt ?? dto.createdAt
            )
            modelContext.insert(scenario)
            scenario.event = event
            summary.predictionScenarios += 1
        }
    }

    func csvRows(filter: ScenarioFilter, search: String) throws -> [ScenarioCSVRow] {
        let scenarios = try modelContext.fetch(
            FetchDescriptor<Scenario>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        )
        return scenarios.filter { filter.matches($0, search: search) }.map(ScenarioCSVRow.init)
    }

    // MARK: Restore

    /// Restores `file` in a single all-or-nothing transaction (TRD Section 7.2.4).
    /// Cached prices and quotes are left untouched. Settings are applied by the caller.
    func restore(_ file: BackupFile, strategy: RestoreStrategy) throws -> RestoreSummary {
        modelContext.autosaveEnabled = false
        var summary = RestoreSummary()

        do {
            try modelContext.transaction {
                if strategy == .replaceAll {
                    // Delete row by row; batch delete(model:) can fail on to-one inverses.
                    for scenario in try modelContext.fetch(FetchDescriptor<Scenario>()) {
                        modelContext.delete(scenario)
                    }
                    for item in try modelContext.fetch(FetchDescriptor<WatchlistItem>()) {
                        item.asset?.watchlistItem = nil
                        modelContext.delete(item)
                    }
                }

                // Upsert assets first so scenarios and watchlist entries can link by symbol.
                var assets = Dictionary(
                    try modelContext.fetch(FetchDescriptor<Asset>()).map { ($0.symbol, $0) },
                    uniquingKeysWith: { first, _ in first }
                )
                for dto in file.data.assets {
                    if let existing = assets[dto.symbol] {
                        existing.name = dto.name
                        existing.assetType = dto.assetType
                        existing.exchange = dto.exchange ?? existing.exchange
                        if let providerID = dto.providerID { existing.providerID = providerID }
                        if let currency = dto.currency { existing.currency = currency }
                    } else {
                        // v1.2 files have no providerID; the symbol is the best available key.
                        let asset = Asset(symbol: dto.symbol, providerID: dto.providerID ?? dto.symbol,
                                          name: dto.name, assetType: dto.assetType,
                                          exchange: dto.exchange, currency: dto.currency ?? "USD")
                        modelContext.insert(asset)
                        assets[dto.symbol] = asset
                        summary.assets += 1
                    }
                }

                // After Replace All nothing local remains, so only Merge needs collision checks.
                let existingIDs: Set<UUID> = strategy == .replaceAll
                    ? []
                    : Set(try modelContext.fetch(FetchDescriptor<Scenario>()).map(\.id))
                for dto in file.data.scenarios {
                    guard let asset = assets[dto.symbol] else {
                        summary.skipped += 1
                        continue
                    }
                    let id = existingIDs.contains(dto.id) ? UUID() : dto.id
                    let scenario = Scenario(
                        id: id, scenarioType: dto.scenarioType, inputAmount: dto.inputAmount,
                        inputQuantity: dto.inputQuantity, referenceDate: dto.referenceDate,
                        referencePrice: dto.referencePrice, targetPrice: dto.targetPrice,
                        currentPriceAtSave: dto.currentPriceAtSave, computedValue: dto.computedValue,
                        gainLossAbs: dto.gainLossAbs, gainLossPct: dto.gainLossPct, cagrPct: dto.cagrPct,
                        isFavorite: dto.isFavorite, notes: dto.notes, createdAt: dto.createdAt,
                        updatedAt: dto.updatedAt ?? dto.createdAt
                    )
                    modelContext.insert(scenario)
                    scenario.asset = asset
                    summary.scenarios += 1
                }

                let currentItems = strategy == .replaceAll
                    ? []
                    : try modelContext.fetch(FetchDescriptor<WatchlistItem>())
                var watched = Set(currentItems.compactMap { $0.asset?.symbol })
                var nextOrder = (currentItems.map(\.sortOrder).max() ?? -1) + 1
                for dto in file.data.watchlist.sorted(by: { $0.sortOrder < $1.sortOrder }) {
                    guard let asset = assets[dto.symbol], !watched.contains(dto.symbol) else {
                        summary.skipped += 1
                        continue
                    }
                    let order = strategy == .replaceAll ? dto.sortOrder : nextOrder
                    let item = WatchlistItem(sortOrder: order, addedAt: dto.addedAt ?? .now)
                    modelContext.insert(item)
                    item.asset = asset
                    watched.insert(dto.symbol)
                    nextOrder = max(nextOrder, order) + 1
                    summary.watchlistItems += 1
                }

                try restorePredictions(file.data, strategy: strategy, summary: &summary)
            }
        } catch {
            modelContext.rollback()
            throw error
        }
        return summary
    }
}
