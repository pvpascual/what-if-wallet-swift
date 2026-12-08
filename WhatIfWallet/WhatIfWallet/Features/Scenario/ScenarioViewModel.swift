import Foundation
import SwiftData

/// Inputs, validation and calculation for both calculators (TRD Sections 6 and 9.4).
@MainActor
@Observable
final class ScenarioViewModel {
    enum InputMode: String, CaseIterable, Identifiable {
        case amount, quantity
        var id: String { rawValue }
        var title: String { self == .amount ? "Amount" : "Quantity" }
    }

    /// Everything the Result screen shows, frozen at calculation time.
    struct Outcome: Equatable {
        var asset: AssetSearchResult
        var amount: Double?
        var quantity: Double?
        var quote: QuoteDTO
        var referencePoint: PricePointDTO?
        var targetPrice: Double?
        var retrospective: RetrospectiveResult?
        var prospective: ProspectiveResult?
        /// Reference date → today, for the retrospective mini chart. Empty if unavailable.
        var series: [PricePointDTO] = []
    }

    enum Phase: Equatable {
        case idle, loading
        case loaded(Outcome)
        case failed(MarketDataError)
    }

    let scenarioType: ScenarioType

    var asset: AssetSearchResult? {
        didSet {
            guard asset != oldValue else { return }
            quote = nil
            phase = .idle
            savedScenarioID = nil
        }
    }
    var inputMode: InputMode = .amount
    // Fields are bound as text and parsed live, so validation updates while typing.
    var amountText = ""
    var quantityText = ""
    var targetPriceText = ""
    /// The calendar day picked in the user's time zone.
    var referenceDate: Date

    var amount: Double? { CurrencyFormat.parseDecimal(amountText) }
    var quantity: Double? { CurrencyFormat.parseDecimal(quantityText) }
    var targetPrice: Double? { CurrencyFormat.parseDecimal(targetPriceText) }

    private(set) var quote: QuoteDTO?
    private(set) var quoteError: MarketDataError?
    private(set) var phase: Phase = .idle
    private(set) var savedScenarioID: UUID?
    /// Bumped on each save, drives the success haptic.
    private(set) var saveCount = 0

    /// Earliest selectable reference date; providers report `.notFound` before an asset's first price.
    nonisolated static let earliestReferenceDate = DateUtils.date(fromDayString: "1990-01-01") ?? .distantPast

    init(request: CalculatorRequest, today: Date = .now) {
        scenarioType = request.type
        asset = request.asset
        amountText = CurrencyFormat.inputText(request.amount, maxFractionDigits: 2)
        quantityText = CurrencyFormat.inputText(request.quantity)
        inputMode = request.amount == nil && request.quantity != nil ? .quantity : .amount
        referenceDate = request.referenceDate.map(Self.localDay(fromUTCDay:))
            ?? Calendar.current.date(byAdding: .year, value: -1, to: today) ?? today
        targetPriceText = CurrencyFormat.inputText(request.targetPrice)
    }

    /// Saved reference dates are UTC days; the date picker works in the local calendar.
    static func localDay(fromUTCDay date: Date) -> Date {
        let parts = DateUtils.utcCalendar.dateComponents([.year, .month, .day], from: date)
        return Calendar.current.date(from: parts) ?? date
    }

    // MARK: Validation (TRD Section 6.4)

    var assetMessage: String? {
        asset == nil ? "Choose an asset to continue" : nil
    }

    var amountMessage: String? {
        switch inputMode {
        case .amount:
            guard let amount, amount > 0 else { return "Enter an amount greater than 0" }
            return CurrencyFormat.hasAtMostDecimalPlaces(amount, 2) ? nil : "Amounts can have at most 2 decimal places"
        case .quantity:
            guard let quantity, quantity > 0 else { return "Enter a quantity greater than 0" }
            return CurrencyFormat.hasAtMostDecimalPlaces(quantity, 8) ? nil : "Quantities can have at most 8 decimal places"
        }
    }

    var targetMessage: String? {
        guard scenarioType == .prospective else { return nil }
        guard let targetPrice, targetPrice > 0 else { return "Enter a target price greater than 0" }
        return nil
    }

    var dateMessage: String? {
        guard scenarioType == .retrospective else { return nil }
        return referenceDate > .now ? "Pick a date that isn't in the future" : nil
    }

    var isValid: Bool {
        assetMessage == nil && amountMessage == nil && targetMessage == nil && dateMessage == nil
    }

    /// Only the active toggle's value is used; the other field is hidden (TRD Section 6.4).
    var effectiveAmount: Double? { inputMode == .amount ? amount : nil }
    var effectiveQuantity: Double? { inputMode == .quantity ? quantity : nil }

