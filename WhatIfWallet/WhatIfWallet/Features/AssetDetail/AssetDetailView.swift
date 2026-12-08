import SwiftData
import SwiftUI

/// Price, daily change, chart with range picker, watch star and calculator entry points
/// (TRD Section 9.4).
struct AssetDetailView: View {
    let asset: AssetSearchResult

    enum ChartRange: String, CaseIterable, Identifiable {
        case oneMonth = "1M", sixMonths = "6M", oneYear = "1Y", fiveYears = "5Y", max = "Max"
        var id: String { rawValue }

        func startDate(from now: Date = .now) -> Date {
            let calendar = Calendar.current
            switch self {
            case .oneMonth: return calendar.date(byAdding: .month, value: -1, to: now) ?? now
            case .sixMonths: return calendar.date(byAdding: .month, value: -6, to: now) ?? now
            case .oneYear: return calendar.date(byAdding: .year, value: -1, to: now) ?? now
            case .fiveYears: return calendar.date(byAdding: .year, value: -5, to: now) ?? now
            case .max: return ScenarioViewModel.earliestReferenceDate
            }
        }
    }

    @Environment(\.marketData) private var marketData
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Query private var watchlist: [WatchlistItem]

    @State private var quote: QuoteDTO?
    @State private var quoteError: MarketDataError?
    @State private var range: ChartRange = .oneYear
    @State private var series: [PricePointDTO] = []
    @State private var seriesIsStale = false
    @State private var seriesError: MarketDataError?
    @State private var isLoadingSeries = false
    @State private var watchToggleCount = 0

    private var isWatched: Bool {
        watchlist.contains { $0.asset?.symbol == asset.symbol }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                chartSection
                calculatorButtons
                attribution
            }
            .padding()
        }
        .background(AppColor.backgroundPrimary)
        .navigationTitle(asset.symbol)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: toggleWatch) {
                    (isWatched ? AppIcon.watchlistActive : AppIcon.watchlist).image
                        // A constant value under Reduce Motion means the bounce never triggers.
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : watchToggleCount)
                        .foregroundStyle(isWatched ? AppColor.accentGold : Color.accentColor)
                }
                .accessibilityLabel(isWatched ? "Remove from watchlist" : "Add to watchlist")
                .sensoryFeedback(.impact(weight: .light), trigger: watchToggleCount)
            }
        }
        .refreshable {
            await loadQuote(force: true)
            await loadSeries()
        }
        .task { await loadQuote(force: false) }
        .task(id: range) { await loadSeries() }
    }

    // MARK: Sections

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                AssetBadge(asset: asset, size: 32)
                VStack(alignment: .leading, spacing: 0) {
                    Text(asset.name).font(.headline)
                    Text([asset.assetType.displayName, asset.exchange].compactMap(\.self).joined(separator: " · "))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let quote {
                Text(CurrencyFormat.money(quote.currentPrice, code: asset.currency))
                    .font(AppFont.price)
                    .monospacedDigit()
                    .contentTransition(.numericText(value: quote.currentPrice))
                if quote.dailyChangeAbs != nil || quote.dailyChangePct != nil {
                    GainLossLabel(amount: quote.dailyChangeAbs, percent: quote.dailyChangePct,
                                  currencyCode: asset.currency)
                }
                LastUpdatedLabel(date: quote.lastUpdated, isStale: quote.isStale())
            } else if let quoteError {
                Label(quoteError.localizedDescription, systemImage: AppIcon.stale.rawValue)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Button("Retry") { Task { await loadQuote(force: true) } }
                    .secondaryActionStyle()
            } else {
                Text("$000.00")
                    .font(AppFont.price)
                    .redacted(reason: .placeholder)
            }
        }
    }

    private var chartSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Range", selection: $range) {
                ForEach(ChartRange.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)

            Group {
                if isLoadingSeries && series.isEmpty {
                    ChartSkeleton()
                } else if let seriesError, series.isEmpty {
                    ContentUnavailableView {
                        Label("Chart unavailable", systemImage: AppIcon.chart.rawValue)
                    } description: {
                        Text(seriesError.localizedDescription)
                    } actions: {
                        Button("Retry") { Task { await loadSeries() } }
                    }
                } else {
                    PriceChart(points: series, currencyCode: asset.currency)
                }
            }
            .frame(height: 240)

            if seriesIsStale {
                Label("Showing saved prices — data may be outdated", systemImage: AppIcon.stale.rawValue)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(.background, in: .rect(cornerRadius: 20))
    }

    private var calculatorButtons: some View {
        VStack(spacing: 12) {
            NavigationLink(value: AppRoute.calculator(CalculatorRequest(type: .retrospective, asset: asset))) {
                Label(ScenarioType.retrospective.question, systemImage: AppIcon.retrospective.rawValue)
                    .frame(maxWidth: .infinity)
            }
            .primaryActionStyle()
            .controlSize(.large)

            NavigationLink(value: AppRoute.calculator(CalculatorRequest(type: .prospective, asset: asset))) {
                Label(ScenarioType.prospective.question, systemImage: AppIcon.prospective.rawValue)
                    .frame(maxWidth: .infinity)
            }
            .secondaryActionStyle()
            .controlSize(.large)
        }
    }

    private var attribution: some View {
        Text(asset.assetType == .crypto
             ? "Crypto data provided by CoinGecko, Coinbase and CryptoCompare."
             : "Stock data provided by Twelve Data, Finnhub and Alpha Vantage.")
            .font(.caption2)
            .foregroundStyle(.tertiary)
    }

    // MARK: Actions

    private func toggleWatch() {
        let repository = WatchlistRepository(context: context)
        do {
            if isWatched {
                try repository.remove(symbol: asset.symbol)
            } else {
                try repository.add(asset)
            }
            watchToggleCount += 1
        } catch {
            quoteError = .server(statusCode: -1)
        }
    }

    private func loadQuote(force: Bool) async {
        guard let marketData else { return }
        do {
            quote = try await marketData.quote(for: asset, forceRefresh: force)
            quoteError = nil
        } catch {
            quoteError = MarketDataError.from(error)
        }
    }

    private func loadSeries() async {
        guard let marketData else { return }
        isLoadingSeries = true
        defer { isLoadingSeries = false }
        do {
            let outcome = try await marketData.series(for: asset, from: range.startDate())
            guard !Task.isCancelled else { return }
            series = outcome.points
            seriesIsStale = outcome.isStale
            seriesError = nil
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled else { return }
            series = []
            seriesError = MarketDataError.from(error)
        }
    }
}
