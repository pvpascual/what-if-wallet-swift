import SwiftData
import SwiftUI

/// Hero, the two calculator entry cards, search, recent scenarios and watchlist chips
/// (TRD Section 9.4).
struct HomeView: View {
    @Query(HomeViewModel.recentScenarios) private var recent: [Scenario]
    @Query(HomeViewModel.watchlist) private var watchlist: [WatchlistItem]
    @Environment(AppRouter.self) private var router
    @Environment(NetworkMonitor.self) private var network
    @State private var model = HomeViewModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                if !network.isConnected {
                    OfflineBanner().clipShape(.rect(cornerRadius: 12))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(model.greeting())
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.white.opacity(0.85))
                    Text("Explore the road not taken.")
                        .font(.title2.bold())
                        .foregroundStyle(.white)
                }

                AssetSearchField { router.homePath.append(AppRoute.search) }

                VStack(spacing: 14) {
                    entryCard(.retrospective,
                              detail: "See what an investment from the past would be worth today.")
                    entryCard(.prospective,
                              detail: "Pick a target price and see what you'd have if it gets there.")
                    predictionCard
                }

                if !watchlist.isEmpty {
                    watchlistChips
                }

                if !recent.isEmpty {
                    recentScenarios
                }
            }
            .padding()
        }
        .background(alignment: .top) {
            ZStack(alignment: .top) {
                AppColor.backgroundPrimary
                // Placeholder hero artwork (ImageAsset / ASSET_MANIFEST.md).
                ImageAsset.homeHero.background
                    .frame(height: 340)
                    .mask {
                        LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom)
                    }
            }
            .ignoresSafeArea()
        }
        .navigationTitle("WhatIfWallet")
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func entryCard(_ type: ScenarioType, detail: String) -> some View {
        NavigationLink(value: AppRoute.calculator(CalculatorRequest(type: type))) {
            HStack(spacing: 16) {
                AppIcon.scenarioType(type).image
                    .font(.title)
                    .foregroundStyle(type == .retrospective ? AppColor.brandIndigo : AppColor.brandTeal)
                    .frame(width: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(type.question)
                        .font(AppFont.cardTitle)
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(18)
            .contentShape(.rect)
            .cardSurface(cornerRadius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens the calculator")
        .accessibilityIdentifier("entry-\(type.rawValue)")
    }

    /// Opens the Predictions tab (TRD Section 16.3.5).
    private var predictionCard: some View {
        Button {
            router.selectedTab = .predictions
        } label: {
            HStack(spacing: 16) {
                AppIcon.predictions.image
                    .font(.title)
                    .foregroundStyle(AppColor.accentGold)
                    .frame(width: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("What if I bet on…?")
                        .font(AppFont.cardTitle)
                        .foregroundStyle(.primary)
                    Text("See the profit or loss on an NBA team's prediction contract at any price.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(18)
            .contentShape(.rect)
            .cardSurface(cornerRadius: 22)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens Predictions")
        .accessibilityIdentifier("entry-predictions")
    }

    private var watchlistChips: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Watchlist").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(watchlist) { item in
                        if let asset = item.asset {
                            NavigationLink(value: AppRoute.asset(asset.searchResult)) {
                                HStack(spacing: 6) {
                                    AssetBadge(asset: asset.searchResult, size: 24)
                                    Text(asset.symbol).font(.subheadline.weight(.semibold))
                                }
                                .padding(.vertical, 6)
                                .padding(.leading, 6)
                                .padding(.trailing, 12)
                                .background(.background, in: .capsule)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .scrollClipDisabled()
        }
    }

    private var recentScenarios: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Recent scenarios").font(.headline)
                Spacer()
                Button("See All") { router.selectedTab = .history }
                    .font(.subheadline)
            }
            VStack(spacing: 0) {
                ForEach(recent) { scenario in
                    Button {
                        router.selectedTab = .history
                        router.historyPath = NavigationPath([scenario])
                    } label: {
                        ScenarioRow(scenario: scenario)
                            .padding(.vertical, 10)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    if scenario.id != recent.last?.id {
                        Divider()
                    }
                }
            }
            .padding(.horizontal)
            .background(.background, in: .rect(cornerRadius: 16))
        }
    }
}
