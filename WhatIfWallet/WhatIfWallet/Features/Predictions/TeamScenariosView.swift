import SwiftData
import SwiftUI

/// Every saved prediction scenario for one team, grouped by game, with the realized
/// "what if" total across settled games (TRD Section 16.3.5).
struct TeamScenariosView: View {
    let teamCode: String

    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @Query private var scenarios: [PredictionScenario]
    @State private var errorMessage: String?

    init(teamCode: String) {
        self.teamCode = teamCode
        // Backed by the (teamCode, createdAt) index.
        _scenarios = Query(filter: #Predicate<PredictionScenario> { $0.teamCode == teamCode },
                           sort: \.createdAt, order: .reverse)
    }

    private var team: NBATeam? { NBATeam.team(code: teamCode) }

    private var groups: [(key: String, event: PredictionEvent?, scenarios: [PredictionScenario])] {
        let grouped = Dictionary(grouping: scenarios) { $0.event?.eventKey ?? "" }
        return grouped.map { key, items in (key, items.first?.event, items) }
            .sorted { ($0.event?.startTime ?? .distantPast) > ($1.event?.startTime ?? .distantPast) }
    }

    private var settled: [PredictionScenario] { scenarios.filter { $0.realizedProfit != nil } }
    private var realizedTotal: Double { settled.compactMap(\.realizedProfit).reduce(0, +) }

    var body: some View {
        Group {
            if scenarios.isEmpty {
                ContentUnavailableView {
                    Label("No \(team?.name ?? teamCode) scenarios yet", systemImage: AppIcon.team.rawValue)
                } description: {
                    Text("Back the \(team?.fullName ?? teamCode) from a game and save a scenario.")
                } actions: {
                    Button("Find a game") {
                        router.predictionsPath = NavigationPath()
                        router.selectedTab = .predictions
                    }
                    .primaryActionStyle()
                }
            } else {
                List {
                    Section {
                        summary
                    }
                    ForEach(groups, id: \.key) { group in
                        Section {
                            ForEach(group.scenarios) { scenario in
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
                            }
                        } header: {
                            if let event = group.event {
                                Text("\(event.awayTeamCode) @ \(event.homeTeamCode) · \(event.startTime.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(team?.fullName ?? teamCode)
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 8) {
            LabeledContent("Saved scenarios", value: "\(scenarios.count)")
            LabeledContent("Settled") {
                Text("\(settled.count) (\(settled.filter { $0.outcome == .won }.count) won)")
            }
            if !settled.isEmpty {
                LabeledContent("If you'd placed them all") {
                    GainLossLabel(amount: realizedTotal, font: .headline)
                }
                Text("Adds up the result of every settled scenario saved for this team.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try withAnimation { try action() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
