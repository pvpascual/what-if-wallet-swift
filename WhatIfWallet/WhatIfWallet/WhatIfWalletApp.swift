import SwiftUI
import SwiftData

@main
struct WhatIfWalletApp: App {
    @State private var store = StoreController()
    @AppStorage(AppSettings.Key.theme) private var theme = ThemePreference.system.rawValue

    init() {
        // UI tests start from a fresh onboarding state. (A `-hasCompletedOnboarding NO` launch
        // argument can't be used: the argument domain would override the app's own writes.)
        if ProcessInfo.processInfo.arguments.contains("-UITestResetOnboarding") {
            UserDefaults.standard.removeObject(forKey: AppSettings.Key.hasCompletedOnboarding)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                switch store.state {
                case .ready(let container, let marketData, let predictions):
                    RootTabView()
                        .modelContainer(container)
                        .environment(\.marketData, marketData)
                        .environment(\.predictions, predictions)
                case .failed(let message):
                    // Never fatalError on a user's data (TRD Section 5.4).
                    StoreRecoveryView(message: message, store: store)
                }
            }
            .tint(AppColor.brandTeal)
            .preferredColorScheme(ThemePreference(rawValue: theme)?.colorScheme)
        }
    }
}
