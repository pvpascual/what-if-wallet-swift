import Foundation
import SwiftData

/// Inputs, validation, live prices and saving for the prediction calculator (TRD Section 16.3.3–16.3.5).
/// Results are pure functions of the inputs, so they update while typing — no Calculate step.
@MainActor
@Observable
final class PredictionViewModel {
    enum InputMode: String, CaseIterable, Identifiable {
        case amount, contracts
        var id: String { rawValue }
        var title: String { self == .amount ? "Amount" : "Contracts" }
    }

    private(set) var game: PredictionEventDTO
    var teamCode: String {
        didSet {
            guard teamCode != oldValue else { return }
            quote = nil
            startingPriceText = ""
            entryPriceText = ""
            savedCount = 0
        }
    }
    var inputMode: InputMode = .amount
    var amountText = ""
    var contractsText = ""
    /// Prices are typed in cents (62 = $0.62).
    var startingPriceText = ""
    var entryPriceText = ""
    var feeModel: FeeModel
    var sellsEarly = false
    var exitPriceText = ""
    var usesWinProbability = false
    /// 0.01...0.99
    var winProbability = 0.5
    /// Entry prices (dollars) for the ladder.
    var ladderPrices: [Double] = []

    private(set) var quote: ContractQuoteDTO?
    private(set) var quoteError: MarketDataError?
    private(set) var isLoadingPrices = false
    /// Rows saved since the inputs last changed team.
    private(set) var savedCount = 0
    /// Bumped on each save; drives the success haptic.
    private(set) var saveCount = 0

    init(request: PredictionCalculatorRequest) {
        game = request.game
        teamCode = request.teamCode
        feeModel = request.feeModel ?? AppSettings.predictionFeeModel()
        amountText = CurrencyFormat.inputText(request.amount, maxFractionDigits: 2)
        contractsText = request.contracts.map(String.init) ?? ""
        inputMode = request.amount == nil && request.contracts != nil ? .contracts : .amount
        startingPriceText = PredictionFormat.centsInput(request.startingPrice)
        entryPriceText = PredictionFormat.centsInput(request.entryPrice)
        if let start = request.startingPrice {
            ladderPrices = PredictionCalculator.defaultLadderPrices(around: start)
        }
    }

    // MARK: Parsed inputs

    var teamName: String { game.teamName(teamCode) }
    var opponentCode: String { teamCode == game.homeTeamCode ? game.awayTeamCode : game.homeTeamCode }

    var startingPrice: Double? { Self.price(fromCents: startingPriceText) }
    var entryPrice: Double? { Self.price(fromCents: entryPriceText) }
    var exitPrice: Double? { sellsEarly ? Self.price(fromCents: exitPriceText) : nil }
    var amount: Double? { inputMode == .amount ? CurrencyFormat.parseDecimal(amountText) : nil }
    var contracts: Int? {
        guard inputMode == .contracts, let value = CurrencyFormat.parseDecimal(contractsText),
              value >= 1, value == value.rounded() else { return nil }
        return Int(value)
    }

    static func price(fromCents text: String) -> Double? {
        CurrencyFormat.parseDecimal(text).map { $0 / 100 }
    }

    // MARK: Validation (TRD Section 16.3.3)

    private static let priceRangeMessage = "Contract prices are between 1¢ and 99¢"

    var startingPriceMessage: String? {
        guard let startingPrice else { return "Enter the contract's starting price" }
        return PredictionCalculator.isValidPrice(startingPrice) ? nil : Self.priceRangeMessage
    }

    var entryPriceMessage: String? {
        guard let entryPrice else { return "Enter the price you'd buy at" }
        return PredictionCalculator.isValidPrice(entryPrice) ? nil : Self.priceRangeMessage
    }

    var exitPriceMessage: String? {
        guard sellsEarly else { return nil }
        guard let exitPrice else { return "Enter the price you'd sell at" }
        return PredictionCalculator.isValidPrice(exitPrice) ? nil : Self.priceRangeMessage
    }

    var stakeMessage: String? {
        switch inputMode {
        case .amount:
            guard let amount, amount > 0 else { return "Enter an amount greater than 0" }
            guard CurrencyFormat.hasAtMostDecimalPlaces(amount, 2) else { return "Amounts can have at most 2 decimal places" }
            if let entryPrice, PredictionCalculator.isValidPrice(entryPrice),
               PredictionCalculator.contractsAffordable(amount: amount, price: entryPrice, fees: feeModel.schedule) == 0 {
                return "Not enough for 1 contract at this price"
            }
            return nil
        case .contracts:
            return contracts == nil ? "Enter a whole number of contracts (1 or more)" : nil
        }
    }

    var isValid: Bool {
        startingPriceMessage == nil && entryPriceMessage == nil && exitPriceMessage == nil && stakeMessage == nil
    }

    // MARK: Results

    var result: PredictionResult? {
        guard isValid, let startingPrice, let entryPrice else { return nil }
        return PredictionCalculator.calculate(
            amount: amount, contracts: contracts, startingPrice: startingPrice, entryPrice: entryPrice,
            exitPrice: exitPrice, userWinProbability: usesWinProbability ? winProbability : nil,
            fees: feeModel.schedule
        )
    }

