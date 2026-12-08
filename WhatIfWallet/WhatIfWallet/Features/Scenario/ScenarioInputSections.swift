import SwiftUI

/// Asset chip + Amount / Quantity toggle shared by both calculators (TRD Sections 6.4 and 9.4).
struct ScenarioInputSections: View {
    @Bindable var model: ScenarioViewModel
    var focus: FocusState<Bool>.Binding
    @Binding var isPickingAsset: Bool

    var body: some View {
        Section {
            AssetChip(asset: model.asset) { isPickingAsset = true }
        } header: {
            Text("Asset")
        } footer: {
            if let message = model.assetMessage {
                Text(message)
            }
        }

        Section {
            Picker("Enter", selection: $model.inputMode) {
                ForEach(ScenarioViewModel.InputMode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)

            // The toggle hides the other field rather than just emptying it.
            switch model.inputMode {
            case .amount:
                HStack {
                    Text(currencySymbol).foregroundStyle(.secondary)
                    TextField("Amount", text: $model.amountText)
                        .keyboardType(.decimalPad)
                        .focused(focus)
                        .font(AppFont.cardValue)
                        .accessibilityLabel("Amount in \(model.asset?.currency ?? "USD")")
                }
            case .quantity:
                HStack {
                    TextField("Quantity", text: $model.quantityText)
                        .keyboardType(.decimalPad)
                        .focused(focus)
                        .font(AppFont.cardValue)
                        .accessibilityLabel("Quantity")
                    if let asset = model.asset {
                        Text(asset.symbol).foregroundStyle(.secondary)
                    }
                }
            }
        } header: {
            Text(model.scenarioType == .retrospective ? "How much would you have invested?" : "How much would you invest?")
        } footer: {
            if let message = model.amountMessage {
                Text(message)
            }
        }
    }

    private var currencySymbol: String {
        let code = model.asset?.currency ?? "USD"
        return Locale.current.currencyCode(for: code)
    }
}

private extension Locale {
    /// The display symbol for a currency code, e.g. "USD" → "$".
    func currencyCode(for code: String) -> String {
        var locale = Locale.Components(locale: self)
        locale.currency = Locale.Currency(code)
        return Locale(components: locale).currencySymbol ?? code
    }
}

/// Primary "Calculate" button. Disabled until the inputs are valid (TRD Section 6.4).
struct CalculateButton: View {
    var isEnabled: Bool
    var action: () -> Void

    @State private var tapCount = 0

    var body: some View {
        Button {
            tapCount += 1
            action()
        } label: {
            Text("Calculate")
                .font(.headline)
                .frame(maxWidth: .infinity)
        }
        .primaryActionStyle()
        .controlSize(.large)
        .disabled(!isEnabled)
        .sensoryFeedback(.impact(weight: .light), trigger: tapCount)
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
    }
}

/// Sheet for changing the calculator's asset.
struct AssetPickerSheet: View {
    var onSelect: (AssetSearchResult) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            AssetSearchView(mode: .select(onSelect))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                }
        }
        .presentationDetents([.medium, .large])
    }
}
