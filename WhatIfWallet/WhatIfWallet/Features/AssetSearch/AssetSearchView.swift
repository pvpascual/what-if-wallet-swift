import SwiftUI

/// `.searchable` asset search, grouped Stocks / Crypto, with the seed list before typing
/// and as the offline fallback (TRD Sections 5.1, 5.3 and 9.4).
struct AssetSearchView: View {
    enum Mode {
        /// Rows push Asset Detail.
        case navigate
        /// Rows call back with the chosen asset (calculator asset chip).
        case select((AssetSearchResult) -> Void)
    }

    var mode: Mode

    @Environment(\.marketData) private var marketData
    @Environment(NetworkMonitor.self) private var network
    @Environment(\.dismiss) private var dismiss

    @State private var query = ""
    @State private var outcome: MarketDataService.SearchOutcome?
    @State private var isLoading = false

    private var results: [AssetSearchResult] {
        outcome?.results ?? SeedTickers.all
    }

    var body: some View {
        List {
            if !network.isConnected || outcome?.error == .offline {
                OfflineBanner()
                    .listRowInsets(EdgeInsets())
            } else if let error = outcome?.error, outcome?.isFallback == true {
                Label(error.localizedDescription, systemImage: AppIcon.stale.rawValue)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            if isLoading && outcome == nil {
                Section {
                    ForEach(0..<6, id: \.self) { _ in
                        AssetRow(asset: AssetSearchResult(symbol: "TICK", providerID: "", name: "Loading asset name",
                                                          assetType: .stock, exchange: "EXCHANGE"))
                    }
                }
                .redacted(reason: .placeholder)
            } else {
                ForEach(AssetType.allCases) { type in
                    let group = results.filter { $0.assetType == type }
                    if !group.isEmpty {
                        Section(query.isEmpty ? "Popular \(type.pluralDisplayName)" : type.pluralDisplayName) {
                            ForEach(group) { asset in
                                row(for: asset)
                            }
                        }
                    }
                }
            }
        }
        .overlay {
            if !isLoading, !query.isEmpty, results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: "Ticker or name, e.g. AAPL or Bitcoin")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .task(id: query) {
            await search()
        }
    }

    @ViewBuilder
    private func row(for asset: AssetSearchResult) -> some View {
        switch mode {
        case .navigate:
            NavigationLink(value: AppRoute.asset(asset)) {
                AssetRow(asset: asset)
            }
        case .select(let onSelect):
            Button {
                onSelect(asset)
                dismiss()
            } label: {
                AssetRow(asset: asset)
            }
            .buttonStyle(.plain)
        }
    }

    /// Debounced via `.task(id:)`: a new query cancels the sleeping task (TRD Section 5.3).
    private func search() async {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else {
            outcome = nil
            isLoading = false
            return
        }
        do {
            try await Task.sleep(for: .milliseconds(400))
        } catch {
            return
        }
        guard let marketData else { return }
        isLoading = true
        let result = await marketData.search(query)
        guard !Task.isCancelled else { return }
        outcome = result
        isLoading = false
    }
}
