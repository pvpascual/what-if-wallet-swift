import SwiftData
import SwiftUI

/// Starred assets with price and daily change; reorder, swipe to remove, pull to refresh
/// (TRD Section 9.4).
struct WatchlistView: View {
    @Query(sort: \WatchlistItem.sortOrder) private var items: [WatchlistItem]
    @Environment(\.modelContext) private var context
    @Environment(\.marketData) private var marketData
    @Environment(NetworkMonitor.self) private var network

    @State private var quotes: [String: QuoteDTO] = [:]
    @State private var failures: [String: MarketDataError] = [:]
    @State private var errorMessage: String?

    var body: some View {
        Group {
            if items.isEmpty {
                ContentUnavailableView {
                    // Placeholder illustration (ASSET_MANIFEST.md: empty-states/watchlist-empty).
                    Label("Nothing on your watchlist", systemImage: AppIcon.watchlist.rawValue)
                } description: {
                    Text("Star an asset to follow its price here.")
                } actions: {
                    NavigationLink(value: AppRoute.search) {
                        Text("Search assets")
                    }
                    .primaryActionStyle()
                }
            } else {
                List {
                    if !network.isConnected {
                        OfflineBanner()
                            .listRowInsets(EdgeInsets())
                    }
                    ForEach(items) { item in
                        if let asset = item.asset {
                            NavigationLink(value: AppRoute.asset(asset.searchResult)) {
                                WatchlistRow(asset: asset.searchResult, quote: quotes[asset.symbol],
                                             failure: failures[asset.symbol])
                            }
                        }
                    }
                    .onMove { source, destination in
                        perform { try WatchlistRepository(context: context).move(items, from: source, to: destination) }
                    }
                    .onDelete { offsets in
                        let doomed = offsets.map { items[$0] }
                        perform {
                            let repository = WatchlistRepository(context: context)
                            for item in doomed { try repository.remove(item) }
                        }
                    }
                }
                .refreshable { await loadQuotes(force: true) }
                .toolbar { EditButton() }
            }
        }
        .navigationTitle("Watchlist")
        .task(id: items.compactMap { $0.asset?.symbol }) {
            await loadQuotes(force: false)
        }
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    /// Fetches quotes concurrently; the router's rate limiter keeps this within free-tier budgets.
    private func loadQuotes(force: Bool) async {
        guard let marketData else { return }
        let assets = items.compactMap { $0.asset?.searchResult }
        await withTaskGroup(of: (String, Result<QuoteDTO, MarketDataError>).self) { group in
            for asset in assets {
                group.addTask {
                    do {
                        return (asset.symbol, .success(try await marketData.quote(for: asset, forceRefresh: force)))
                    } catch {
                        return (asset.symbol, .failure(MarketDataError.from(error)))
                    }
                }
            }
            for await (symbol, result) in group {
                switch result {
                case .success(let quote):
                    quotes[symbol] = quote
                    failures[symbol] = nil
                case .failure(let error):
                    failures[symbol] = error
                }
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct WatchlistRow: View {
    var asset: AssetSearchResult
    var quote: QuoteDTO?
    var failure: MarketDataError?

    var body: some View {
        HStack(spacing: 12) {
            AssetBadge(asset: asset)
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.symbol).font(.headline)
                Text(asset.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                if let quote {
                    HStack(spacing: 4) {
                        if quote.isStale() {
                            AppIcon.stale.image
                                .font(.caption)
                                .foregroundStyle(AppColor.accentGold)
                                .accessibilityLabel("Data may be outdated")
                        }
                        Text(CurrencyFormat.money(quote.currentPrice, code: asset.currency))
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                    }
                    if let pct = quote.dailyChangePct {
                        GainLossLabel(percent: pct, font: .caption)
                    }
                } else if let failure {
                    Text(failure == .notConfigured ? "Needs API key" : "Unavailable")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("$000.00").redacted(reason: .placeholder)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
