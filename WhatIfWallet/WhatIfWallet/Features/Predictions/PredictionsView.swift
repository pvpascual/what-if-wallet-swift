import SwiftData
import SwiftUI

/// Predictions tab: upcoming and live NBA games, teams, and saved prediction scenarios
/// (TRD Section 16.3.5).
struct PredictionsView: View {
    enum Segment: String, CaseIterable, Identifiable {
        case games, teams, saved
        var id: String { rawValue }
        var title: String {
            switch self {
            case .games: "Games"
            case .teams: "Teams"
            case .saved: "Saved"
            }
        }
    }

    @Environment(\.predictions) private var predictions
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Environment(NetworkMonitor.self) private var network
    @Query(sort: \PredictionScenario.createdAt, order: .reverse) private var scenarios: [PredictionScenario]

    @State private var segment: Segment = .games
    @State private var games: [PredictionEventDTO] = []
    @State private var isLoading = false
    @State private var hasLoaded = false
    @State private var loadError: MarketDataError?
    @State private var isStale = false
    @State private var isAddingGame = false
    @State private var outcomeFilter: PredictionOutcome?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section {
                Picker("Show", selection: $segment) {
                    ForEach(Segment.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if !network.isConnected {
                OfflineBanner().listRowInsets(EdgeInsets())
            }
            switch segment {
            case .games: gamesContent
            case .teams: teamsContent
            case .saved: savedContent
            }
        }
        .navigationTitle("Predictions")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    isAddingGame = true
                } label: {
                    Label("Add Game", systemImage: AppIcon.addGame.rawValue)
                }
            }
            if segment == .saved, !scenarios.isEmpty {
                ToolbarItem(placement: .topBarLeading) {
                    ShareLink(item: PredictionCSVDocument(container: context.container),
                              preview: SharePreview("WhatIfWallet prediction scenarios (CSV)")) {
                        Label("Export CSV", systemImage: AppIcon.export.rawValue)
                    }
                }
            }
        }
        .refreshable { await load(forceRefresh: true) }
        .task {
            guard !hasLoaded else { return }
            await load()
        }
        .sheet(isPresented: $isAddingGame) {
            AddGameView { game in
                Task { await load() }
                router.predictionsPath.append(AppRoute.predictionGame(game))
            }
        }
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Games

    @ViewBuilder private var gamesContent: some View {
        if isLoading && games.isEmpty {
            ForEach(0..<4, id: \.self) { _ in
                GameRow(game: Self.placeholderGame).redacted(reason: .placeholder)
            }
        } else if games.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("No NBA games listed right now", systemImage: AppIcon.predictions.rawValue)
                } description: {
                    Text(loadError?.localizedDescription ?? "Check back closer to game day, or add a game yourself.")
                } actions: {
                    Button("Add Game Manually") { isAddingGame = true }
                        .primaryActionStyle()
                }
            }
        } else {
            if isStale {
                Label("Couldn't refresh — showing saved games", systemImage: AppIcon.stale.rawValue)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            ForEach(gamesByDay, id: \.day) { group in
                Section(group.day.formatted(.dateTime.weekday(.wide).month().day())) {
                    ForEach(group.games, id: \.eventKey) { game in
                        NavigationLink(value: AppRoute.predictionGame(game)) {
                            GameRow(game: game)
                        }
                    }
                }
            }
            Section {
                Text("Prices from Kalshi (the exchange Robinhood uses) or Polymarket. \(PredictionCopy.disclaimer)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var gamesByDay: [(day: Date, games: [PredictionEventDTO])] {
        let calendar = Calendar.current
        let grouped = Dictionary(grouping: games) { calendar.startOfDay(for: $0.startTime) }
        return grouped.keys.sorted().map { day in
            (day, grouped[day, default: []].sorted { $0.startTime < $1.startTime })
        }
    }

    // MARK: Teams

    @ViewBuilder private var teamsContent: some View {
        let counts = Dictionary(grouping: scenarios, by: \.teamCode).mapValues(\.count)
        ForEach([NBATeam.Conference.east, .west], id: \.self) { conference in
            Section(conference == .east ? "Eastern Conference" : "Western Conference") {
                ForEach(NBATeam.all.filter { $0.conference == conference }) { team in
                    NavigationLink(value: AppRoute.predictionTeam(team.code)) {
                        HStack {
                            Text(team.code).font(.headline.monospaced()).frame(width: 52, alignment: .leading)
                            Text(team.fullName)
                            Spacer()
                            if let count = counts[team.code] {
                                Text("\(count)")
                                    .font(.subheadline.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                    .accessibilityLabel("\(count) saved")
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: Saved

    @ViewBuilder private var savedContent: some View {
        let filtered = scenarios.filter { outcomeFilter == nil || $0.outcome == outcomeFilter }
        if scenarios.isEmpty {
            Section {
                ContentUnavailableView {
                    Label("No prediction scenarios yet", systemImage: AppIcon.predictions.rawValue)
                } description: {
                    Text("Pick a game, back a team and tap Save Scenario to keep it here.")
                } actions: {
                    Button("Find a game") { segment = .games }
                        .primaryActionStyle()
                }
            }
        } else {
            Section {
                Picker("Outcome", selection: $outcomeFilter) {
                    Text("All").tag(PredictionOutcome?.none)
                    ForEach(PredictionOutcome.allCases) { Text($0.title).tag(Optional($0)) }
                }
            }
            Section {
                ForEach(filtered) { scenario in
                    NavigationLink(value: scenario) {
                        PredictionScenarioRow(scenario: scenario)
                    }
                    .swipeActions {
                        Button(role: .destructive) {
                            perform { try PredictionScenarioRepository(context: context).delete(scenario) }
                        } label: {
                            Label("Delete", systemImage: AppIcon.trash.rawValue)
                        }
                    }
                    .swipeActions(edge: .leading) {
                        Button {
                            perform { try PredictionScenarioRepository(context: context).toggleFavorite(scenario) }
                        } label: {
                            Label(scenario.isFavorite ? "Unfavorite" : "Favorite",
                                  systemImage: (scenario.isFavorite ? AppIcon.favorite : AppIcon.favoriteActive).rawValue)
                        }
                        .tint(AppColor.lossCoral)
                    }
                }
            }
        }
    }

    // MARK: Loading

    private func load(forceRefresh: Bool = false) async {
        guard let predictions else { return }
        isLoading = true
        let outcome = await predictions.games(forceRefresh: forceRefresh)
        games = outcome.games
        isStale = outcome.isStale
        loadError = outcome.error
        isLoading = false
        hasLoaded = true
        // Record results for games that have finished since the last visit (TRD Section 16.3.4).
        await predictions.settlePendingGames()
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try withAnimation { try action() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static let placeholderGame = PredictionEventDTO(
        provider: .manual, providerEventID: "placeholder", homeTeamCode: "BOS", homeTeamName: "Boston Celtics",
        awayTeamCode: "LAL", awayTeamName: "Los Angeles Lakers", startTime: .now, status: .scheduled,
        markets: [ContractQuoteDTO(marketID: "a", teamCode: "LAL", lastPrice: 0.5),
                  ContractQuoteDTO(marketID: "b", teamCode: "BOS", lastPrice: 0.5)]
    )
}

/// A game in the schedule: matchup, tip-off or LIVE, and each team's price.
struct GameRow: View {
    var game: PredictionEventDTO

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                teamLine(game.awayTeamCode)
                teamLine(game.homeTeamCode)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                switch game.status {
                case .final:
                    Text("Final").font(.caption.weight(.semibold))
                case .canceled:
                    Text("Canceled").font(.caption.weight(.semibold))
                case .live, .scheduled:
                    if game.hasStarted { LiveBadge() } else {
                        Text(game.startTime.formatted(date: .omitted, time: .shortened)).font(.caption)
                    }
                }
                if game.provider == .manual {
                    Text("Manual").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
    }

    private func teamLine(_ code: String) -> some View {
        HStack(spacing: 8) {
            Text(code).font(.headline.monospaced()).frame(width: 44, alignment: .leading)
            Text(game.teamName(code)).font(.subheadline).lineLimit(1)
            if game.winningTeamCode == code {
                AppIcon.won.image.foregroundStyle(AppColor.accentGold).accessibilityLabel("Won")
            }
            Spacer(minLength: 4)
            ContractPriceLabel(price: game.market(for: code)?.displayPrice, font: .subheadline)
        }
    }
}

/// A saved prediction scenario: team, game, entry price, stake and outcome.
struct PredictionScenarioRow: View {
    var scenario: PredictionScenario

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(scenario.teamCode).font(.headline.monospaced())
                    if let opponent = scenario.opponentCode {
                        Text("vs \(opponent)").font(.subheadline).foregroundStyle(.secondary)
                    }
                    if scenario.isFavorite {
                        AppIcon.favoriteActive.image.font(.caption).foregroundStyle(AppColor.lossCoral)
                            .accessibilityLabel("Favorite")
                    }
                }
                Text("\(PredictionFormat.contracts(scenario.contracts)) at \(PredictionFormat.cents(scenario.entryPrice)) · \(CurrencyFormat.money(scenario.totalCost))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let start = scenario.event?.startTime {
                    Text(start.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                OutcomeBadge(outcome: scenario.outcome)
                if let realized = scenario.realizedProfit {
                    GainLossLabel(amount: realized, font: .subheadline)
                } else {
                    GainLossLabel(amount: scenario.profitIfWin, font: .caption)
                    GainLossLabel(amount: scenario.lossIfLose, font: .caption)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}
