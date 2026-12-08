import SwiftUI

/// Search-bar-styled button on Home that opens the full Asset Search screen.
struct AssetSearchField: View {
    var prompt: String = "Search stocks or crypto"
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                AppIcon.search.image
                Text(prompt)
                Spacer(minLength: 0)
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .contentShape(.rect)
            .cardSurface(cornerRadius: 16)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(prompt)
        .accessibilityAddTraits(.isSearchField)
    }
}
