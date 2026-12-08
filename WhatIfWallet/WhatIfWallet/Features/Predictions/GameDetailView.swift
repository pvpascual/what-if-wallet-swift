import SwiftData
import SwiftUI

/// One game: both teams' contracts, starting prices, price history and "Back [team]"
/// (TRD Section 16.3.5).
struct GameDetailView: View {
    @Environment(\.predictions) private var predictions
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(NetworkMonitor.self) private var network
    @State private var game: PredictionEventDTO
    @State private var quotes: [String: ContractQuoteDTO] = [:]
    @State private var startingPrices: [String: Double] = [:]
    @State private var chartTeam: String
    @State private var history: [ContractPricePointDTO] = []
    @State private var isLoadingHistory = false
    @State private var errorMessage: String?

    init(game: PredictionEventDTO) {
        _game = State(initialValue: game)
        _chartTeam = State(initialValue: game.awayTeamCode)
    }

    private var isLive: Bool { game.status == .live || (game.hasStarted && game.status == .scheduled) }

    var body: some View {
        List {
            if !network.isConnected {
                OfflineBanner().listRowInsets(EdgeInsets())
            }

            Section {
                header
            }

            Section("Contracts") {
                teamRow(game.awayTeamCode)
                teamRow(game.homeTeamCode)
            }

            if game.provider != .manual {
                Section {
                    Picker("Team", selection: $chartTeam) {
                        Text(game.awayTeamCode).tag(game.awayTeamCode)
                        Text(game.homeTeamCode).tag(game.homeTeamCode)
                    }
                    .pickerStyle(.segmented)
                    if isLoadingHistory && history.isEmpty {
                        ChartSkeleton().frame(height: 200)
                    } else if history.count > 1 {
                        ContractHistoryChart(points: history, startTime: game.startTime)
                            .frame(height: 200)
                    } else {
                        Text("No recent price history.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Price, last 48 hours")
                }
            }

            if game.provider == .manual {
                manualSection
            }

            Section {
                Text("Source: \(game.provider.title). \(game.provider == .polymarket ? "Polymarket prices can differ from Robinhood's, which come from Kalshi." : "")")
                Text(PredictionCopy.disclaimer)
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .navigationTitle(game.matchup)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load(forceRefresh: true) }
        .task {
            await load()
            // Live games refresh every 15 s while visible (TRD Section 16.3.2).
            while !Task.isCancelled, isLive, game.provider != .manual {
                try? await Task.sleep(for: .seconds(PredictionStore.liveQuoteTTL))
                guard !Task.isCancelled else { return }
                await load()
            }
        }
        .task(id: chartTeam) { await loadHistory() }
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            HStack {
                teamTitle(game.awayTeamCode, name: game.awayTeamName)
                Text("@").font(.title3).foregroundStyle(.secondary)
                teamTitle(game.homeTeamCode, name: game.homeTeamName)
            }
            HStack(spacing: 8) {
                if isLive { LiveBadge() }
                Text(statusText)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .accessibilityElement(children: .combine)
    }

    private var statusText: String {
        switch game.status {
        case .final:
            "Final · \(game.winningTeamCode.map { game.teamName($0) + " won" } ?? "")"
        case .canceled:
            "Canceled — contracts voided"
        case .live, .scheduled:
            isLive ? "Started \(game.startTime.formatted(date: .omitted, time: .shortened))"
                : "Tip-off \(game.startTime.formatted(date: .abbreviated, time: .shortened))"
        }
    }

    private func teamTitle(_ code: String, name: String) -> some View {
        VStack(spacing: 2) {
            Text(code).font(.title.bold()).monospaced()
            Text(name).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
    }

    private func teamRow(_ code: String) -> some View {
        let quote = quotes[code] ?? game.market(for: code)
        let start = startingPrices[code] ?? quote?.startingPrice
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(game.teamName(code)).font(.headline)
                    if game.winningTeamCode == code {
                        OutcomeBadge(outcome: .won)
                    }
                }
                Spacer()
                ContractPriceLabel(price: quote?.displayPrice, font: .title3)
            }
            HStack(spacing: 16) {
                if let start {
                    Label {
                        Text("Start \(PredictionFormat.cents(start))").monospacedDigit()
                    } icon: {
                        if game.hasStarted { AppIcon.locked.image }
                    }
                }
                if let bid = quote?.yesBid, let ask = quote?.yesAsk {
                    Text("Bid \(PredictionFormat.cents(bid)) · Ask \(PredictionFormat.cents(ask))").monospacedDigit()
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            if let quote, game.provider != .manual {
                LastUpdatedLabel(date: quote.lastUpdated, isStale: quote.isFromStaleCache)
            }
            NavigationLink(value: AppRoute.predictionCalculator(PredictionCalculatorRequest(
                game: game, teamCode: code, startingPrice: start,
                entryPrice: quote?.displayPrice ?? start
            ))) {
                Text(game.status == .final || game.status == .canceled ? "See the \(code) what-if" : "Back the \(game.teamName(code))")
                    .frame(maxWidth: .infinity)
            }
            .primaryActionStyle()
            .accessibilityIdentifier("back-\(code)")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var manualSection: some View {
        Section {
            if game.status == .final || game.status == .canceled {
                Button("Clear result") { setWinner(nil, clear: true) }
            } else {
                Menu("Set Result") {
                    Button("\(game.awayTeamName) won") { setWinner(game.awayTeamCode) }
                    Button("\(game.homeTeamName) won") { setWinner(game.homeTeamCode) }
                    Button("Canceled (void)") { setWinner(nil) }
                }
                .disabled(!game.hasStarted)
            }
            Button("Delete Game", role: .destructive) {
                do {
                    try PredictionScenarioRepository(context: context).deleteGame(eventKey: game.eventKey)
                    dismiss()
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        } header: {
            Text("Entered manually")
        } footer: {
            Text(game.hasStarted
                 ? "Record the result to mark saved scenarios won or lost."
                 : "You can record the result after tip-off.")
        }
    }

    // MARK: Actions

    private func setWinner(_ code: String?, clear: Bool = false) {
        do {
            let repository = PredictionScenarioRepository(context: context)
            if clear, let event = try repository.event(eventKey: game.eventKey) {
                event.winningTeamCode = nil
                event.status = .scheduled
                for scenario in event.scenarios { scenario.outcome = .pending }
                try context.save()
            } else {
                try repository.setWinner(code, eventKey: game.eventKey)
            }
            if let event = try repository.event(eventKey: game.eventKey) { game = event.dto }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func load(forceRefresh: Bool = false) async {
        guard let predictions else { return }
        if let cached = await predictions.cachedGame(eventKey: game.eventKey) { game = cached }
        for code in [game.awayTeamCode, game.homeTeamCode] {
            if let quote = try? await predictions.quote(for: game, teamCode: code, forceRefresh: forceRefresh) {
                quotes[code] = quote
            }
            if let start = await predictions.startingPrice(for: game, teamCode: code) {
                startingPrices[code] = start
            }
        }
        if game.hasStarted, game.status != .final, game.provider != .manual {
            await predictions.settlePendingGames()
            if let cached = await predictions.cachedGame(eventKey: game.eventKey) { game = cached }
        }
    }

    private func loadHistory() async {
        guard let predictions, game.provider != .manual else { return }
        isLoadingHistory = true
        history = await predictions.history(for: game, teamCode: chartTeam)
        isLoadingHistory = false
    }
}
