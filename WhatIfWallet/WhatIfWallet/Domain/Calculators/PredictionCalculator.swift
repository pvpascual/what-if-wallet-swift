import Foundation

struct PredictionResult: Sendable, Equatable, Hashable {
    let entryPrice: Double
    let contracts: Int
    /// `contracts × entryPrice`, before fees.
    let contractCost: Double
    let buyFees: Double
    let totalCost: Double
    /// `contracts × $1.00` less any settlement fee.
    let payoutIfWin: Double
    let profitIfWin: Double
    let returnPctIfWin: Double
    /// Negative: contracts settle at $0 and the whole cost is lost.
    let lossIfLose: Double
    /// The market's view: the price itself (0.62 → 62%).
    let impliedProbability: Double
    /// Win rate needed to break even after fees.
    let breakEvenProbability: Double
    /// `entryPrice − startingPrice`, e.g. +0.07 for "+7¢ vs. starting price".
    let priceChangeFromStart: Double
    /// `inputAmount − totalCost` when sized by amount, else 0.
    let leftoverCash: Double
    /// Set when an exit price is given: profit from selling before the game ends.
    let profitIfSold: Double?
    /// Set when the user gives their own win probability.
    let expectedValue: Double?

    var totalFees: Double { buyFees }
}

/// "What if I bet on this team at this price?" — pure functions, no side effects
/// (TRD Section 16.3.3). Contracts pay $1.00 if the backed team wins and $0 otherwise.
enum PredictionCalculator {
    static let minPrice = 0.01
    static let maxPrice = 0.99

    static func isValidPrice(_ price: Double) -> Bool {
        price >= minPrice - 1e-9 && price <= maxPrice + 1e-9
    }

    /// - Parameters:
    ///   - amount: Money to spend. Buys the largest whole number of contracts that fits after
    ///     fees. Takes precedence over `contracts`.
    ///   - contracts: Number of contracts, used when `amount` is `nil`.
    ///   - exitPrice: Optional price to sell at before the game ends.
    ///   - userWinProbability: Optional 0...1 estimate for expected value.
    static func calculate(amount: Double?, contracts: Int?, startingPrice: Double, entryPrice: Double,
                          exitPrice: Double? = nil, userWinProbability: Double? = nil,
                          fees: FeeSchedule) -> PredictionResult {
        let price = Money.decimal(entryPrice)
        let count: Int
        if let amount {
            count = contractsAffordable(amount: amount, price: entryPrice, fees: fees)
        } else {
            count = max(0, contracts ?? 0)
        }

        let contractCost = Decimal(count) * price
        let buyFees = fees.feeDecimal(contracts: count, price: entryPrice)
        let totalCost = contractCost + buyFees
        let payout = Decimal(count) - fees.settlementFee(contracts: count)
        let profitIfWin = payout - totalCost
        let totalCostValue = Money.double(totalCost)
        let payoutValue = Money.double(payout)

        let profitIfSold: Double? = exitPrice.map { exit in
            let proceeds = Decimal(count) * Money.decimal(exit) - fees.feeDecimal(contracts: count, price: exit)
            return Money.double(proceeds - totalCost)
        }
        let expectedValue: Double? = userWinProbability.map { q in
            q * Money.double(profitIfWin) + (1 - q) * -totalCostValue
        }

        return PredictionResult(
            entryPrice: entryPrice,
            contracts: count,
            contractCost: Money.double(contractCost),
            buyFees: Money.double(buyFees),
            totalCost: totalCostValue,
            payoutIfWin: payoutValue,
            profitIfWin: Money.double(profitIfWin),
            returnPctIfWin: totalCostValue > 0 ? Money.double(profitIfWin) / totalCostValue * 100 : 0,
            lossIfLose: -totalCostValue,
            impliedProbability: entryPrice,
            breakEvenProbability: payoutValue > 0 ? totalCostValue / payoutValue : 0,
            priceChangeFromStart: entryPrice - startingPrice,
            leftoverCash: amount.map { max(0, $0 - totalCostValue) } ?? 0,
            profitIfSold: profitIfSold,
            expectedValue: expectedValue
        )
    }

    /// One result per entry price, for the scenario ladder (TRD Section 16.3.5).
    static func ladder(entryPrices: [Double], amount: Double?, contracts: Int?, startingPrice: Double,
                       fees: FeeSchedule) -> [PredictionResult] {
        entryPrices.map {
            calculate(amount: amount, contracts: contracts, startingPrice: startingPrice,
                      entryPrice: $0, fees: fees)
        }
    }

    /// Default ladder: the starting price ±5¢ and ±10¢, clamped to 1¢…99¢.
    static func defaultLadderPrices(around startingPrice: Double) -> [Double] {
        let cents = Int((startingPrice * 100).rounded())
        let values = [-10, -5, 0, 5, 10].map { cents + $0 }.filter { (1...99).contains($0) }
        return Array(Set(values)).sorted().map { Double($0) / 100 }
    }

    /// The largest whole number of contracts whose cost plus fees fits within `amount`.
    static func contractsAffordable(amount: Double, price: Double, fees: FeeSchedule) -> Int {
        guard amount > 0, price > 0 else { return 0 }
        let budget = Money.decimal(amount)
        let unit = Money.decimal(price)
        func cost(_ count: Int) -> Decimal {
            Decimal(count) * unit + fees.feeDecimal(contracts: count, price: price)
        }
        // A one-contract order carries the most rounding per contract, so this is a lower bound.
        let perContractCeiling = Money.double(cost(1))
        var count = perContractCeiling > 0 ? Int((amount / perContractCeiling).rounded(.down)) : 0
        while count > 0, cost(count) > budget { count -= 1 }
        while cost(count + 1) <= budget { count += 1 }
        return count
    }
}
