import SwiftData
import SwiftUI

/// A frozen prediction scenario "as of" when it was saved, with its outcome, notes,
/// favorite and "Re-run at current price" (TRD Section 16.3.5).
struct PredictionScenarioDetailView: View {
    let scenario: PredictionScenario

    @Environment(\.modelContext) private var context
    @State private var notes = ""
    @State private var errorMessage: String?
    @FocusState private var isEditingNotes: Bool

    var body: some View {
        Form {
            Section {
                VStack(spacing: 10) {
                    OutcomeBadge(outcome: scenario.outcome)
                    if let realized = scenario.realizedProfit {
                        Text(scenario.profitIfSold != nil ? "Result if sold early" : "What would have happened")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        GainLossLabel(amount: realized, font: AppFont.heroValue)
                    } else {
                        HStack {
                            outcomeColumn("If they win", amount: scenario.profitIfWin)
                            Divider()
                            outcomeColumn("If they lose", amount: scenario.lossIfLose)
                        }
                    }
                    Text("As of \(scenario.createdAt.formatted(date: .abbreviated, time: .shortened))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
            }

            Section("Bet") {
                BreakdownRow(label: "Team", value: scenario.teamName)
                if let event = scenario.event {
                    BreakdownRow(label: "Game", value: "\(event.awayTeamCode) @ \(event.homeTeamCode)")
                    BreakdownRow(label: "Tip-off", value: event.startTime.formatted(date: .abbreviated, time: .shortened))
                    BreakdownRow(label: "Source", value: event.provider.title)
                }
                BreakdownRow(label: "Starting price", value: PredictionFormat.cents(scenario.startingPrice))
                BreakdownRow(label: "Bought at", value: "\(PredictionFormat.cents(scenario.entryPrice)) (\(PredictionFormat.signedCents(scenario.entryPrice - scenario.startingPrice)))")
                if let exit = scenario.exitPrice {
                    BreakdownRow(label: "Sold at", value: PredictionFormat.cents(exit))
                }
                if let amount = scenario.inputAmount {
                    BreakdownRow(label: "Amount", value: CurrencyFormat.money(amount))
                }
                BreakdownRow(label: "Contracts", value: PredictionFormat.contracts(scenario.contracts))
            }

            Section("Numbers") {
                BreakdownRow(label: "Fees (\(scenario.feeModel.title))", value: CurrencyFormat.money(scenario.totalFees))
                BreakdownRow(label: "Total cost", value: CurrencyFormat.money(scenario.totalCost))
                BreakdownRow(label: "Profit if they win", value: CurrencyFormat.signedMoney(scenario.profitIfWin))
                BreakdownRow(label: "Loss if they lose", value: CurrencyFormat.signedMoney(scenario.lossIfLose))
                BreakdownRow(label: "Break-even win chance", value: PredictionFormat.probability(scenario.breakEvenProbability))
                if let sold = scenario.profitIfSold {
                    BreakdownRow(label: "Profit if sold early", value: CurrencyFormat.signedMoney(sold))
                }
                if let q = scenario.userWinProbability {
                    BreakdownRow(label: "Your win chance", value: PredictionFormat.probability(q))
                }
            }

            Section("Notes") {
                TextField("Add a note", text: $notes, axis: .vertical)
                    .focused($isEditingNotes)
                    .onSubmit(saveNotes)
                    .onChange(of: isEditingNotes) { _, editing in if !editing { saveNotes() } }
            }

            Section {
                Toggle(isOn: Binding(
                    get: { scenario.isFavorite },
                    set: { _ in perform { try PredictionScenarioRepository(context: context).toggleFavorite(scenario) } }
                )) {
                    Label("Favorite", systemImage: AppIcon.favorite.rawValue)
                }
                if let event = scenario.event {
                    NavigationLink(value: AppRoute.predictionCalculator(PredictionCalculatorRequest(
                        game: event.dto, teamCode: scenario.teamCode, amount: scenario.inputAmount,
                        contracts: scenario.inputContracts, startingPrice: scenario.startingPrice,
                        feeModel: scenario.feeModel
                    ))) {
                        Label("Re-run at current price", systemImage: AppIcon.restore.rawValue)
                    }
                }
            }
        }
        .navigationTitle(scenario.teamName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { notes = scenario.notes ?? "" }
        .alert("Something went wrong", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    private func outcomeColumn(_ title: String, amount: Double) -> some View {
        VStack(spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(.secondary)
            GainLossLabel(amount: amount, font: AppFont.cardValue)
        }
        .frame(maxWidth: .infinity)
    }

    private func saveNotes() {
        guard notes != (scenario.notes ?? "") else { return }
        perform { try PredictionScenarioRepository(context: context).updateNotes(scenario, notes: notes) }
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
