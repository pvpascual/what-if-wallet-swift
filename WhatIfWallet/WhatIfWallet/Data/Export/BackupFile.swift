import Foundation

/// Versioned JSON backup format, identical to v1.2's (TRD Section 7.2.2).
struct BackupFile: Codable, Sendable, Equatable {
    static let currentFormatVersion = 1

    var backupFormatVersion: Int
    var appVersion: String
    var exportedAt: Date
    var data: BackupData

    /// "This backup has 42 scenarios, 12 watchlist items, from Sep 6, 2026".
    var summary: String {
        let scenarios = data.scenarios.count
        let watchlist = data.watchlist.count
        let predictions = data.predictionScenarios?.count ?? 0
        let predictionText = predictions > 0
            ? "\(predictions) prediction \(predictions == 1 ? "scenario" : "scenarios"), "
            : ""
        return "This backup has \(scenarios) \(scenarios == 1 ? "scenario" : "scenarios"), "
            + predictionText
            + "\(watchlist) watchlist \(watchlist == 1 ? "item" : "items"), "
            + "from \(exportedAt.formatted(date: .abbreviated, time: .omitted))."
    }
}

struct BackupData: Codable, Sendable, Equatable {
    var assets: [AssetDTO]
    var scenarios: [ScenarioDTO]
    // `savedSearches` (Phase II) and `comparisons` (Phase III) are added as optional arrays when
    // those features ship, so v1 files keep decoding. Unknown keys are ignored when decoding.
    var watchlist: [WatchlistDTO]
    var settings: SettingsDTO
    /// Phase IV — games referenced by saved prediction scenarios. Optional so older files decode.
    var predictionEvents: [PredictionEventBackupDTO]? = nil
    /// Phase IV — optional so older files decode (TRD Section 16.3.7).
    var predictionScenarios: [PredictionScenarioBackupDTO]? = nil
}

struct PredictionEventBackupDTO: Codable, Sendable, Equatable {
    var eventKey: String
    var league: String
    var homeTeamCode: String
    var homeTeamName: String
    var awayTeamCode: String
    var awayTeamName: String
    var startTime: Date
    var status: String
    var winningTeamCode: String?
    var provider: String
    var providerEventID: String?
}

struct PredictionScenarioBackupDTO: Codable, Sendable, Equatable {
    var id: UUID
    var eventKey: String
    var ladderID: UUID?
    var teamCode: String
    var startingPrice: Double
    var entryPrice: Double
    var inputAmount: Double?
    var inputContracts: Int?
    var exitPrice: Double?
    var feeModel: String
    var userWinProbability: Double?
    var contracts: Int
    var totalFees: Double
    var totalCost: Double
    var profitIfWin: Double
    var lossIfLose: Double
    var breakEvenProbability: Double
    var profitIfSold: Double?
    var outcome: String
    var isFavorite: Bool
    var notes: String?
    var createdAt: Date
    var updatedAt: Date?
}

struct AssetDTO: Codable, Sendable, Equatable {
    var symbol: String
    /// Optional so v1.2 files decode (TRD Section 7.2.2).
    var providerID: String?
    var name: String
    var assetType: AssetType
    var exchange: String?
    var currency: String?
}

struct ScenarioDTO: Codable, Sendable, Equatable {
    var id: UUID
    var symbol: String
    var scenarioType: ScenarioType
    var inputAmount: Double?
    var inputQuantity: Double?
    var referenceDate: Date?
    var referencePrice: Double?
    var targetPrice: Double?
    var currentPriceAtSave: Double
    var computedValue: Double
    var gainLossAbs: Double
    var gainLossPct: Double
    var cagrPct: Double?
    var isFavorite: Bool
    var notes: String?
    var createdAt: Date
    var updatedAt: Date?
}

struct WatchlistDTO: Codable, Sendable, Equatable {
    var symbol: String
    var sortOrder: Int
    var addedAt: Date?
}

/// Maps to UserDefaults keys per TRD Section 4.3: `theme` → `theme`, `currency` → `currencyCode`.
struct SettingsDTO: Codable, Sendable, Equatable {
    var theme: String?
    var currency: String?
    /// Phase IV settings (TRD Section 16.3.5); missing in older files.
    var predictionFeeModel: String? = nil
    var predictionProvider: String? = nil
}

// MARK: - Coding

extension BackupFile {
    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(.iso8601))
        }
        return encoder
    }

    /// Reads full ISO 8601 timestamps (with or without fractional seconds) and the date-only
    /// strings (`2015-01-01`) that v1.2 used for `referenceDate`.
    static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let string = try container.decode(String.self)
            if let date = parseDate(string) { return date }
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unrecognized date: \(string)")
        }
        return decoder
    }

    static func parseDate(_ string: String) -> Date? {
        if let date = try? Date.ISO8601FormatStyle().parse(string) { return date }
        if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(string) { return date }
        return DateUtils.date(fromDayString: string)
    }

    func encoded() throws -> Data {
        try Self.encoder().encode(self)
    }

    enum ValidationError: LocalizedError {
        case invalidFile
        case unsupportedVersion(Int)

        var errorDescription: String? {
            switch self {
            case .invalidFile:
                "This doesn't look like a valid WhatIfWallet backup."
            case .unsupportedVersion(let version):
                "This backup was made by a newer version of WhatIfWallet (format \(version)). Update the app to restore it."
            }
        }
    }

    /// Decodes and validates `backupFormatVersion` (TRD Section 7.2.4).
    static func decode(_ data: Data) throws -> BackupFile {
        let file: BackupFile
        do {
            file = try decoder().decode(BackupFile.self, from: data)
        } catch {
            throw ValidationError.invalidFile
        }
        guard file.backupFormatVersion >= 1 else { throw ValidationError.invalidFile }
        guard file.backupFormatVersion <= currentFormatVersion else {
            throw ValidationError.unsupportedVersion(file.backupFormatVersion)
        }
        return file
    }

    static var fileName: String { "whatifwallet_backup_\(DateUtils.fileStamp()).json" }
}
