import CoreTransferable
import Foundation
import SwiftData
import UniformTypeIdentifiers

/// One flattened CSV row (TRD Section 7.1). Plain values so it can leave the model actor.
struct ScenarioCSVRow: Sendable, Equatable {
    var id: UUID
    var symbol: String
    var assetName: String
    var scenarioType: String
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

    init(_ scenario: Scenario) {
        id = scenario.id
        symbol = scenario.asset?.symbol ?? ""
        assetName = scenario.asset?.name ?? ""
        scenarioType = scenario.scenarioTypeRaw
        inputAmount = scenario.inputAmount
        inputQuantity = scenario.inputQuantity
        referenceDate = scenario.referenceDate
        referencePrice = scenario.referencePrice
        targetPrice = scenario.targetPrice
        currentPriceAtSave = scenario.currentPriceAtSave
        computedValue = scenario.computedValue
        gainLossAbs = scenario.gainLossAbs
        gainLossPct = scenario.gainLossPct
        cagrPct = scenario.cagrPct
        isFavorite = scenario.isFavorite
        notes = scenario.notes
        createdAt = scenario.createdAt
    }
}

/// Hand-written RFC 4180 CSV encoder — no dependency (TRD Section 7.1).
enum CSVExporter {
    static let columns = [
        "id", "symbol", "assetName", "scenarioType", "inputAmount", "inputQuantity", "referenceDate",
        "referencePrice", "targetPrice", "currentPriceAtSave", "computedValue", "gainLossAbs",
        "gainLossPct", "cagrPct", "isFavorite", "notes", "createdAt",
    ]

    static func csv(for rows: [ScenarioCSVRow]) -> String {
        var lines = [columns.joined(separator: ",")]
        for row in rows {
            let fields: [String?] = [
                row.id.uuidString, row.symbol, row.assetName, row.scenarioType,
                number(row.inputAmount), number(row.inputQuantity), date(row.referenceDate),
                number(row.referencePrice), number(row.targetPrice), number(row.currentPriceAtSave),
                number(row.computedValue), number(row.gainLossAbs), number(row.gainLossPct),
                number(row.cagrPct), row.isFavorite ? "true" : "false", row.notes, date(row.createdAt),
            ]
            lines.append(fields.map(escape).joined(separator: ","))
        }
        // RFC 4180 uses CRLF line breaks.
        return lines.joined(separator: "\r\n") + "\r\n"
    }

    /// Quotes a field containing a comma, double quote, CR or LF, doubling inner quotes.
    /// `nil` becomes an empty field.
    static func escape(_ field: String?) -> String {
        guard let field else { return "" }
        guard field.contains(where: { $0 == "," || $0 == "\"" || $0 == "\r" || $0 == "\n" }) else {
            return field
        }
        return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private static func number(_ value: Double?) -> String? {
        value.map { String($0) }
    }

    private static func date(_ value: Date?) -> String? {
        value.map { $0.formatted(.iso8601) }
    }

    static var fileName: String { "whatifwallet_export_\(DateUtils.fileStamp()).csv" }

    /// Writes `contents` to a uniquely named file in the temporary directory.
    static func writeTemporaryFile(named name: String, data: Data) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: name)
        try data.write(to: url, options: .atomic)
        return url
    }
}

/// Shareable CSV export. The file is generated lazily, only when the user picks a destination.
struct CSVDocument: Transferable {
    let container: ModelContainer
    var filter: ScenarioFilter = .all
    var search: String = ""

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .commaSeparatedText) { document in
            let rows = try await BackupService(modelContainer: document.container)
                .csvRows(filter: document.filter, search: document.search)
            let data = Data(CSVExporter.csv(for: rows).utf8)
            return SentTransferredFile(try CSVExporter.writeTemporaryFile(named: CSVExporter.fileName, data: data))
        }
    }
}

/// Shareable JSON backup (TRD Section 7.2.3). Generated lazily when the user picks a destination;
/// `lastBackupAt` is recorded then, since iOS doesn't report whether the share completed.
struct BackupDocument: Transferable {
    let container: ModelContainer

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .json) { document in
            let file = try await BackupService(modelContainer: document.container)
                .makeBackup(settings: AppSettings.currentSettingsDTO(), appVersion: AppSettings.appVersion)
            let url = try CSVExporter.writeTemporaryFile(named: BackupFile.fileName, data: try file.encoded())
            UserDefaults.standard.set(Date.now.timeIntervalSince1970, forKey: AppSettings.Key.lastBackupAt)
            return SentTransferredFile(url)
        }
    }
}
