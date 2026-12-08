import Foundation
import SwiftData

// The rest of the app only uses these names, pointed at the latest schema. SchemaV2 is Phase IV
// (prediction markets), which shipped first; later phases take the next free version
// (TRD Section 16.3.4).
typealias Asset = SchemaV2.Asset
typealias PricePoint = SchemaV2.PricePoint
typealias Quote = SchemaV2.Quote
typealias Scenario = SchemaV2.Scenario
typealias WatchlistItem = SchemaV2.WatchlistItem
typealias PredictionEvent = SchemaV2.PredictionEvent
typealias PredictionMarket = SchemaV2.PredictionMarket
typealias PredictionScenario = SchemaV2.PredictionScenario

/// The schema the app currently opens.
typealias CurrentSchema = SchemaV2

enum WhatIfWalletMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [SchemaV1.self, SchemaV2.self] }
    static var stages: [MigrationStage] { [migrateV1toV2] }

    /// V2 only adds the prediction models, so no custom mapping is needed.
    static let migrateV1toV2 = MigrationStage.lightweight(fromVersion: SchemaV1.self, toVersion: SchemaV2.self)
}

/// Builds the app's container explicitly, because `.modelContainer(for:)` can't take a migration plan.
enum StoreFactory {
    static func makeContainer(inMemory: Bool = false) throws -> ModelContainer {
        let schema = Schema(versionedSchema: CurrentSchema.self)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)
        return try ModelContainer(for: schema, migrationPlan: WhatIfWalletMigrationPlan.self,
                                  configurations: config)
    }

    /// Deletes the on-disk store (and its SQLite sidecar files). Used only by Store Recovery
    /// after the user confirms a reset (TRD Section 5.4).
    static func deleteStoreFiles() throws {
        let url = ModelConfiguration(schema: Schema(versionedSchema: CurrentSchema.self)).url
        let fileManager = FileManager.default
        for suffix in ["", "-shm", "-wal"] {
            let fileURL = URL(fileURLWithPath: url.path() + suffix)
            if fileManager.fileExists(atPath: fileURL.path()) {
                try fileManager.removeItem(at: fileURL)
            }
        }
    }
}

enum AssetDeletionError: LocalizedError {
    case referencedByScenarios(count: Int)

    var errorDescription: String? {
        switch self {
        case .referencedByScenarios(let count):
            "This asset is used by \(count) saved \(count == 1 ? "scenario" : "scenarios") and can't be removed."
        }
    }
}

extension Asset {
    /// Deletes an asset only when no scenario references it. SwiftData doesn't reliably reject
    /// `.deny` deletes on save, so the rule from TRD Section 4.2 is enforced here as well.
    static func delete(_ asset: Asset, in context: ModelContext) throws {
        guard asset.scenarios.isEmpty else {
            throw AssetDeletionError.referencedByScenarios(count: asset.scenarios.count)
        }
        context.delete(asset)
        try context.save()
    }

    var searchResult: AssetSearchResult {
        AssetSearchResult(symbol: symbol, providerID: providerID, name: name,
                          assetType: assetType, exchange: exchange, currency: currency)
    }

    /// Returns the stored asset for `ref.symbol`, inserting it if needed.
    static func findOrCreate(_ ref: AssetSearchResult, in context: ModelContext) throws -> Asset {
        let symbol = ref.symbol
        var descriptor = FetchDescriptor<Asset>(predicate: #Predicate { $0.symbol == symbol })
        descriptor.fetchLimit = 1
        if let existing = try context.fetch(descriptor).first {
            return existing
        }
        let asset = Asset(symbol: ref.symbol, providerID: ref.providerID, name: ref.name,
                          assetType: ref.assetType, exchange: ref.exchange, currency: ref.currency)
        context.insert(asset)
        return asset
    }
}
