import Foundation

/// Fee presets for prediction-market contracts (TRD Section 16.3.3).
///
/// Values come from published schedules as of October 2026 and change often — verify against
/// Robinhood's and Kalshi's official fee schedules before release.
enum FeeModel: String, Codable, Sendable, CaseIterable, Identifiable {
    case robinhood, robinhoodGold, kalshi, none

    var id: String { rawValue }

    var title: String {
        switch self {
        case .robinhood: "Robinhood"
        case .robinhoodGold: "Robinhood Gold"
        case .kalshi: "Kalshi"
        case .none: "No fees"
        }
    }

    var schedule: FeeSchedule {
        switch self {
        // Price-weighted commission (since June 1, 2026), capped at 1¢ per contract,
        // plus an exchange fee of up to 1¢ per contract.
        case .robinhood:
            FeeSchedule(commissionRate: 0.10, commissionCapPerContract: 0.01, exchangeFeePerContract: 0.01)
        case .robinhoodGold:
            FeeSchedule(commissionRate: 0.05, commissionCapPerContract: 0.01, exchangeFeePerContract: 0.01)
        // Kalshi taker fee: 0.07 × C × P × (1 − P), rounded up to the cent.
        case .kalshi:
            FeeSchedule(commissionRate: 0.07, commissionCapPerContract: nil, exchangeFeePerContract: 0)
        case .none:
            FeeSchedule(commissionRate: 0, commissionCapPerContract: nil, exchangeFeePerContract: 0)
        }
    }
}

/// Per-order fee rules for binary contracts. Pure value type; no side effects.
struct FeeSchedule: Sendable, Equatable {
    /// `k` in `k × p × (1 − p) × contracts`.
    var commissionRate: Double
    /// Commission cap in dollars per contract (Robinhood: $0.01); `nil` for no cap.
    var commissionCapPerContract: Double?
    var exchangeFeePerContract: Double
    /// Assumed $0 for all presets (TRD Open Question 16.3.10 #2).
    var settlementFeePerContract: Double = 0

    /// Fee for one buy or sell order of `contracts` at `price`.
    func fee(contracts: Int, price: Double) -> Double {
        Money.double(feeDecimal(contracts: contracts, price: price))
    }

    /// Computed in `Decimal` so a $1.56 fee doesn't round up to $1.57 through binary error.
    func feeDecimal(contracts: Int, price: Double) -> Decimal {
        guard contracts > 0 else { return 0 }
        let count = Decimal(contracts)
        let p = Money.decimal(price)
        var commission = Money.decimal(commissionRate) * p * (1 - p) * count
        if let cap = commissionCapPerContract {
            commission = min(commission, Money.decimal(cap) * count)
        }
        return Money.roundUpToCent(commission) + Money.decimal(exchangeFeePerContract) * count
    }

    func settlementFee(contracts: Int) -> Decimal {
        Money.decimal(settlementFeePerContract) * Decimal(contracts)
    }
}

/// Small `Decimal` helpers for exact cent arithmetic.
enum Money {
    /// Converts a `Double` to `Decimal`, rounded to 6 places to drop binary noise (0.62 → 0.62).
    static func decimal(_ value: Double) -> Decimal {
        var raw = Decimal(value)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 6, .plain)
        return rounded
    }

    static func double(_ value: Decimal) -> Double {
        NSDecimalNumber(decimal: value).doubleValue
    }

    static func roundUpToCent(_ value: Decimal) -> Decimal {
        var raw = value
        var rounded = Decimal()
        NSDecimalRound(&rounded, &raw, 2, .up)
        return rounded
    }
}
