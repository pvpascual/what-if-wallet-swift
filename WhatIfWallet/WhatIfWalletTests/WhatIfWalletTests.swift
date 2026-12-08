import Foundation
import Testing
@testable import WhatIfWallet

/// Calculator tests (TRD Sections 6.1–6.4, 11).
struct CalculatorTests {
    private let day: TimeInterval = 86_400

    @Test func retrospectiveWithAmount() {
        let reference = Date(timeIntervalSince1970: 0)
        let today = reference.addingTimeInterval(CAGR.secondsPerYear * 2)
        let result = RetrospectiveCalculator.calculate(amount: 1_000, quantity: nil, referencePrice: 100,
                                                       currentPrice: 400, referenceDate: reference, today: today)
        #expect(result.quantity == 10)
        #expect(result.computedValue == 4_000)
        #expect(result.gainLossAbs == 3_000)
        #expect(result.gainLossPct == 300)
        // Quadrupling over 2 years = doubling per year → 100% CAGR.
        #expect(abs((result.cagrPct ?? 0) - 100) < 1e-9)
        #expect(abs(result.yearsElapsed - 2) < 1e-9)
    }

    @Test func retrospectiveWithQuantityAndLoss() {
        let reference = Date(timeIntervalSince1970: 0)
        let result = RetrospectiveCalculator.calculate(amount: nil, quantity: 2, referencePrice: 50,
                                                       currentPrice: 25, referenceDate: reference,
                                                       today: reference.addingTimeInterval(CAGR.secondsPerYear))
        #expect(result.quantity == 2)
        #expect(result.computedValue == 50)
        #expect(result.gainLossAbs == -50)
        #expect(result.gainLossPct == -50)
        #expect(abs((result.cagrPct ?? 0) - (-50)) < 1e-9)
    }

    @Test func retrospectiveCAGRIsNilWithoutElapsedTime() {
        let now = Date.now
        let result = RetrospectiveCalculator.calculate(amount: 100, quantity: nil, referencePrice: 10,
                                                       currentPrice: 12, referenceDate: now, today: now)
        #expect(result.cagrPct == nil)
    }

    @Test func retrospectiveZeroReferencePriceDoesNotDivideByZero() {
        let now = Date.now
        let result = RetrospectiveCalculator.calculate(amount: 100, quantity: nil, referencePrice: 0,
                                                       currentPrice: 12, referenceDate: now.addingTimeInterval(-day * 400),
                                                       today: now)
        #expect(result.quantity == 0)
        #expect(result.gainLossPct == 0)
        #expect(result.cagrPct == nil)
        #expect(result.gainLossPct.isFinite)
    }

    @Test func prospectiveWithAmount() {
        let result = ProspectiveCalculator.calculate(amount: 500, quantity: nil, currentPrice: 50, targetPrice: 75)
        #expect(result.quantity == 10)
        #expect(result.currentValue == 500)
        #expect(result.projectedValue == 750)
        #expect(result.gainLossAbs == 250)
        #expect(result.gainLossPct == 50)
        #expect(result.pctChangeNeeded == 50)
    }

    @Test func prospectiveWithQuantityBelowCurrentPrice() {
        let result = ProspectiveCalculator.calculate(amount: nil, quantity: 0.5, currentPrice: 60_000, targetPrice: 45_000)
        #expect(result.currentValue == 30_000)
        #expect(result.projectedValue == 22_500)
        #expect(result.gainLossPct == -25)
        #expect(result.pctChangeNeeded == -25)
    }

    @Test(arguments: [(100.0, 150.0, 50.0), (200.0, 100.0, -50.0), (10.0, 10.0, 0.0), (0.0, 10.0, 0.0)])
    func pctChangeNeeded(current: Double, target: Double, expected: Double) {
        #expect(ProspectiveCalculator.pctChangeNeeded(currentPrice: current, targetPrice: target) == expected)
    }

    @Test func cagrRejectsInvalidInputs() {
        #expect(CAGR.percent(startValue: 0, endValue: 10, years: 1) == nil)
        #expect(CAGR.percent(startValue: 10, endValue: 20, years: 0) == nil)
        #expect(CAGR.percent(startValue: 10, endValue: 20, years: -1) == nil)
        #expect(CAGR.percent(startValue: 10, endValue: 10, years: 3) == 0)
    }
}

/// View model validation (TRD Section 6.4).
@MainActor
struct ScenarioValidationTests {
    private let asset = AssetSearchResult(symbol: "BTC", providerID: "bitcoin", name: "Bitcoin", assetType: .crypto)

    @Test func requiresAssetAndPositiveAmount() {
        let model = ScenarioViewModel(request: CalculatorRequest(type: .retrospective))
        #expect(model.assetMessage != nil)
        #expect(!model.isValid)

        model.asset = asset
        #expect(model.amountMessage == "Enter an amount greater than 0")
        model.amountText = "0"
        #expect(!model.isValid)
        model.amountText = "100"
        #expect(model.isValid)
    }

    @Test func amountAllowsTwoDecimalsQuantityAllowsEight() {
        let model = ScenarioViewModel(request: CalculatorRequest(type: .retrospective, asset: asset))
        model.amountText = "10.123"
        #expect(model.amountMessage != nil)
        model.amountText = "10.12"
        #expect(model.amountMessage == nil)

        model.inputMode = .quantity
        model.quantityText = "0.123456789"
        #expect(model.amountMessage != nil)
        model.quantityText = "0.12345678"
        #expect(model.amountMessage == nil)
        // Only the active toggle's value is used.
        #expect(model.effectiveAmount == nil)
        #expect(model.effectiveQuantity == 0.12345678)
    }

    @Test func prospectiveRequiresTargetPrice() {
        let model = ScenarioViewModel(request: CalculatorRequest(type: .prospective, asset: asset, amount: 50))
        #expect(model.targetMessage == "Enter a target price greater than 0")
        model.targetPriceText = "120000"
        #expect(model.targetMessage == nil)
        #expect(model.isValid)
    }

    @Test func prefillFromRequest() {
        let model = ScenarioViewModel(request: CalculatorRequest(type: .prospective, asset: asset,
                                                                 quantity: 0.25, targetPrice: 100_000))
        #expect(model.inputMode == .quantity)
        #expect(model.quantity == 0.25)
        #expect(model.targetPrice == 100_000)
    }
}
