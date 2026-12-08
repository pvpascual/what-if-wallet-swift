import SwiftUI

/// A change shown with sign, arrow *and* color — never color alone (TRD Section 9.3).
struct GainLossLabel: View {
    var amount: Double?
    var percent: Double?
    var currencyCode: String = "USD"
    var font: Font = .subheadline

    var body: some View {
        let reference = amount ?? percent ?? 0
        HStack(spacing: 4) {
            (reference < 0 ? AppIcon.loss : AppIcon.gain).image
                .imageScale(.small)
                .accessibilityHidden(true)
            if let amount {
                Text(CurrencyFormat.signedMoney(amount, code: currencyCode))
            }
            if let percent {
                Text(amount == nil
                     ? CurrencyFormat.signedPercent(percent)
                     : "(\(CurrencyFormat.signedPercent(percent)))")
            }
        }
        .font(font.monospacedDigit())
        .fontWeight(.semibold)
        .foregroundStyle(AppColor.gainLoss(reference))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText(reference: reference))
    }

    private func accessibilityText(reference: Double) -> String {
        let direction = reference < 0 ? "Down" : "Up"
        let parts = [
            amount.map { CurrencyFormat.money(abs($0), code: currencyCode) },
            percent.map { CurrencyFormat.percent(abs($0)) },
        ].compactMap(\.self)
        return "\(direction) \(parts.joined(separator: ", "))"
    }
}

/// "Last updated 5 min ago" with a stale badge when older than an hour (TRD Section 5.4).
struct LastUpdatedLabel: View {
    var date: Date
    var isStale: Bool

    var body: some View {
        HStack(spacing: 4) {
            if isStale {
                AppIcon.stale.image
                    .foregroundStyle(AppColor.accentGold)
                    .accessibilityLabel("Data may be outdated")
            }
            Text("Last updated \(date, style: .relative) ago")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
    }
}

/// Shown when connectivity is lost (TRD Section 5.4).
struct OfflineBanner: View {
    var body: some View {
        Label("You're offline — showing last saved data", systemImage: AppIcon.offline.rawValue)
            .font(.footnote.weight(.medium))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .padding(.horizontal)
            .background { AppColor.accentGold.opacity(0.18) }
            .accessibilityAddTraits(.isStaticText)
    }
}

#Preview {
    VStack(spacing: 12) {
        GainLossLabel(amount: 1_234.5, percent: 12.3)
        GainLossLabel(amount: -42, percent: -4.2)
        GainLossLabel(percent: 8)
        LastUpdatedLabel(date: .now.addingTimeInterval(-7_200), isStale: true)
        OfflineBanner()
    }
}
