import SwiftUI

/// Color tokens backed by asset catalog color sets with Any / Dark appearances (TRD Section 8.2).
enum AppColor {
    static let brandIndigo = Color("BrandIndigo")
    static let brandTeal = Color("BrandTeal")
    static let accentGold = Color("AccentGold")
    static let lossCoral = Color("LossCoral")
    static let backgroundPrimary = Color("BackgroundPrimary")
    static let textPrimary = Color("TextPrimary")

    /// Gains are gold, losses coral (TRD Section 9.3). Never used alone — always with sign + arrow.
    static func gainLoss(_ value: Double) -> Color {
        value < 0 ? lossCoral : accentGold
    }
}

/// Every hero / illustration spot goes through this enum instead of raw image names (TRD Section 8.3).
///
/// No raster artwork exists yet, so each case renders an on-brand gradient. When final art lands,
/// give the case an image set name and have `background` return `Image(name)` — no view changes.
enum ImageAsset {
    // TODO(design): Replace with final generated artwork — see TRD Section 8 / ASSET_MANIFEST.md.
    case homeHero
    // TODO(design): Replace with final generated artwork — see TRD Section 8 / ASSET_MANIFEST.md.
    case retrospectiveBackground
    // TODO(design): Replace with final generated artwork — see TRD Section 8 / ASSET_MANIFEST.md.
    case prospectiveBackground
    // TODO(design): Replace with final generated artwork — see TRD Section 8 / ASSET_MANIFEST.md.
    case onboarding(step: Int)

    var gradient: LinearGradient {
        switch self {
        case .homeHero:
            LinearGradient(colors: [AppColor.brandIndigo, AppColor.brandTeal.opacity(0.85)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        case .retrospectiveBackground:
            LinearGradient(colors: [AppColor.brandIndigo, AppColor.brandIndigo.opacity(0.7)],
                           startPoint: .top, endPoint: .bottom)
        case .prospectiveBackground:
            LinearGradient(colors: [AppColor.brandTeal, AppColor.brandIndigo],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        case .onboarding(let step):
            LinearGradient(
                colors: step == 2
                    ? [AppColor.brandTeal, AppColor.brandIndigo]
                    : [AppColor.brandIndigo, AppColor.brandTeal],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
        }
    }

    /// The view used wherever this asset appears.
    var background: some View {
        Rectangle().fill(gradient)
    }
}
