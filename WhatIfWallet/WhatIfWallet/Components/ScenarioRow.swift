import SwiftUI

/// A saved scenario in History and on Home.
struct ScenarioRow: View {
    var scenario: Scenario
    var currencyCode: String = "USD"

    var body: some View {
        HStack(spacing: 12) {
            if let asset = scenario.asset {
                AssetBadge(asset: asset.searchResult)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text(scenario.asset?.symbol ?? "—").font(.headline)
                    AppIcon.scenarioType(scenario.scenarioType).image
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(scenario.scenarioType.displayName)
                    if scenario.isFavorite {
                        AppIcon.favoriteActive.image
                            .font(.caption)
                            .foregroundStyle(AppColor.lossCoral)
                            .accessibilityLabel("Favorite")
                    }
                }
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 3) {
                Text(CurrencyFormat.money(scenario.computedValue, code: currencyCode))
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                GainLossLabel(percent: scenario.gainLossPct, font: .caption)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var subtitle: String {
        let invested = scenario.inputAmount.map { CurrencyFormat.money($0, code: currencyCode) }
            ?? scenario.inputQuantity.map { "\(CurrencyFormat.quantity($0)) units" } ?? ""
        switch scenario.scenarioType {
        case .retrospective:
            let date = scenario.referenceDate.map { $0.formatted(.dateTime.year().month(.abbreviated).day()) } ?? ""
            return "\(invested) on \(date)"
        case .prospective:
            let target = scenario.targetPrice.map { CurrencyFormat.money($0, code: currencyCode) } ?? ""
            return "\(invested) if it hits \(target)"
        }
    }
}
