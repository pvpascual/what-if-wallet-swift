import SwiftUI

/// Home / History / Watchlist / Predictions / Settings, with the onboarding gate
/// (TRD Sections 9.3–9.4 and 16.3.5).
struct RootTabView: View {
    @State private var router = AppRouter()
    @State private var network = NetworkMonitor()
    @AppStorage(AppSettings.Key.hasCompletedOnboarding) private var hasCompletedOnboarding = false

    var body: some View {
        TabView(selection: $router.selectedTab) {
            Tab("Home", systemImage: AppIcon.home.rawValue, value: AppTab.home) {
                NavigationStack(path: $router.homePath) {
                    HomeView().appDestinations()
                }
            }
            Tab("History", systemImage: AppIcon.history.rawValue, value: AppTab.history) {
                NavigationStack(path: $router.historyPath) {
                    HistoryView().appDestinations()
                }
            }
            Tab("Watchlist", systemImage: AppIcon.watchlist.rawValue, value: AppTab.watchlist) {
                NavigationStack(path: $router.watchlistPath) {
                    WatchlistView().appDestinations()
                }
            }
            Tab("Predictions", systemImage: AppIcon.predictions.rawValue, value: AppTab.predictions) {
                NavigationStack(path: $router.predictionsPath) {
                    PredictionsView().appDestinations()
                }
            }
            Tab("Settings", systemImage: AppIcon.settings.rawValue, value: AppTab.settings) {
                NavigationStack {
                    SettingsView()
                }
            }
        }
        .minimizeTabBarOnScroll()
        .environment(router)
        .environment(network)
        .fullScreenCover(isPresented: .constant(!hasCompletedOnboarding)) {
            OnboardingView { hasCompletedOnboarding = true }
        }
    }
}
