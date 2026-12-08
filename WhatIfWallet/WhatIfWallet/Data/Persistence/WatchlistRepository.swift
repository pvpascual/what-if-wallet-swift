import Foundation
import SwiftData
import SwiftUI

/// Thin CRUD over the main `ModelContext` for the watchlist (TRD Section 2.1).
@MainActor
struct WatchlistRepository {
    let context: ModelContext

    func isWatched(symbol: String) throws -> Bool {
        try item(symbol: symbol) != nil
    }

    func add(_ ref: AssetSearchResult) throws {
        guard try item(symbol: ref.symbol) == nil else { return }
        let asset = try Asset.findOrCreate(ref, in: context)
        let items = try context.fetch(FetchDescriptor<WatchlistItem>())
        let nextOrder = (items.map(\.sortOrder).max() ?? -1) + 1
        let item = WatchlistItem(sortOrder: nextOrder)
        context.insert(item)
        item.asset = asset
        try context.save()
    }

    func remove(symbol: String) throws {
        guard let item = try item(symbol: symbol) else { return }
        try remove(item)
    }

    func remove(_ item: WatchlistItem) throws {
        item.asset?.watchlistItem = nil
        context.delete(item)
        try context.save()
    }

    /// Applies a `List.onMove` reorder to items already sorted by `sortOrder`.
    func move(_ items: [WatchlistItem], from source: IndexSet, to destination: Int) throws {
        var reordered = items
        reordered.move(fromOffsets: source, toOffset: destination)
        for (index, item) in reordered.enumerated() where item.sortOrder != index {
            item.sortOrder = index
        }
        try context.save()
    }

    private func item(symbol: String) throws -> WatchlistItem? {
        var descriptor = FetchDescriptor<WatchlistItem>(
            predicate: #Predicate { $0.asset?.symbol == symbol }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }
}
