import Foundation

struct ProspectiveResult: Sendable, Equatable, Hashable {
    let quantity, currentValue, projectedValue, gainLossAbs, gainLossPct, pctChangeNeeded: Double
}

/// "What if it hits $X?" — pure function, no side effects (TRD Section 6.2).
enum ProspectiveCalculator {
    /// - Parameters:
    ///   - amount: Money invested today at `currentPrice`. Takes precedence over `quantity`.
    ///   - quantity: Units held, used when `amount` is `nil`.
    static func calculate(amount: Double?, quantity: Double?,
                          currentPrice: Double, targetPrice: Double) -> ProspectiveResult {
        let units: Double
        if let amount, currentPrice > 0 {
            units = amount / currentPrice
        } else {
            units = quantity ?? 0
        }

        let currentValue = units * currentPrice
        let projectedValue = units * targetPrice
        let gainLossAbs = projectedValue - currentValue

        return ProspectiveResult(
            quantity: units,
            currentValue: currentValue,
            projectedValue: projectedValue,
            gainLossAbs: gainLossAbs,
            gainLossPct: currentValue > 0 ? (gainLossAbs / currentValue) * 100 : 0,
            pctChangeNeeded: pctChangeNeeded(currentPrice: currentPrice, targetPrice: targetPrice)
        )
    }

    /// The live "needs +X%" hint on the prospective input screen.
    static func pctChangeNeeded(currentPrice: Double, targetPrice: Double) -> Double {
        guard currentPrice > 0 else { return 0 }
        return ((targetPrice - currentPrice) / currentPrice) * 100
    }
}
