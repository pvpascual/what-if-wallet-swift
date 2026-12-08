import CoreTransferable
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// One flattened prediction-scenario CSV row (TRD Section 16.3.7). Plain values so it can leave
/// the model actor.
struct PredictionCSVRow: Sendable, Equatable {
    var id: UUID
    var league: String
    var eventKey: String
    var homeTeam: String
    var awayTeam: String
    var startTime: Date?
    var teamCode: String
    var startingPrice: Double
    var entryPrice: Double
    var inputAmount: Double?
    var inputContracts: Int?
    var contracts: Int
    var feeModel: String
    var totalFees: Double
    var totalCost: Double
    var profitIfWin: Double
    var lossIfLose: Double
    var breakEvenProbability: Double
    var exitPrice: Double?
    var userWinProbability: Double?
    var outcome: String
    var isFavorite: Bool
    var notes: String?
    var createdAt: Date

    init(_ scenario: PredictionScenario) {
        id = scenario.id
        league = scenario.event?.leagueRaw ?? League.nba.rawValue
        eventKey = scenario.event?.eventKey ?? ""
        homeTeam = scenario.event?.homeTeamCode ?? ""
        awayTeam = scenario.event?.awayTeamCode ?? ""
        startTime = scenario.event?.startTime
        teamCode = scenario.teamCode
        startingPrice = scenario.startingPrice
        entryPrice = scenario.entryPrice
        inputAmount = scenario.inputAmount
        inputContracts = scenario.inputContracts
        contracts = scenario.contracts
        feeModel = scenario.feeModelRaw
        totalFees = scenario.totalFees
        totalCost = scenario.totalCost
        profitIfWin = scenario.profitIfWin
        lossIfLose = scenario.lossIfLose
        breakEvenProbability = scenario.breakEvenProbability
        exitPrice = scenario.exitPrice
        userWinProbability = scenario.userWinProbability
        outcome = scenario.outcomeRaw
        isFavorite = scenario.isFavorite
        notes = scenario.notes
        createdAt = scenario.createdAt
    }
}

/// Separate export type from Scenario CSV, since prediction rows are a different record kind.
enum PredictionCSVExporter {
    static let columns = [
        "id", "league", "eventKey", "homeTeam", "awayTeam", "startTime", "teamCode", "startingPrice",
        "entryPrice", "inputAmount", "inputContracts", "contracts", "feeModel", "totalFees", "totalCost",
        "profitIfWin", "lossIfLose", "breakEvenProbability", "exitPrice", "userWinProbability", "outcome",
        "isFavorite", "notes", "createdAt",
    ]

    static func csv(for rows: [PredictionCSVRow]) -> String {
        var lines = [columns.joined(separator: ",")]
        for row in rows {
            let fields: [String?] = [
                row.id.uuidString, row.league, row.eventKey, row.homeTeam, row.awayTeam,
                row.startTime?.formatted(.iso8601), row.teamCode, String(row.startingPrice),
                String(row.entryPrice), row.inputAmount.map { String($0) }, row.inputContracts.map { String($0) },
                String(row.contracts), row.feeModel, String(row.totalFees), String(row.totalCost),
                String(row.profitIfWin), String(row.lossIfLose), String(row.breakEvenProbability),
                row.exitPrice.map { String($0) }, row.userWinProbability.map { String($0) }, row.outcome,
                row.isFavorite ? "true" : "false", row.notes, row.createdAt.formatted(.iso8601),
            ]
            lines.append(fields.map(CSVExporter.escape).joined(separator: ","))
        }
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    static var fileName: String { "whatifwallet_predictions_\(DateUtils.fileStamp()).csv" }
}

/// Shareable prediction-scenario CSV, generated lazily when the user picks a destination.
struct PredictionCSVDocument: Transferable {
    let container: ModelContainer

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { document in
            let rows = try await BackupService(modelContainer: document.container).predictionCSVRows()
            let data = Data(PredictionCSVExporter.csv(for: rows).utf8)
            return SentTransferredFile(try CSVExporter.writeTemporaryFile(named: PredictionCSVExporter.fileName, data: data))
        }
    }
}
