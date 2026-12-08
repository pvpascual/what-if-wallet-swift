import Foundation
import SwiftData
import Testing
@testable import WhatIfWallet

/// Persistence tests against an in-memory container (TRD Sections 4.2, 7.2 and 11).
@MainActor
struct PersistenceTests {
    private let apple = AssetSearchResult(symbol: "AAPL", providerID: "AAPL", name: "Apple Inc.",
                                          assetType: .stock, exchange: "NASDAQ")
    private let bitcoin = AssetSearchResult(symbol: "BTC", providerID: "bitcoin", name: "Bitcoin", assetType: .crypto)

    private func makeContainer() throws -> ModelContainer {
        try StoreFactory.makeContainer(inMemory: true)
    }

    @discardableResult
    private func saveScenario(_ asset: AssetSearchResult, in context: ModelContext, amount: Double = 100) throws -> Scenario {
        let result = RetrospectiveCalculator.calculate(amount: amount, quantity: nil, referencePrice: 10,
                                                       currentPrice: 20, referenceDate: .distantPast)
        return try ScenarioRepository(context: context).saveRetrospective(
            asset: asset, amount: amount, quantity: nil,
            referencePoint: PricePointDTO(priceDate: .now.addingTimeInterval(-86_400 * 400), close: 10),
            currentPrice: 20, result: result
        )
    }

    // MARK: Model rules

    @Test func uniqueSymbolUpsertsAssets() throws {
        let context = ModelContext(try makeContainer())
        context.insert(Asset(symbol: "AAPL", providerID: "AAPL", name: "Apple", assetType: .stock))
        try context.save()
        context.insert(Asset(symbol: "AAPL", providerID: "AAPL", name: "Apple Inc.", assetType: .stock))
        try context.save()

        let assets = try context.fetch(FetchDescriptor<Asset>())
        #expect(assets.count == 1)
        #expect(assets.first?.name == "Apple Inc.")
    }

    @Test func findOrCreateReusesExistingAsset() throws {
        let context = ModelContext(try makeContainer())
        let first = try Asset.findOrCreate(apple, in: context)
        let second = try Asset.findOrCreate(apple, in: context)
        #expect(first === second)
        #expect(try context.fetchCount(FetchDescriptor<Asset>()) == 1)
    }

    @Test func deletingAssetCascadesToPricesQuoteAndWatchlist() async throws {
        let container = try makeContainer()
        let store = MarketDataStore(modelContainer: container)
        try await store.savePrices([PricePointDTO(priceDate: .distantPast, close: 1)], for: bitcoin)
        try await store.saveQuote(QuoteDTO(currentPrice: 2), for: bitcoin)

        let context = ModelContext(container)
        try WatchlistRepository(context: context).add(bitcoin)
        let asset = try #require(try context.fetch(FetchDescriptor<Asset>()).first)
        context.delete(asset)
        try context.save()

        #expect(try context.fetchCount(FetchDescriptor<PricePoint>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Quote>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<WatchlistItem>()) == 0)
    }

    @Test func deletingAssetIsDeniedWhileScenariosReferenceIt() throws {
        let context = ModelContext(try makeContainer())
        try saveScenario(apple, in: context)
        let asset = try #require(try context.fetch(FetchDescriptor<Asset>()).first)

        // SwiftData doesn't reliably enforce `.deny` on save, so the app-level guard does.
        #expect(throws: AssetDeletionError.self) { try Asset.delete(asset, in: context) }
        #expect(try context.fetchCount(FetchDescriptor<Asset>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<Scenario>()) == 1)
    }

    @Test func unreferencedAssetCanBeDeleted() throws {
        let context = ModelContext(try makeContainer())
        let asset = try Asset.findOrCreate(apple, in: context)
        try context.save()
        try Asset.delete(asset, in: context)
        #expect(try context.fetchCount(FetchDescriptor<Asset>()) == 0)
    }

    // MARK: Cache

