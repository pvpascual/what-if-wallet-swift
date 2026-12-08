import SwiftData
import SwiftUI

/// The frozen result as saved, editable notes, favorite toggle and "Re-run with today's price"
/// (TRD Section 9.4).
struct ScenarioDetailView: View {
    @Bindable var scenario: Scenario
    @Environment(\.modelContext) private var context
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var notes: String
    @State private var favoriteToggles = 0
    @FocusState private var notesFocused: Bool

    init(scenario: Scenario) {
        self.scenario = scenario
        // No initial value on the declaration: `@State` is a macro in SDK 27.
        _notes = State(initialValue: scenario.notes ?? "")
    }

    private var currency: String { scenario.asset?.currency ?? "USD" }

    var body: some View {
        Form {
            Section {
                ResultCard(
                    title: scenario.scenarioType == .retrospective
                        ? "Would have been worth"
                        : "Would be worth at \(CurrencyFormat.money(scenario.targetPrice ?? 0, code: currency))",
                    value: scenario.computedValue, gainLossAbs: scenario.gainLossAbs,
                    gainLossPct: scenario.gainLossPct,
                    caption: "As of \(scenario.createdAt.formatted(date: .abbreviated, time: .shortened))",
                    currencyCode: currency
                )
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            }

            Section("Details") {
                if let asset = scenario.asset {
                    LabeledContent("Asset", value: "\(asset.name) (\(asset.symbol))")
                }
                LabeledContent("Type", value: scenario.scenarioType.displayName)
                if let amount = scenario.inputAmount {
                    BreakdownRow(label: "Amount", value: CurrencyFormat.money(amount, code: currency))
                }
                if let quantity = scenario.inputQuantity {
                    BreakdownRow(label: "Quantity", value: CurrencyFormat.quantity(quantity))
                }
                if let date = scenario.referenceDate {
                    BreakdownRow(label: "Bought on", value: DateUtils.priceDayLabel(date))
                }
                if let price = scenario.referencePrice {
                    BreakdownRow(label: "Price then", value: CurrencyFormat.money(price, code: currency))
                }
                if let target = scenario.targetPrice {
                    BreakdownRow(label: "Target price", value: CurrencyFormat.money(target, code: currency))
                }
                BreakdownRow(label: "Price when saved", value: CurrencyFormat.money(scenario.currentPriceAtSave, code: currency))
                if let cagr = scenario.cagrPct {
                    BreakdownRow(label: "CAGR", value: CurrencyFormat.signedPercent(cagr))
                }
            }

            Section("Notes") {
                TextField("Add a note", text: $notes, axis: .vertical)
                    .lineLimit(3...8)
                    .focused($notesFocused)
                    .onChange(of: notesFocused) { _, focused in
                        if !focused { saveNotes() }
                    }
            }

            Section {
                Toggle(isOn: Binding(
                    get: { scenario.isFavorite },
                    set: { _ in
                        try? ScenarioRepository(context: context).toggleFavorite(scenario)
                        favoriteToggles += 1
                    }
                )) {
                    Label("Favorite", systemImage: (scenario.isFavorite ? AppIcon.favoriteActive : AppIcon.favorite).rawValue)
                        .symbolEffect(.bounce, value: reduceMotion ? 0 : favoriteToggles)
                }
                .sensoryFeedback(.impact(weight: .light), trigger: favoriteToggles)

                if let request = rerunRequest {
                    NavigationLink(value: AppRoute.calculator(request)) {
                        Label("Re-run with today's price", systemImage: AppIcon.restore.rawValue)
                    }
                }
            }
        }
        .navigationTitle(scenario.asset?.symbol ?? "Scenario")
        .navigationBarTitleDisplayMode(.inline)
        .onDisappear(perform: saveNotes)
    }

    /// Opens the calculator pre-filled with this scenario's inputs.
    private var rerunRequest: CalculatorRequest? {
        guard let asset = scenario.asset else { return nil }
        return CalculatorRequest(type: scenario.scenarioType, asset: asset.searchResult,
                                 amount: scenario.inputAmount, quantity: scenario.inputQuantity,
                                 referenceDate: scenario.referenceDate, targetPrice: scenario.targetPrice)
    }

    private func saveNotes() {
        guard notes != (scenario.notes ?? "") else { return }
        try? ScenarioRepository(context: context).updateNotes(scenario, notes: notes)
    }
}
