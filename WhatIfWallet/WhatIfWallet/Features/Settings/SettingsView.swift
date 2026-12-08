import SwiftData
import SwiftUI

/// Appearance, currency, data (export / backup / restore / cache) and About (TRD Section 9.4).
struct SettingsView: View {
    @AppStorage(AppSettings.Key.theme) private var theme = ThemePreference.system.rawValue
    @AppStorage(AppSettings.Key.currencyCode) private var currencyCode = "USD"
    @Environment(\.modelContext) private var context
    @Environment(\.marketData) private var marketData
    @Environment(\.predictions) private var predictions
    @AppStorage(AppSettings.Key.predictionFeeModel) private var predictionFeeModel = FeeModel.robinhood.rawValue
    @AppStorage(AppSettings.Key.predictionProvider) private var predictionProvider = PredictionProvider.kalshi.rawValue

    @State private var isConfirmingClearCache = false
    @State private var statusMessage: String?

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $theme) {
                    ForEach(ThemePreference.allCases) { Text($0.title).tag($0.rawValue) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                Picker("Currency", selection: $currencyCode) {
                    ForEach(AppSettings.supportedCurrencies, id: \.self) { Text($0).tag($0) }
                }
            } footer: {
                Text("The free market data sources WhatIfWallet uses quote prices in US dollars.")
            }

            Section("Data") {
                ShareLink(item: CSVDocument(container: context.container),
                          preview: SharePreview("WhatIfWallet scenarios (CSV)")) {
                    Label("Export CSV", systemImage: AppIcon.export.rawValue)
                }
                Button(role: .destructive) {
                    isConfirmingClearCache = true
                } label: {
                    Label("Clear Price Cache", systemImage: AppIcon.trash.rawValue)
                }
            }

            Section {
                Picker("Fees", selection: $predictionFeeModel) {
                    ForEach(FeeModel.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Picker("Data source", selection: $predictionProvider) {
                    Text(PredictionProvider.kalshi.title).tag(PredictionProvider.kalshi.rawValue)
                    Text(PredictionProvider.polymarket.title).tag(PredictionProvider.polymarket.rawValue)
                }
                ShareLink(item: PredictionCSVDocument(container: context.container),
                          preview: SharePreview("WhatIfWallet prediction scenarios (CSV)")) {
                    Label("Export Prediction CSV", systemImage: AppIcon.export.rawValue)
                }
            } header: {
                Text("Predictions")
            } footer: {
                Text("Fees are estimates from published schedules and may change. Kalshi is the exchange Robinhood uses; Polymarket prices can differ.")
            }

            BackupSectionView()

            Section("About") {
                Text("Crypto prices from CoinGecko, Coinbase and CryptoCompare. Stock prices from Twelve Data, Finnhub and Alpha Vantage. Prediction market data from Kalshi and Polymarket.")
                    .font(.footnote)
                Text(PredictionCopy.disclaimer)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Text("WhatIfWallet is for illustration and education only. It is not financial advice, and past performance doesn't predict future results.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                NavigationLink("Privacy Policy") { PrivacyPolicyView() }
                LabeledContent("Version", value: "\(AppSettings.appVersion) (\(AppSettings.buildNumber))")
            }
        }
        .navigationTitle("Settings")
        .confirmationDialog("Clear cached prices?", isPresented: $isConfirmingClearCache, titleVisibility: .visible) {
            Button("Clear Price Cache", role: .destructive) { clearCache() }
        } message: {
            Text("Saved scenarios and your watchlist are kept. Prices download again when needed.")
        }
        .alert("Price Cache", isPresented: Binding(presenting: $statusMessage)) {
            Button("OK") { statusMessage = nil }
        } message: {
            Text(statusMessage ?? "")
        }
    }

    private func clearCache() {
        guard let marketData else { return }
        Task {
            do {
                try await marketData.clearPriceCache()
                try await predictions?.clearCache()
                statusMessage = "Cached prices were cleared."
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }
}

struct PrivacyPolicyView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("WhatIfWallet doesn't collect personal information. There is no account and no analytics.")
                Text("Your scenarios, watchlist and settings are stored only on this device. Backups are files you create and keep wherever you choose.")
                Text("To fetch prices, the app sends asset symbols and dates to the market data providers listed in Settings › About, and requests public NBA game prices from Kalshi and Polymarket. No other network requests are made.")
            }
            .padding()
        }
        .navigationTitle("Privacy Policy")
    }
}
