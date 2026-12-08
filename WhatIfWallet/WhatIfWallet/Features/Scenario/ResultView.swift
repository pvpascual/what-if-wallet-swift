import SwiftData
import SwiftUI

/// Calculated result with breakdown, mini chart, Save / Edit / Share (TRD Section 9.4).
struct ResultView: View {
    var model: ScenarioViewModel

    @Environment(\.marketData) private var marketData
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(AppRouter.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var saveError: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch model.phase {
                case .idle, .loading:
                    loading
                case .failed(let error):
                    failure(error)
                case .loaded(let outcome):
                    loaded(outcome)
                        .transition(reduceMotion ? .opacity : .scale(scale: 0.95).combined(with: .opacity))
                }
            }
            .padding()
            .animation(reduceMotion ? nil : .spring, value: model.phase)
        }
        .background {
            (model.scenarioType == .retrospective ? ImageAsset.retrospectiveBackground : .prospectiveBackground)
                .background.opacity(0.15).ignoresSafeArea()
        }
        .navigationTitle("Result")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.outcome != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    ShareLink(item: model.shareSummary()) {
                        Label("Share", systemImage: AppIcon.export.rawValue)
                    }
                }
            }
        }
        .sensoryFeedback(.success, trigger: model.saveCount)
        .alert("Couldn't save scenario", isPresented: Binding(presenting: $saveError)) {
            Button("OK") { saveError = nil }
        } message: {
            Text(saveError ?? "")
        }
    }

    // MARK: States

    private var loading: some View {
        VStack(spacing: 16) {
            ResultCard(title: "Calculating…", value: 12_345.67, gainLossAbs: 1_234, gainLossPct: 12)
                .redacted(reason: .placeholder)
            ChartSkeleton().frame(height: 160)
        }
        .accessibilityLabel("Loading result")
    }

    private func failure(_ error: MarketDataError) -> some View {
        ContentUnavailableView {
            Label(error == .offline ? "You're offline" : "Couldn't get prices",
                  systemImage: error == .offline ? AppIcon.offline.rawValue : AppIcon.error.rawValue)
        } description: {
            Text(error.localizedDescription)
        } actions: {
            Button("Retry") { Task { await model.calculate(using: marketData) } }
                .primaryActionStyle()
            Button("Edit Inputs") { dismiss() }
        }
    }

    @ViewBuilder
    private func loaded(_ outcome: ScenarioViewModel.Outcome) -> some View {
        let currency = outcome.asset.currency
        if let result = outcome.retrospective, let point = outcome.referencePoint {
            ResultCard(title: "Your investment would be worth", value: result.computedValue,
                       gainLossAbs: result.gainLossAbs, gainLossPct: result.gainLossPct,
                       caption: cagrCaption(result), currencyCode: currency)

            GroupBox {
                VStack(spacing: 10) {
                    BreakdownRow(label: "Quantity", value: "\(CurrencyFormat.quantity(result.quantity)) \(outcome.asset.symbol)")
                    BreakdownRow(label: "Invested", value: CurrencyFormat.money(result.quantity * point.close, code: currency))
                    BreakdownRow(label: "Price then", value: CurrencyFormat.money(point.close, code: currency))
                    BreakdownRow(label: "Price today", value: CurrencyFormat.money(outcome.quote.currentPrice, code: currency))
                    Text("Price as of \(DateUtils.priceDayLabel(point.priceDate))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if outcome.series.count > 1 {
                GroupBox("Since then") {
                    PriceChart(points: outcome.series, currencyCode: currency, showsAxes: true)
                        .frame(height: 180)
                }
            }
        } else if let result = outcome.prospective, let target = outcome.targetPrice {
            ResultCard(title: "If it hits \(CurrencyFormat.money(target, code: currency)), you'd have",
                       value: result.projectedValue, gainLossAbs: result.gainLossAbs,
                       gainLossPct: result.gainLossPct,
                       caption: "Price needs to move \(CurrencyFormat.signedPercent(result.pctChangeNeeded))",
                       currencyCode: currency)

            GroupBox {
                VStack(spacing: 10) {
                    BreakdownRow(label: "Quantity", value: "\(CurrencyFormat.quantity(result.quantity)) \(outcome.asset.symbol)")
                    BreakdownRow(label: "Value today", value: CurrencyFormat.money(result.currentValue, code: currency))
                    BreakdownRow(label: "Price today", value: CurrencyFormat.money(outcome.quote.currentPrice, code: currency))
                    BreakdownRow(label: "Target price", value: CurrencyFormat.money(target, code: currency))
                }
            }
        }

        LastUpdatedLabel(date: outcome.quote.lastUpdated, isStale: outcome.quote.isStale())
            .frame(maxWidth: .infinity, alignment: .leading)

        actions
    }

    private var actions: some View {
        VStack(spacing: 12) {
            if model.isSaved {
                Label("Scenario Saved", systemImage: "checkmark.circle.fill")
                    .font(.headline)
                    .foregroundStyle(AppColor.brandTeal)
                Button("View in History") {
                    router.selectedTab = .history
                }
                .secondaryActionStyle()
            } else {
                Button {
                    do {
                        try model.save(in: context)
                    } catch {
                        saveError = error.localizedDescription
                    }
                } label: {
                    Text("Save Scenario").font(.headline).frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .controlSize(.large)
            }

            Button {
                dismiss()
            } label: {
                Text("Edit Inputs").frame(maxWidth: .infinity)
            }
            .secondaryActionStyle()
            .controlSize(.large)

            Text("For illustration only. Not financial advice.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    /// CAGR labeling rules from TRD Section 6.4.
    private func cagrCaption(_ result: RetrospectiveResult) -> String? {
        guard let cagr = result.cagrPct, result.yearsElapsed * 365.25 >= 30 else { return nil }
        let value = CurrencyFormat.signedPercent(cagr)
        return result.yearsElapsed < 1
            ? "\(value) annualized (under 1 year)"
            : "\(value) per year (CAGR)"
    }
}
