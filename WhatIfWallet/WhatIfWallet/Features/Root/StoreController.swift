import Foundation
import SwiftData

/// Opens the SwiftData store at launch and drives Store Recovery when it can't (TRD Section 5.4).
@MainActor
@Observable
final class StoreController {
    enum State {
        case ready(ModelContainer, MarketDataService, PredictionService)
        case failed(String)
    }

    private(set) var state: State
    private let inMemory: Bool

    init(inMemory: Bool = ProcessInfo.processInfo.arguments.contains("-UITestInMemoryStore")) {
        self.inMemory = inMemory
        self.state = Self.open(inMemory: inMemory)
    }

    func retry() {
        state = Self.open(inMemory: inMemory)
    }

    /// Deletes the store after the user confirmed, then reopens an empty one.
    func resetStore() throws {
        try StoreFactory.deleteStoreFiles()
        retry()
    }

    /// Resets the store and restores a backup into it (Replace All).
    func resetAndRestore(_ file: BackupFile) async throws -> BackupService.RestoreSummary {
        try StoreFactory.deleteStoreFiles()
        let container = try StoreFactory.makeContainer(inMemory: inMemory)
        let summary = try await BackupService(modelContainer: container).restore(file, strategy: .replaceAll)
        AppSettings.apply(file.data.settings)
        state = .ready(container, MarketDataService(container: container), PredictionService(container: container))
        return summary
    }

    private static func open(inMemory: Bool) -> State {
        do {
            let container = try StoreFactory.makeContainer(inMemory: inMemory)
            return .ready(container, MarketDataService(container: container), PredictionService(container: container))
        } catch {
            return .failed(error.localizedDescription)
        }
    }
}
