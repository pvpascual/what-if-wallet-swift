import SwiftUI

/// Internal icon names mapped to SF Symbols, so icon choice can change in one place (TRD Section 9.1).
/// All symbols are available on iOS 18.
enum AppIcon: String {
    case home = "house"
    case history = "clock"
    case watchlist = "star"
    case watchlistActive = "star.fill"
    case settings = "gearshape"
    case search = "magnifyingglass"
    case retrospective = "clock.arrow.circlepath"
    case prospective = "target"
    case gain = "arrow.up.right"
    case loss = "arrow.down.right"
    case offline = "wifi.slash"
    case stale = "exclamationmark.triangle"
    case export = "square.and.arrow.up"
    case backup = "externaldrive.badge.checkmark"
    case restore = "arrow.counterclockwise"
    case trash = "trash"
    case favorite = "heart"
    case favoriteActive = "heart.fill"
    case chart = "chart.xyaxis.line"
    case privacy = "lock.iphone"
    case info = "info.circle"
    case stock = "building.columns"
    case crypto = "bitcoinsign.circle"
    case emptyHistory = "clock.badge.questionmark"
    case error = "exclamationmark.octagon"
    // Prediction markets (TRD Section 16.3.5)
    case predictions = "basketball"
    case addGame = "plus"
    case locked = "lock.fill"
    case live = "dot.radiowaves.left.and.right"
    case team = "person.3"
    case won = "checkmark.circle.fill"
    case lost = "xmark.circle.fill"
    case void = "minus.circle"
    case pending = "hourglass"
    case ladder = "list.bullet.rectangle"

    static func outcome(_ outcome: PredictionOutcome) -> AppIcon {
        switch outcome {
        case .pending: .pending
        case .won: .won
        case .lost: .lost
        case .void: .void
        }
    }

    var image: Image { Image(systemName: rawValue) }

    static func assetType(_ type: AssetType) -> AppIcon {
        type == .crypto ? .crypto : .stock
    }

    static func scenarioType(_ type: ScenarioType) -> AppIcon {
        type == .retrospective ? .retrospective : .prospective
    }
}
