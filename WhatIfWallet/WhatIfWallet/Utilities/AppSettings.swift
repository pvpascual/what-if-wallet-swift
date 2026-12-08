import Foundation

/// UserDefaults keys and helpers (TRD Section 4.3).
enum AppSettings {
    enum Key {
        static let theme = "theme"
        static let currencyCode = "currencyCode"
        static let hasCompletedOnboarding = "hasCompletedOnboarding"
        static let lastBackupAt = "lastBackupAt"
        static let backupNudgeDismissedAt = "backupNudgeDismissedAt"
        /// `FeeModel.rawValue` used by the prediction calculator (TRD Section 16.3.5).
        static let predictionFeeModel = "predictionFeeModel"
        /// `PredictionProvider.rawValue` tried first for prediction-market data.
        static let predictionProvider = "predictionProvider"
    }

    static func preferredPredictionProvider(defaults: UserDefaults = .standard) -> PredictionProvider {
        defaults.string(forKey: Key.predictionProvider).flatMap(PredictionProvider.init(rawValue:)) ?? .kalshi
    }

    static func predictionFeeModel(defaults: UserDefaults = .standard) -> FeeModel {
        defaults.string(forKey: Key.predictionFeeModel).flatMap(FeeModel.init(rawValue:)) ?? .robinhood
    }

    /// Free-tier price sources quote in US dollars, so v1 only offers USD.
    static let supportedCurrencies = ["USD"]

    /// Show the backup nudge when the last backup is older than this.
    static let backupNudgeInterval: TimeInterval = 14 * 86_400

    static var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }

    static func currentSettingsDTO(defaults: UserDefaults = .standard) -> SettingsDTO {
        SettingsDTO(theme: defaults.string(forKey: Key.theme) ?? ThemePreference.system.rawValue,
                    currency: defaults.string(forKey: Key.currencyCode) ?? "USD",
                    predictionFeeModel: predictionFeeModel(defaults: defaults).rawValue,
                    predictionProvider: preferredPredictionProvider(defaults: defaults).rawValue)
    }

    /// Applies backup settings. Missing or unknown values keep their current values.
    static func apply(_ settings: SettingsDTO, defaults: UserDefaults = .standard) {
        if let theme = settings.theme, ThemePreference(rawValue: theme) != nil {
            defaults.set(theme, forKey: Key.theme)
        }
        if let currency = settings.currency, supportedCurrencies.contains(currency) {
            defaults.set(currency, forKey: Key.currencyCode)
        }
        if let fee = settings.predictionFeeModel, FeeModel(rawValue: fee) != nil {
            defaults.set(fee, forKey: Key.predictionFeeModel)
        }
        if let provider = settings.predictionProvider, let value = PredictionProvider(rawValue: provider), value != .manual {
            defaults.set(provider, forKey: Key.predictionProvider)
        }
    }

    /// The nudge appears only with ≥1 saved scenario, a stale (or missing) backup, and not
    /// dismissed since the last backup was due (TRD Section 7.2.5).
    static func shouldShowBackupNudge(scenarioCount: Int, lastBackupAt: Double?,
                                      dismissedAt: Double?, now: Date = .now) -> Bool {
        guard scenarioCount > 0 else { return false }
        let nowInterval = now.timeIntervalSince1970
        if let lastBackupAt, nowInterval - lastBackupAt < backupNudgeInterval { return false }
        if let dismissedAt, nowInterval - dismissedAt < backupNudgeInterval { return false }
        return true
    }
}
