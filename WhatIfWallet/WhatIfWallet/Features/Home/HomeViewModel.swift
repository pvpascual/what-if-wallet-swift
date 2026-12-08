import Foundation
import SwiftData

/// Home screen queries and copy (TRD Section 9.4).
@MainActor
@Observable
final class HomeViewModel {
    /// Up to 3 most recent scenarios.
    nonisolated static var recentScenarios: FetchDescriptor<Scenario> {
        var descriptor = FetchDescriptor<Scenario>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 3
        return descriptor
    }

    nonisolated static var watchlist: FetchDescriptor<WatchlistItem> {
        FetchDescriptor<WatchlistItem>(sortBy: [SortDescriptor(\.sortOrder)])
    }

    func greeting(now: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: now) {
        case 5..<12: "Good morning"
        case 12..<17: "Good afternoon"
        default: "Good evening"
        }
    }
}
