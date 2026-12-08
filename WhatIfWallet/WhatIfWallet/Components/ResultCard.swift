import SwiftUI

/// Hero card for a calculated result: animated value plus gain/loss (TRD Sections 9.2–9.4).
struct ResultCard: View {
    var title: String
    var value: Double
    var gainLossAbs: Double
    var gainLossPct: Double
    var caption: String?
    var currencyCode: String = "USD"

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayedValue: Double = 0

    var body: some View {
        VStack(spacing: 10) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
            Text(CurrencyFormat.money(displayedValue, code: currencyCode))
                .font(AppFont.heroValue)
                .monospacedDigit()
                .minimumScaleFactor(0.5)
                .lineLimit(1)
                .contentTransition(.numericText(value: displayedValue))
                .accessibilityLabel(CurrencyFormat.money(value, code: currencyCode))
            GainLossLabel(amount: gainLossAbs, percent: gainLossPct, currencyCode: currencyCode, font: .headline)
            if let caption {
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .cardSurface()
        .onAppear(perform: reveal)
        .onChange(of: value) { reveal() }
        .accessibilityElement(children: .combine)
    }

    /// Count-up reveal, skipped under Reduce Motion (TRD Section 9.3).
    private func reveal() {
        if reduceMotion {
            displayedValue = value
        } else {
            withAnimation(.spring(duration: 0.9)) {
                displayedValue = value
            }
        }
    }
}

/// A label / value row in a result breakdown.
struct BreakdownRow: View {
    var label: String
    var value: String

    var body: some View {
        LabeledContent(label) {
            Text(value).monospacedDigit()
        }
    }
}

#Preview {
    ResultCard(title: "Your investment would be worth", value: 12_345.67, gainLossAbs: 2_345.67,
               gainLossPct: 23.4, caption: "CAGR +4.2% / yr")
        .padding()
}
