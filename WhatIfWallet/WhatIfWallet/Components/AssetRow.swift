import SwiftUI

/// Name, ticker and exchange for search results and pickers.
struct AssetRow: View {
    var asset: AssetSearchResult

    var body: some View {
        HStack(spacing: 12) {
            AssetBadge(asset: asset)
            VStack(alignment: .leading, spacing: 2) {
                Text(asset.name)
                    .font(.body)
                    .lineLimit(1)
                Text([asset.symbol, asset.exchange].compactMap(\.self).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Circular ticker badge.
struct AssetBadge: View {
    var asset: AssetSearchResult
    var size: CGFloat = 40

    var body: some View {
        Text(String(asset.symbol.prefix(4)))
            .font(.caption2.weight(.bold))
            .minimumScaleFactor(0.6)
            .lineLimit(1)
            .padding(4)
            .frame(width: size, height: size)
            .foregroundStyle(.white)
            .background {
                Circle().fill(asset.assetType == .crypto ? AppColor.brandTeal : AppColor.brandIndigo)
            }
            .accessibilityHidden(true)
    }
}

/// The tappable "asset chip" on the calculator input screens (TRD Section 9.4).
struct AssetChip: View {
    var asset: AssetSearchResult?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let asset {
                    AssetBadge(asset: asset, size: 32)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(asset.symbol).font(.headline)
                        Text(asset.name).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                } else {
                    AppIcon.search.image
                    Text("Choose an asset").font(.headline)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(asset.map { "Asset: \($0.name), \($0.symbol)" } ?? "Choose an asset")
        .accessibilityHint("Opens asset search")
    }
}