    /// Live "needs +X%" hint on the prospective screen.
    var pctChangeNeeded: Double? {
        guard let quote, quote.currentPrice > 0, let targetPrice, targetPrice > 0 else { return nil }
        return ProspectiveCalculator.pctChangeNeeded(currentPrice: quote.currentPrice, targetPrice: targetPrice)
    }

    // MARK: Loading

    func loadQuote(using service: MarketDataService?) async {
        guard let asset, let service else { return }
        quoteError = nil
        do {
            let fresh = try await service.quote(for: asset)
            guard asset == self.asset else { return }
            quote = fresh
        } catch {
            guard asset == self.asset else { return }
            quoteError = MarketDataError.from(error)
        }
    }

    func calculate(using service: MarketDataService?) async {
        guard isValid, let asset, let service else { return }
        phase = .loading
        savedScenarioID = nil
        let amount = effectiveAmount
        let quantity = effectiveQuantity

        do {
            let quote = try await service.quote(for: asset)
            // No result without a usable price — never divide by zero (TRD Section 6.4).
            guard quote.currentPrice > 0 else { throw MarketDataError.notFound }
            self.quote = quote

            switch scenarioType {
            case .retrospective:
                let day = DateUtils.utcDay(fromLocal: referenceDate)
                let point = try await service.price(for: asset, on: day)
                guard point.close > 0 else { throw MarketDataError.notFound }
                let result = RetrospectiveCalculator.calculate(
                    amount: amount, quantity: quantity, referencePrice: point.close,
                    currentPrice: quote.currentPrice, referenceDate: point.priceDate
                )
                var outcome = Outcome(asset: asset, amount: amount, quantity: quantity, quote: quote,
                                      referencePoint: point, retrospective: result)
                phase = .loaded(outcome)
                // The mini chart is a nice-to-have; a failure here doesn't fail the result.
                if let series = try? await service.series(for: asset, from: point.priceDate), case .loaded = phase {
                    outcome.series = series.points
                    phase = .loaded(outcome)
                }

            case .prospective:
                guard let targetPrice else { return }
                let result = ProspectiveCalculator.calculate(
                    amount: amount, quantity: quantity, currentPrice: quote.currentPrice, targetPrice: targetPrice
                )
                phase = .loaded(Outcome(asset: asset, amount: amount, quantity: quantity, quote: quote,
                                        targetPrice: targetPrice, prospective: result))
            }
        } catch {
            phase = .failed(MarketDataError.from(error))
        }
    }

    // MARK: Saving

    var outcome: Outcome? {
        if case .loaded(let outcome) = phase { outcome } else { nil }
    }

    var isSaved: Bool { savedScenarioID != nil }

    /// Saves the frozen result as a `Scenario`.
    func save(in context: ModelContext) throws {
        guard let outcome, !isSaved else { return }
        let repository = ScenarioRepository(context: context)
        let scenario: Scenario
        if let result = outcome.retrospective, let point = outcome.referencePoint {
            scenario = try repository.saveRetrospective(
                asset: outcome.asset, amount: outcome.amount, quantity: outcome.quantity,
                referencePoint: point, currentPrice: outcome.quote.currentPrice, result: result
            )
        } else if let result = outcome.prospective, let target = outcome.targetPrice {
            scenario = try repository.saveProspective(
                asset: outcome.asset, amount: outcome.amount, quantity: outcome.quantity,
                targetPrice: target, currentPrice: outcome.quote.currentPrice, result: result
            )
        } else {
            return
        }
        savedScenarioID = scenario.id
        saveCount += 1
    }

    /// Plain-text summary for the Share button.
    func shareSummary(currencyCode: String = "USD") -> String {
        guard let outcome else { return "" }
        let invested = outcome.amount.map { CurrencyFormat.money($0, code: currencyCode) }
            ?? outcome.quantity.map { "\(CurrencyFormat.quantity($0)) \(outcome.asset.symbol)" } ?? ""
        if let result = outcome.retrospective, let point = outcome.referencePoint {
            return "What if I had invested \(invested) in \(outcome.asset.name) (\(outcome.asset.symbol)) "
                + "on \(DateUtils.priceDayLabel(point.priceDate))? It would be worth "
                + "\(CurrencyFormat.money(result.computedValue, code: currencyCode)) today "
                + "(\(CurrencyFormat.signedPercent(result.gainLossPct))). — WhatIfWallet. Not financial advice."
        }
        if let result = outcome.prospective, let target = outcome.targetPrice {
            return "What if \(outcome.asset.name) (\(outcome.asset.symbol)) hits "
                + "\(CurrencyFormat.money(target, code: currencyCode))? \(invested) would be worth "
                + "\(CurrencyFormat.money(result.projectedValue, code: currencyCode)) "
                + "(\(CurrencyFormat.signedPercent(result.gainLossPct))). — WhatIfWallet. Not financial advice."
        }
        return ""
    }
}
