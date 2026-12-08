import Charts
import SwiftUI

/// Profit if the team wins, by entry price, with rules at the starting price and at $0
/// (TRD Section 16.3.5). The loss if they lose is the full cost at every price.
struct ProfitLadderChart: View {
    var results: [PredictionResult]
    var startingPrice: Double?

    var body: some View {
        Chart {
            ForEach(results, id: \.entryPrice) { result in
                LineMark(x: .value("Entry price", result.entryPrice * 100),
                         y: .value("Profit if win", result.profitIfWin),
                         series: .value("Series", "profit"))
                    .foregroundStyle(AppColor.accentGold)
                    .lineStyle(StrokeStyle(lineWidth: 2))
                    .symbol(.circle)
                LineMark(x: .value("Entry price", result.entryPrice * 100),
                         y: .value("Loss if lose", result.lossIfLose),
                         series: .value("Series", "loss"))
                    .foregroundStyle(AppColor.lossCoral)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 3]))
                    .symbol(.square)
            }
            RuleMark(y: .value("Break even", 0))
                .foregroundStyle(.secondary.opacity(0.6))
            if let startingPrice {
                RuleMark(x: .value("Starting price", startingPrice * 100))
                    .foregroundStyle(AppColor.brandTeal.opacity(0.7))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Start").font(.caption2).foregroundStyle(.secondary)
                    }
            }
        }
        .chartXAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let cents = value.as(Double.self) { Text("\(Int(cents))¢") }
                }
            }
        }
        .chartYAxis {
            AxisMarks { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) { Text(CurrencyFormat.money(amount)) }
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var accessibilitySummary: String {
        guard let first = results.first, let last = results.last else { return "No scenarios" }
        return "Profit if they win falls from \(CurrencyFormat.money(first.profitIfWin)) at "
            + "\(PredictionFormat.cents(first.entryPrice)) to \(CurrencyFormat.money(last.profitIfWin)) at "
            + "\(PredictionFormat.cents(last.entryPrice))."
    }
}

/// Contract price history (0–100¢) with a rule at tip-off.
struct ContractHistoryChart: View {
    var points: [ContractPricePointDTO]
    var startTime: Date

    @State private var selectedTime: Date?

    private var selectedPoint: ContractPricePointDTO? {
        guard let selectedTime else { return nil }
        return points.min { abs($0.time.timeIntervalSince(selectedTime)) < abs($1.time.timeIntervalSince(selectedTime)) }
    }

    var body: some View {
        Chart {
            ForEach(points, id: \.time) { point in
                LineMark(x: .value("Time", point.time), y: .value("Price", point.price * 100))
                    .foregroundStyle(AppColor.brandTeal)
                    .interpolationMethod(.stepEnd)
            }
            if let first = points.first?.time, let last = points.last?.time, (first...last).contains(startTime) {
                RuleMark(x: .value("Tip-off", startTime))
                    .foregroundStyle(.secondary.opacity(0.6))
                    .annotation(position: .top, alignment: .leading) {
                        Text("Tip-off").font(.caption2).foregroundStyle(.secondary)
                    }
            }
            if let selectedPoint {
                RuleMark(x: .value("Selected", selectedPoint.time))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .annotation(position: .top, overflowResolution: .init(x: .fit, y: .disabled)) {
                        VStack(spacing: 2) {
                            Text(PredictionFormat.cents(selectedPoint.price))
                                .font(.caption.weight(.semibold).monospacedDigit())
                            Text(selectedPoint.time.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(6)
                        .background { RoundedRectangle(cornerRadius: 8).fill(.background) }
                    }
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 25, 50, 75, 100]) { value in
                AxisGridLine()
                AxisValueLabel { if let cents = value.as(Int.self) { Text("\(cents)¢") } }
            }
        }
        .chartXSelection(value: $selectedTime)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(points.last.map { "Contract price history, latest \(PredictionFormat.cents($0.price))" }
                            ?? "No price history")
    }
}

#Preview {
    let results = PredictionCalculator.ladder(entryPrices: [0.45, 0.50, 0.55, 0.62, 0.70], amount: 100,
                                              contracts: nil, startingPrice: 0.55, fees: FeeModel.robinhood.schedule)
    ProfitLadderChart(results: results, startingPrice: 0.55)
        .frame(height: 220)
        .padding()
}