    var ladderResults: [PredictionResult] {
        guard let startingPrice, startingPriceMessage == nil,
              inputMode == .amount ? (amount ?? 0) > 0 : contracts != nil else { return [] }
        let prices = ladderPrices.filter(PredictionCalculator.isValidPrice)
        return PredictionCalculator.ladder(entryPrices: prices, amount: amount, contracts: contracts,
                                           startingPrice: startingPrice, fees: feeModel.schedule)
            .filter { $0.contracts > 0 }
    }

    /// A settled game shows the actual result instead of a hypothetical one.
    var isSettled: Bool { game.status == .final || game.status == .canceled }

    var settledOutcome: PredictionOutcome? {
        switch game.status {
        case .final: game.winningTeamCode == teamCode ? .won : .lost
        case .canceled: .void
        case .scheduled, .live: nil
        }
    }

    // MARK: Ladder editing

    func resetLadder() {
        guard let startingPrice else { return }
        ladderPrices = PredictionCalculator.defaultLadderPrices(around: startingPrice)
    }

    func addLadderPrice(_ price: Double) {
        let rounded = (price * 100).rounded() / 100
        guard PredictionCalculator.isValidPrice(rounded), !ladderPrices.contains(rounded) else { return }
        ladderPrices = (ladderPrices + [rounded]).sorted()
    }

    func removeLadderPrice(_ price: Double) {
        ladderPrices.removeAll { $0 == price }
    }

    // MARK: Loading

    /// Fetches the latest quote and pre-fills empty price fields.
    func loadPrices(using service: PredictionService?, forceRefresh: Bool = false) async {
        guard let service else { return }
        let team = teamCode
        isLoadingPrices = true
        defer { isLoadingPrices = false }
        quoteError = nil
        if let refreshed = await service.cachedGame(eventKey: game.eventKey) { game = refreshed }

        if startingPriceText.isEmpty, let start = await service.startingPrice(for: game, teamCode: team), team == teamCode {
            startingPriceText = PredictionFormat.centsInput(start)
            if ladderPrices.isEmpty { resetLadder() }
        }
        do {
            let fresh = try await service.quote(for: game, teamCode: team, forceRefresh: forceRefresh)
            guard team == teamCode else { return }
            quote = fresh
            if entryPriceText.isEmpty, let live = fresh.displayPrice ?? startingPrice {
                entryPriceText = PredictionFormat.centsInput(live)
            }
        } catch {
            guard team == teamCode else { return }
            quoteError = MarketDataError.from(error)
            if entryPriceText.isEmpty { entryPriceText = startingPriceText }
        }
    }

    /// Refreshes every 15 s while a game is live and the screen is visible (TRD Section 16.3.2).
    /// Cancelled automatically by the view's `.task`.
    func pollWhileLive(using service: PredictionService?) async {
        while !Task.isCancelled, game.status == .live || (game.hasStarted && !isSettled && game.provider != .manual) {
            try? await Task.sleep(for: .seconds(PredictionStore.liveQuoteTTL))
            guard !Task.isCancelled else { return }
            await loadPrices(using: service)
        }
    }

    func useLivePrice() {
        guard let live = quote?.displayPrice else { return }
        entryPriceText = PredictionFormat.centsInput(live)
    }

    // MARK: Saving

    private func draft(for result: PredictionResult) -> PredictionScenarioRepository.Draft? {
        guard let startingPrice else { return nil }
        return PredictionScenarioRepository.Draft(
            teamCode: teamCode, startingPrice: startingPrice, amount: amount, contracts: contracts,
            exitPrice: result.entryPrice == entryPrice ? exitPrice : nil, feeModel: feeModel,
            userWinProbability: usesWinProbability ? winProbability : nil, result: result
        )
    }

    func save(in context: ModelContext) throws {
        guard let result, let draft = draft(for: result) else { return }
        try PredictionScenarioRepository(context: context).save([draft], for: game)
        savedCount += 1
        saveCount += 1
    }

    func saveLadder(_ results: [PredictionResult], in context: ModelContext) throws {
        let drafts = results.compactMap(draft(for:))
        guard !drafts.isEmpty else { return }
        try PredictionScenarioRepository(context: context).save(drafts, for: game)
        savedCount += drafts.count
        saveCount += 1
    }

    /// Plain-text summary for the Share button.
    func shareSummary() -> String {
        guard let result else { return "" }
        return "What if I bet on the \(teamName) at \(PredictionFormat.cents(result.entryPrice))? "
            + "\(PredictionFormat.contracts(result.contracts)) for \(CurrencyFormat.money(result.totalCost)) "
            + "would pay \(CurrencyFormat.money(result.payoutIfWin)) if they win "
            + "(\(CurrencyFormat.signedMoney(result.profitIfWin))) or lose \(CurrencyFormat.money(result.totalCost)) "
            + "if they don't. — WhatIfWallet. For information only; not betting or financial advice."
    }
}
