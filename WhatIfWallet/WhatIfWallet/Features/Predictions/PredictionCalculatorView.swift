import SwiftData
import SwiftUI

/// "What if I bet on this team at this price?" — inputs, live result, ladder and save
/// (TRD Section 16.3.5).
struct PredictionCalculatorView: View {
    @Environment(\.predictions) private var predictions
    @Environment(\.modelContext) private var context
    @Environment(AppRouter.self) private var router
    @State private var model: PredictionViewModel
    @State private var newLadderCents = 50
    @State private var errorMessage: String?
    @FocusState private var isInputFocused: Bool

    init(request: PredictionCalculatorRequest) {
        _model = State(initialValue: PredictionViewModel(request: request))
    }

    var body: some View {
        Form {
            teamSection
            pricesSection
            stakeSection
            optionsSection
            resultSection
            ladderSection
            Section {
                Text(PredictionCopy.disclaimer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("What if I bet on…?")
        .navigationBarTitleDisplayMode(.inline)
        .decimalPadDoneButton(focus: $isInputFocused)
        .toolbar {
            if model.result != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: model.shareSummary()) {
                        Label("Share", systemImage: AppIcon.export.rawValue)
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: model.saveCount)
        .task(id: model.teamCode) {
            await model.loadPrices(using: predictions)
            await model.pollWhileLive(using: predictions)
        }
        .refreshable { await model.loadPrices(using: predictions, forceRefresh: true) }
        .alert("Couldn't save", isPresented: Binding(presenting: $errorMessage)) {
            Button("OK") { errorMessage = nil }
        } message: {
            Text(errorMessage ?? "")
        }
    }

    // MARK: Sections

    private var teamSection: some View {
        Section {
            Picker("Team", selection: $model.teamCode) {
                Text(model.game.awayTeamName).tag(model.game.awayTeamCode)
                Text(model.game.homeTeamName).tag(model.game.homeTeamCode)
            }
            .pickerStyle(.segmented)
            .disabled(model.isSettled)

            LabeledContent("Game") {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(model.game.matchup).monospaced()
                    Text(model.game.startTime.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            if let outcome = model.settledOutcome {
                LabeledContent("Result") { OutcomeBadge(outcome: outcome) }
            }
        } header: {
            Text("Back a team")
        } footer: {
            Text("Each contract pays $1.00 if the \(model.teamName) win and $0 if they don't.")
        }
    }

    private var pricesSection: some View {
        Section {
            centsField("Starting price", text: $model.startingPriceText,
                       locked: model.quote?.isStartingPriceLocked == true || model.game.hasStarted)
            centsField("Buy at", text: $model.entryPriceText, locked: false)

            if let quote = model.quote {
                LabeledContent("Live price") {
                    HStack(spacing: 8) {
                        ContractPriceLabel(price: quote.displayPrice)
                        if quote.displayPrice != nil, model.entryPrice != quote.displayPrice {
                            Button("Use") { model.useLivePrice() }
                                .buttonStyle(.borderless)
                        }
                    }
                }
                if let bid = quote.yesBid, let ask = quote.yesAsk {
                    LabeledContent("Bid / ask", value: "\(PredictionFormat.cents(bid)) / \(PredictionFormat.cents(ask))")
                        .monospacedDigit()
                }
                LastUpdatedLabel(date: quote.lastUpdated, isStale: quote.isFromStaleCache)
                Text("Source: \(model.game.provider.title)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if let error = model.quoteError {
                Label(error.localizedDescription, systemImage: AppIcon.stale.rawValue)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if model.isLoadingPrices {
                LabeledContent("Live price") { Text("00¢ · 00%").redacted(reason: .placeholder) }
            }

            if let entry = model.entryPrice, let start = model.startingPrice,
               PredictionCalculator.isValidPrice(entry), PredictionCalculator.isValidPrice(start) {
                LabeledContent("vs. starting price") {
                    Text(PredictionFormat.signedCents(entry - start)).monospacedDigit()
                }
            }
        } header: {
            Text("Contract prices (¢)")
        } footer: {
            if let message = model.startingPriceMessage ?? model.entryPriceMessage,
               !(model.startingPriceText.isEmpty && model.entryPriceText.isEmpty) {
                Text(message)
            } else {
                Text("The starting price is the price just before tip-off. It's locked once the game starts.")
            }
        }
    }

    private var stakeSection: some View {
        Section {
            Picker("Enter by", selection: $model.inputMode) {
                ForEach(PredictionViewModel.InputMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)

            switch model.inputMode {
            case .amount:
                TextField("Amount to spend", text: $model.amountText)
                    .keyboardType(.decimalPad)
                    .focused($isInputFocused)
                    .font(AppFont.cardValue)
            case .contracts:
                TextField("Number of contracts", text: $model.contractsText)
                    .keyboardType(.numberPad)
                    .focused($isInputFocused)
                    .font(AppFont.cardValue)
            }

            Picker("Fees", selection: $model.feeModel) {
                ForEach(FeeModel.allCases) { Text($0.title).tag($0) }
            }
        } header: {
            Text("How much?")
        } footer: {
            if let message = model.stakeMessage, !(model.amountText.isEmpty && model.contractsText.isEmpty) {
                Text(message)
            }
        }
    }

    private var optionsSection: some View {
        Section {
            Toggle("Sell before the game ends", isOn: $model.sellsEarly.animation())
            if model.sellsEarly {
                centsField("Sell at", text: $model.exitPriceText, locked: false)
            }
            Toggle("Use my own win chance", isOn: $model.usesWinProbability.animation())
            if model.usesWinProbability {
                VStack(alignment: .leading) {
                    Text("\(model.teamName) win chance: \(PredictionFormat.probability(model.winProbability))")
                        .monospacedDigit()
                    Slider(value: $model.winProbability, in: 0.01...0.99, step: 0.01)
                        .accessibilityLabel("Your win chance")
                        .accessibilityValue(PredictionFormat.probability(model.winProbability))
                }
            }
        } header: {
            Text("Options")
        } footer: {
            if let message = model.exitPriceMessage, !model.exitPriceText.isEmpty {
                Text(message)
            }
        }
    }

    @ViewBuilder private var resultSection: some View {
        if let result = model.result {
            Section {
                PredictionResultCard(result: result, teamName: model.teamName, settledOutcome: model.settledOutcome)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                BreakdownRow(label: "Contracts", value: PredictionFormat.contracts(result.contracts))
                BreakdownRow(label: "Contract cost", value: CurrencyFormat.money(result.contractCost))
                BreakdownRow(label: "Fees (\(model.feeModel.title))", value: CurrencyFormat.money(result.buyFees))
                BreakdownRow(label: "Total cost", value: CurrencyFormat.money(result.totalCost))
                BreakdownRow(label: "Payout if they win", value: CurrencyFormat.money(result.payoutIfWin))
                if result.leftoverCash > 0.005 {
                    BreakdownRow(label: "Left over", value: CurrencyFormat.money(result.leftoverCash))
                }
                BreakdownRow(label: "Market's win chance", value: PredictionFormat.probability(result.impliedProbability))
                BreakdownRow(label: "Break-even win chance", value: PredictionFormat.probability(result.breakEvenProbability))
                if let sold = result.profitIfSold {
                    LabeledContent("If sold early") { GainLossLabel(amount: sold) }
                }
                if let ev = result.expectedValue {
                    LabeledContent("Expected value") { GainLossLabel(amount: ev) }
                }
                Button {
                    perform { try model.save(in: context) }
                } label: {
                    Label("Save Scenario", systemImage: AppIcon.backup.rawValue)
                        .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .listRowBackground(Color.clear)
                if model.savedCount > 0 {
                    Button("View \(model.teamName) scenarios") {
                        router.predictionsPath.append(AppRoute.predictionTeam(model.teamCode))
                        router.selectedTab = .predictions
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity)
                }
            } header: {
                Text("Result")
            }
        }
    }

    @ViewBuilder private var ladderSection: some View {
        let results = model.ladderResults
        if model.startingPrice != nil, model.startingPriceMessage == nil {
            Section {
                if results.count > 1 {
                    ProfitLadderChart(results: results, startingPrice: model.startingPrice)
                        .frame(height: 200)
                        .padding(.vertical, 8)
                }
                ForEach(results, id: \.entryPrice) { result in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(PredictionFormat.cents(result.entryPrice)).font(.headline.monospacedDigit())
                            Text(PredictionFormat.contracts(result.contracts))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 2) {
                            GainLossLabel(amount: result.profitIfWin, font: .subheadline)
                            GainLossLabel(amount: result.lossIfLose, font: .caption)
                            Text("Break-even \(PredictionFormat.probability(result.breakEvenProbability))")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .swipeActions {
                        Button(role: .destructive) {
                            model.removeLadderPrice(result.entryPrice)
                        } label: {
                            Label("Remove", systemImage: AppIcon.trash.rawValue)
                        }
                        Button {
                            perform { try model.saveLadder([result], in: context) }
                        } label: {
                            Label("Save", systemImage: AppIcon.backup.rawValue)
                        }
                        .tint(AppColor.brandTeal)
                    }
                }
                Stepper(value: $newLadderCents, in: 1...99) {
                    Button("Add \(newLadderCents)¢") { model.addLadderPrice(Double(newLadderCents) / 100) }
                        .buttonStyle(.borderless)
                }
                HStack {
                    Button("Reset") { model.resetLadder() }
                        .buttonStyle(.borderless)
                    Spacer()
                    Button("Save All") {
                        perform { try model.saveLadder(results, in: context) }
                    }
                    .buttonStyle(.borderless)
                    .disabled(results.isEmpty)
                }
            } header: {
                Label("Compare entry prices", systemImage: AppIcon.ladder.rawValue)
            } footer: {
                Text("Profit if the \(model.teamName) win, and loss if they don't, at each price. Swipe a row to save or remove it.")
            }
        }
    }

    // MARK: Helpers

    private func centsField(_ title: String, text: Binding<String>, locked: Bool) -> some View {
        LabeledContent(title) {
            HStack(spacing: 4) {
                if locked {
                    AppIcon.locked.image
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Locked at tip-off")
                }
                TextField("¢", text: text)
                    .keyboardType(.decimalPad)
                    .focused($isInputFocused)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .frame(maxWidth: 80)
                Text("¢").foregroundStyle(.secondary)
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

/// Profit if the team wins vs. loss if they lose, side by side (TRD Section 16.3.5).
struct PredictionResultCard: View {
    var result: PredictionResult
    var teamName: String
    var settledOutcome: PredictionOutcome?

    var body: some View {
        VStack(spacing: 14) {
            if let settledOutcome {
                OutcomeBadge(outcome: settledOutcome)
            }
            HStack(alignment: .top) {
                column(title: "If the \(teamName) win", amount: result.profitIfWin,
                       detail: CurrencyFormat.signedPercent(result.returnPctIfWin))
                Divider()
                column(title: "If they lose", amount: result.lossIfLose, detail: "-100%")
            }
            Text("\(PredictionFormat.contracts(result.contracts)) at \(PredictionFormat.cents(result.entryPrice)) · \(CurrencyFormat.money(result.totalCost)) total")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .cardSurface()
    }

    private func column(title: String, amount: Double, detail: String) -> some View {
        VStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            GainLossLabel(amount: amount, font: AppFont.cardValue)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .contentTransition(.numericText(value: amount))
            Text(detail).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }
}

/// Shared copy for the prediction screens (TRD Section 16.3.9).
enum PredictionCopy {
    static let disclaimer = "For information only. Not betting, investment or financial advice. WhatIfWallet is not affiliated with Robinhood, Kalshi, Polymarket or the NBA. Availability of sports event contracts varies by state."
}
