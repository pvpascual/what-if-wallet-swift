import SwiftUI

enum AppTab: Hashable {
    case home, history, watchlist, predictions, settings
}

/// Inputs to open the prediction calculator with, e.g. from Game Detail or "Re-run at current price".
struct PredictionCalculatorRequest: Hashable {
    var game: PredictionEventDTO
    var teamCode: String
    var amount: Double?
    var contracts: Int?
    var startingPrice: Double?
    var entryPrice: Double?
    var feeModel: FeeModel?
}

/// Inputs to open a calculator with, e.g. from Asset Detail or "Re-run with today's price".
struct CalculatorRequest: Hashable {
    var type: ScenarioType
    var asset: AssetSearchResult?
    var amount: Double?
    var quantity: Double?
    /// Retrospective only.
    var referenceDate: Date?
    /// Prospective only.
    var targetPrice: Double?
}

/// Typed navigation routes shared by every tab's `NavigationStack` (TRD Section 1).
enum AppRoute: Hashable {
    case search
    case asset(AssetSearchResult)
    case calculator(CalculatorRequest)
    // Prediction markets (TRD Section 16.3.5)
    case predictionGame(PredictionEventDTO)
    case predictionCalculator(PredictionCalculatorRequest)
    case predictionTeam(String)
}

/// Cross-tab navigation state, e.g. "View in History" after saving a scenario.
@MainActor
@Observable
final class AppRouter {
    var selectedTab: AppTab = .home
    var homePath = NavigationPath()
    var historyPath = NavigationPath()
    var watchlistPath = NavigationPath()
    var predictionsPath = NavigationPath()
}

extension EnvironmentValues {
    /// Market data with caching. `nil` only in previews that don't set one.
    @Entry var marketData: MarketDataService? = nil
    /// Prediction-market data with caching (TRD Section 16.3). `nil` only in previews.
    @Entry var predictions: PredictionService? = nil
}

extension View {
    /// Registers the destinations every tab can push.
    func appDestinations() -> some View {
        navigationDestination(for: AppRoute.self) { route in
            switch route {
            case .search:
                AssetSearchView(mode: .navigate)
            case .asset(let asset):
                AssetDetailView(asset: asset)
            case .calculator(let request):
                switch request.type {
                case .retrospective: RetrospectiveView(request: request)
                case .prospective: ProspectiveView(request: request)
                }
            case .predictionGame(let game):
                GameDetailView(game: game)
            case .predictionCalculator(let request):
                PredictionCalculatorView(request: request)
            case .predictionTeam(let code):
                TeamScenariosView(teamCode: code)
            }
        }
        .navigationDestination(for: PredictionScenario.self) { scenario in
            PredictionScenarioDetailView(scenario: scenario)
        }
    }
}