    @Test func priceCacheUpsertsAndServesWeekendFromFriday() async throws {
        let store = MarketDataStore(modelContainer: try makeContainer())
        let friday = try #require(DateUtils.date(fromDayString: "2015-01-02"))
        let saturday = try #require(DateUtils.date(fromDayString: "2015-01-03"))

        try await store.savePrices([PricePointDTO(priceDate: friday, close: 100)], for: apple)
        try await store.savePrices([PricePointDTO(priceDate: friday, close: 101)], for: apple)

        let series = try await store.cachedSeries(symbol: "AAPL", from: friday, to: saturday)
        #expect(series.count == 1)
        #expect(series.first?.close == 101)

        let weekend = try await store.cachedPrice(symbol: "AAPL", on: saturday, assetType: .stock)
        #expect(weekend?.priceDate == friday)
        // Crypto trades every day, so the weekend rule doesn't apply.
        #expect(try await store.cachedPrice(symbol: "AAPL", on: saturday, assetType: .crypto) == nil)
    }

    @Test func quoteUpdatesInPlace() async throws {
        let container = try makeContainer()
        let store = MarketDataStore(modelContainer: container)
        try await store.saveQuote(QuoteDTO(currentPrice: 1), for: bitcoin)
        try await store.saveQuote(QuoteDTO(currentPrice: 2), for: bitcoin)

        #expect(try await store.cachedQuote(symbol: "BTC")?.currentPrice == 2)
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<Quote>()) == 1)
    }

    @Test func clearPriceCacheKeepsUserData() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try saveScenario(bitcoin, in: context)
        let store = MarketDataStore(modelContainer: container)
        try await store.savePrices([PricePointDTO(priceDate: .distantPast, close: 1)], for: bitcoin)
        try await store.saveQuote(QuoteDTO(currentPrice: 2), for: bitcoin)

        try await store.clearPriceCache()

        let check = ModelContext(container)
        #expect(try check.fetchCount(FetchDescriptor<PricePoint>()) == 0)
        #expect(try check.fetchCount(FetchDescriptor<Quote>()) == 0)
        #expect(try check.fetchCount(FetchDescriptor<Scenario>()) == 1)
    }

    // MARK: Watchlist

    @Test func watchlistAddIsIdempotentAndReorders() throws {
        let context = ModelContext(try makeContainer())
        let repository = WatchlistRepository(context: context)
        try repository.add(apple)
        try repository.add(bitcoin)
        try repository.add(apple)

        var items = try context.fetch(FetchDescriptor<WatchlistItem>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(items.map { $0.asset?.symbol } == ["AAPL", "BTC"])

        try repository.move(items, from: IndexSet(integer: 1), to: 0)
        items = try context.fetch(FetchDescriptor<WatchlistItem>(sortBy: [SortDescriptor(\.sortOrder)]))
        #expect(items.map { $0.asset?.symbol } == ["BTC", "AAPL"])

        try repository.remove(symbol: "BTC")
        #expect(try !repository.isWatched(symbol: "BTC"))
        #expect(try repository.isWatched(symbol: "AAPL"))
    }

    // MARK: Backup

    @Test func backupEncodeDecodeRoundTrip() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let scenario = try saveScenario(apple, in: context)
        scenario.notes = "Comma, \"quotes\"\nand newline"
        try context.save()
        try WatchlistRepository(context: context).add(bitcoin)

        let file = try await BackupService(modelContainer: container)
            .makeBackup(settings: SettingsDTO(theme: "dark", currency: "USD"), appVersion: "1.0")
        let decoded = try BackupFile.decode(try file.encoded())

        #expect(decoded.backupFormatVersion == 1)
        #expect(decoded.data.assets.map(\.symbol).sorted() == ["AAPL", "BTC"])
        #expect(decoded.data.scenarios.count == 1)
        #expect(decoded.data.scenarios.first?.id == scenario.id)
        #expect(decoded.data.scenarios.first?.notes == scenario.notes)
        #expect(decoded.data.watchlist.map(\.symbol) == ["BTC"])
        #expect(decoded.data.settings.theme == "dark")
        // ISO 8601 drops sub-second precision.
        #expect(abs((decoded.data.scenarios.first?.createdAt ?? .distantPast).timeIntervalSince(scenario.createdAt)) < 1)
    }

    @Test func decodeRejectsInvalidAndFutureFiles() throws {
        #expect(throws: BackupFile.ValidationError.self) { try BackupFile.decode(Data("{}".utf8)) }
        let future = """
        {"backupFormatVersion": 99, "appVersion": "9.0", "exportedAt": "2030-01-01T00:00:00Z",
         "data": {"assets": [], "scenarios": [], "watchlist": [], "settings": {}}}
        """
        #expect(throws: BackupFile.ValidationError.self) { try BackupFile.decode(Data(future.utf8)) }
    }

    @Test func decodesV12StyleFileWithoutProviderIDAndDateOnlyReferenceDate() async throws {
        let json = """
        {"backupFormatVersion": 1, "appVersion": "1.0.0", "exportedAt": "2026-09-06T18:32:00Z",
         "data": {
           "assets": [{"symbol": "AAPL", "name": "Apple Inc.", "assetType": "stock", "exchange": "NASDAQ", "currency": "USD"}],
           "scenarios": [{"id": "6F9619FF-8B86-D011-B42D-00C04FC964FF", "symbol": "AAPL", "scenarioType": "retrospective",
                          "inputAmount": 1000, "referenceDate": "2015-01-02", "referencePrice": 27.33,
                          "currentPriceAtSave": 230, "computedValue": 8415.6, "gainLossAbs": 7415.6,
                          "gainLossPct": 741.56, "isFavorite": true, "createdAt": "2026-09-01T10:00:00Z"}],
           "savedSearches": [],
           "watchlist": [{"symbol": "AAPL", "sortOrder": 0}],
           "settings": {"theme": "dark", "currency": "USD", "unknownKey": "ignored"}
         }}
        """
        let file = try BackupFile.decode(Data(json.utf8))
        #expect(file.data.assets.first?.providerID == nil)
        #expect(file.data.scenarios.first.map { DateUtils.dayString($0.referenceDate ?? .distantPast) } == "2015-01-02")

        let container = try makeContainer()
        let summary = try await BackupService(modelContainer: container).restore(file, strategy: .replaceAll)
        #expect(summary.scenarios == 1)
        #expect(summary.watchlistItems == 1)
        let asset = try #require(try ModelContext(container).fetch(FetchDescriptor<Asset>()).first)
        #expect(asset.providerID == "AAPL")
    }

    @Test func replaceAllSwapsLocalDataForBackup() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let backedUp = try saveScenario(apple, in: context)
        try WatchlistRepository(context: context).add(apple)
        let service = BackupService(modelContainer: container)
        let file = try await service.makeBackup(settings: SettingsDTO(), appVersion: "1.0")

        // New local data after the backup, which Replace All should remove.
        try saveScenario(bitcoin, in: context)
        try WatchlistRepository(context: context).add(bitcoin)

        let summary = try await service.restore(file, strategy: .replaceAll)
        #expect(summary.scenarios == 1)

        let check = ModelContext(container)
        let scenarios = try check.fetch(FetchDescriptor<Scenario>())
        #expect(scenarios.map(\.id) == [backedUp.id])
        #expect(scenarios.first?.asset?.symbol == "AAPL")
        let watched = try check.fetch(FetchDescriptor<WatchlistItem>()).compactMap { $0.asset?.symbol }
        #expect(watched == ["AAPL"])
    }

    @Test func mergeKeepsBothAndRegeneratesCollidingIDs() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        let original = try saveScenario(apple, in: context)
        try WatchlistRepository(context: context).add(apple)
        let service = BackupService(modelContainer: container)
        let file = try await service.makeBackup(settings: SettingsDTO(), appVersion: "1.0")

        let summary = try await service.restore(file, strategy: .merge)
        #expect(summary.scenarios == 1)
        #expect(summary.watchlistItems == 0)
        #expect(summary.skipped == 1) // AAPL is already on the watchlist.

        let check = ModelContext(container)
        let ids = try check.fetch(FetchDescriptor<Scenario>()).map(\.id)
        #expect(ids.count == 2)
        #expect(Set(ids).count == 2)
        #expect(ids.contains(original.id))
        #expect(try check.fetchCount(FetchDescriptor<WatchlistItem>()) == 1)
    }

    @Test func csvRowsRespectFilterAndSearch() async throws {
        let container = try makeContainer()
        let context = ModelContext(container)
        try saveScenario(apple, in: context)
        let favorite = try saveScenario(bitcoin, in: context)
        try ScenarioRepository(context: context).toggleFavorite(favorite)

        let service = BackupService(modelContainer: container)
        #expect(try await service.csvRows(filter: .all, search: "").count == 2)
        #expect(try await service.csvRows(filter: .favorites, search: "").map(\.symbol) == ["BTC"])
        #expect(try await service.csvRows(filter: .all, search: "apple").map(\.symbol) == ["AAPL"])

        let csv = CSVExporter.csv(for: try await service.csvRows(filter: .all, search: ""))
        #expect(csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }.count == 3)
    }
}
