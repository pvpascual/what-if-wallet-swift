import SwiftData
import SwiftUI

/// Enter a game by hand: always available, including offline (TRD Section 16.3.5).
struct AddGameView: View {
    var onAdded: (PredictionEventDTO) -> Void

    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var awayCode = "LAL"
    @State private var homeCode = "BOS"
    @State private var startTime = Calendar.current.date(bySettingHour: 19, minute: 30, second: 0, of: .now) ?? .now
    @State private var awayPriceText = ""
    @State private var homePriceText = ""
    @State private var errorMessage: String?
    @FocusState private var isInputFocused: Bool

    private var awayPrice: Double? { PredictionViewModel.price(fromCents: awayPriceText) }
    private var homePrice: Double? { PredictionViewModel.price(fromCents: homePriceText) }

    private var validationMessage: String? {
        if awayCode == homeCode { return "Pick two different teams" }
        for (text, price) in [(awayPriceText, awayPrice), (homePriceText, homePrice)] where !text.isEmpty {
            guard let price, PredictionCalculator.isValidPrice(price) else { return "Contract prices are between 1¢ and 99¢" }
        }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Matchup") {
                    teamPicker("Away", selection: $awayCode)
                    teamPicker("Home", selection: $homeCode)
                    DatePicker("Tip-off", selection: $startTime)
                }
                Section {
                    priceField(awayCode, text: $awayPriceText)
                    priceField(homeCode, text: $homePriceText)
                } header: {
                    Text("Starting prices (optional)")
                } footer: {
                    Text(validationMessage ?? "Each team's contract price before tip-off, in cents. You can also enter it in the calculator.")
                }
            }
            .navigationTitle("Add Game")
            .navigationBarTitleDisplayMode(.inline)
            .decimalPadDoneButton(focus: $isInputFocused)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add)
                        .disabled(validationMessage != nil)
                }
            }
            .alert("Couldn't add the game", isPresented: Binding(presenting: $errorMessage)) {
                Button("OK") { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
        }
    }

    private func teamPicker(_ title: String, selection: Binding<String>) -> some View {
        Picker(title, selection: selection) {
            ForEach(NBATeam.all) { team in
                Text(team.fullName).tag(team.code)
            }
        }
    }

    private func priceField(_ code: String, text: Binding<String>) -> some View {
        LabeledContent(NBATeam.team(code: code)?.fullName ?? code) {
            HStack(spacing: 4) {
                TextField("¢", text: text)
                    .keyboardType(.decimalPad)
                    .focused($isInputFocused)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 80)
                Text("¢").foregroundStyle(.secondary)
            }
        }
    }

    private func add() {
        guard let home = NBATeam.team(code: homeCode), let away = NBATeam.team(code: awayCode) else { return }
        do {
            let game = try PredictionScenarioRepository(context: context).addManualGame(
                homeTeam: home, awayTeam: away, startTime: startTime,
                homeStartingPrice: homePriceText.isEmpty ? nil : homePrice,
                awayStartingPrice: awayPriceText.isEmpty ? nil : awayPrice
            )
            dismiss()
            onAdded(game)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
