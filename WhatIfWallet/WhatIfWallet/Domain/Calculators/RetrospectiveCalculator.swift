import Foundation

struct RetrospectiveResult: Sendable, Equatable, Hashable {
    let quantity, computedValue, gainLossAbs, gainLossPct: Double
    /// `nil` when yearsElapsed <= 0.
    let cagrPct: Double?
    let yearsElapsed: Double
}

/// "What if I had invested?" — pure function, no side effects (TRD Section 6.1).
enum RetrospectiveCalculator {
    /// - Parameters:
    ///   - amount: Money invested at `referencePrice`. Takes precedence over `quantity`.
    ///   - quantity: Units bought, used when `amount` is `nil`.
    ///   - today: Injected for deterministic tests.
    static func calculate(amount: Double?, quantity: Double?, referencePrice: Double,
                          currentPrice: Double, referenceDate: Date,
                          today: Date = .now) -> RetrospectiveResult {
        let units: Double
        if let amount, referencePrice > 0 {
            units = amount / referencePrice
        } else {
            units = quantity ?? 0
        }

        let costBasis = units * referencePrice
        let computedValue = units * currentPrice
        let gainLossAbs = computedValue - costBasis
        let gainLossPct = costBasis > 0 ? (gainLossAbs / costBasis) * 100 : 0
        let years = CAGR.yearsElapsed(from: referenceDate, to: today)

        return RetrospectiveResult(
            quantity: units,
            computedValue: computedValue,
            gainLossAbs: gainLossAbs,
            gainLossPct: gainLossPct,
            cagrPct: CAGR.percent(startValue: costBasis, endValue: computedValue, years: years),
            yearsElapsed: years
        )
    }
}
