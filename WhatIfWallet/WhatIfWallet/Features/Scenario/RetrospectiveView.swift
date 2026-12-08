import SwiftUI

/// "What if I had invested?" input screen (TRD Section 9.4).
struct RetrospectiveView: View {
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
                DatePicker("Date", selection: $model.referenceDate,
                           in: ScenarioViewModel.earliestReferenceDate...Date.now,
                           displayedComponents: .date)
                    .datePickerStyle(.graphical)
            } header: {
                Text("When would you have bought?")
            } footer: {
                if let message = model.dateMessage {
                    Text(message)
                } else if model.asset?.assetType == .stock {
                    Text("Weekends and market holidays use the previous trading day's close.")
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
        .background { ImageAsset.retrospectiveBackground.background.opacity(0.12).ignoresSafeArea() }
        .navigationTitle(ScenarioType.retrospective.question)
        .navigationBarTitleDisplayMode(.inline)
        .decimalPadDoneButton(focus: $isInputFocused)
        .sheet(isPresented: $isPickingAsset) {
            AssetPickerSheet { model.asset = $0 }
        }
        .navigationDestination(isPresented: $showResult) {
            ResultView(model: model)
        }
    }
}
