import SwiftUI

/// Formatting for contract prices, which are dollars from 0.01 to 0.99 (TRD Section 16.3.3).
enum PredictionFormat {
    /// 0.62 → "62¢". Sub-cent prices keep one decimal (0.625 → "62.5¢").
    static func cents(_ price: Double) -> String {
        (price * 100).formatted(.number.precision(.fractionLength(0...1))) + "¢"
    }

    /// 0.62 → "62%".
    static func probability(_ value: Double) -> String {
        value.formatted(.percent.precision(.fractionLength(0...1)))
    }

    /// +0.07 → "+7¢", −0.05 → "−5¢".
    static func signedCents(_ delta: Double) -> String {
        (delta * 100).formatted(.number.precision(.fractionLength(0...1)).sign(strategy: .always(includingZero: false))) + "¢"
    }

    /// Text for a cents input field (0.62 → "62").
    static func centsInput(_ price: Double?) -> String {
        guard let price else { return "" }
        return (price * 100).formatted(.number.grouping(.never).precision(.fractionLength(0...1)))
    }

    static func contracts(_ count: Int) -> String {
        "\(count.formatted()) \(count == 1 ? "contract" : "contracts")"
    }
}

/// "62¢ · 62%" — a contract price and its implied probability.
struct ContractPriceLabel: View {
    var price: Double?
    var font: Font = .body

    var body: some View {
        if let price {
            HStack(spacing: 4) {
                Text(PredictionFormat.cents(price))
                    .fontWeight(.semibold)
                    .contentTransition(.numericText(value: price))
                Text("· \(PredictionFormat.probability(price))")
                    .foregroundStyle(.secondary)
            }
            .font(font.monospacedDigit())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(PredictionFormat.cents(price)), \(PredictionFormat.probability(price)) implied chance")
        } else {
            Text("—")
                .font(font)
                .foregroundStyle(.secondary)
                .accessibilityLabel("No price")
        }
    }
}

/// Pending / Won / Lost / Void, shown with an icon and text (never color alone).
struct OutcomeBadge: View {
    var outcome: PredictionOutcome

    var body: some View {
        Label(outcome.title, systemImage: AppIcon.outcome(outcome).rawValue)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(color)
            .background(color.opacity(0.15), in: .capsule)
    }

    private var color: Color {
        switch outcome {
        case .won: AppColor.accentGold
        case .lost: AppColor.lossCoral
        case .pending, .void: .secondary
        }
    }
}

/// "LIVE" capsule for games in progress.
struct LiveBadge: View {
    var body: some View {
        Label("Live", systemImage: AppIcon.live.rawValue)
            .font(.caption2.weight(.bold))
            .textCase(.uppercase)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .foregroundStyle(.white)
            .background(AppColor.lossCoral, in: .capsule)
    }
}

#Preview {
    VStack(spacing: 12) {
        ContractPriceLabel(price: 0.62)
        ContractPriceLabel(price: nil)
        OutcomeBadge(outcome: .won)
        OutcomeBadge(outcome: .lost)
        OutcomeBadge(outcome: .pending)
        LiveBadge()
    }
}
