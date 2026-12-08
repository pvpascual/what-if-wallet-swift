import Foundation
import Network
import Observation

/// Publishes connectivity so screens can show the offline state (TRD Section 5.4).
@MainActor
@Observable
final class NetworkMonitor {
    private(set) var isConnected = true

    @ObservationIgnored private let monitor = NWPathMonitor()

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { @MainActor in
                self?.isConnected = connected
            }
        }
        // One monitor lives for the app's lifetime, so it is never cancelled.
        monitor.start(queue: DispatchQueue(label: "WhatIfWallet.NetworkMonitor"))
    }
}
