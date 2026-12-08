import Foundation

/// Bundled offline search fallback, loaded from `Resources/SeedTickers.json` (TRD Section 5.1).
enum SeedTickers {
    static let all: [AssetSearchResult] = {
        guard let url = Bundle.main.url(forResource: "SeedTickers", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let items = try? JSONDecoder().decode([AssetSearchResult].self, from: data) else {
            return []
        }
        return items
    }()

    /// Seed entries whose ticker or name contains `query` (case-insensitive), ticker prefix matches first.
    static func matching(_ query: String, type: AssetType?, in items: [AssetSearchResult] = all) -> [AssetSearchResult] {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items.filter { type == nil || $0.assetType == type } }
        return items
            .filter { type == nil || $0.assetType == type }
            .filter { $0.symbol.localizedStandardContains(query) || $0.name.localizedStandardContains(query) }
            .sorted { lhs, rhs in
                let lhsPrefix = lhs.symbol.lowercased().hasPrefix(query.lowercased())
                let rhsPrefix = rhs.symbol.lowercased().hasPrefix(query.lowercased())
                return lhsPrefix && !rhsPrefix
            }
    }
}
