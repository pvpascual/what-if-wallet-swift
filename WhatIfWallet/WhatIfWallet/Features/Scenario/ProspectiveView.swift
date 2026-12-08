import SwiftUI

/// "What if it hits $X?" input screen with the live "needs +X%" hint (TRD Section 9.4).
struct ProspectiveView: View {
    @Environment(\.marketData) private var marketData
    @State private var model: ScenarioViewModel
    @State private var isPickingAsset = false
    @State private var showResult = false
    @FocusState private var isInputFocused: Bool

    init(request: CalculatorRequest) {
        // No initial value on the declaration: `@State` is a macro in SDK 27 (see state-macro notes).
        _model = State(initialValue: ScenarioViewModel(request: request))
    }

    var body: some View {
        Form {
            ScenarioInputSections(model: model, focus: $isInputFocused, isPickingAsset: $isPickingAsset)

            Section {
                TextField("Target price", text: $model.targetPriceText)
                    .keyboardType(.decimalPad)
                    .focused($isInputFocused)
                    .font(AppFont.cardValue)

                if let quote = model.quote {
                    LabeledContent("Current price") {
                        Text(CurrencyFormat.money(quote.currentPrice, code: model.asset?.currency ?? "USD"))
                            .monospacedDigit()
                    }
                } else if let error = model.quoteError {
                    Label(error.localizedDescription, systemImage: AppIcon.stale.rawValue)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else if model.asset != nil {
                    LabeledContent("Current price") {
                        Text("$000.00").redacted(reason: .placeholder)
                    }
                }

                if let needed = model.pctChangeNeeded {
                    HStack {
                        Text("Needs")
                        GainLossLabel(percent: needed)
                        Text("from today")
                    }
                    .font(.subheadline)
                    .accessibilityElement(children: .combine)
                }
            } header: {
                Text("What price do you have in mind?")
            } footer: {
                if let message = model.targetMessage, !model.targetPriceText.isEmpty {
                    Text(message)
                }
            }

            Section {
                CalculateButton(isEnabled: model.isValid) {
                    isInputFocused = false
                    showResult = true
                    Task { await model.calculate(using: marketData) }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background { ImageAsset.prospectiveBackground.background.opacity(0.12).ignoresSafeArea() }
        .navigationTitle(ScenarioType.prospective.question)
        .navigationBarTitleDisplayMode(.inline)
        .decimalPadDoneButton(focus: $isInputFocused)
        .sheet(isPresented: $isPickingAsset) {
            AssetPickerSheet { model.asset = $0 }
        }
        .navigationDestination(isPresented: $showResult) {
            ResultView(model: model)
        }
        .task(id: model.asset) {
            await model.loadQuote(using: marketData)
        }
    }
}
