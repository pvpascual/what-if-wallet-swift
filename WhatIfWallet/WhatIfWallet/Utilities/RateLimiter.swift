import Foundation

/// Client-side throttle per provider (TRD Section 5.3).
///
/// A sliding window: at most `limit` requests in any `window`-second span, which also keeps us
/// under per-minute quotas that providers count in fixed windows (e.g. Twelve Data's 8/min).
/// Background work (search) uses `tryAcquire` and gives up immediately; user-initiated work
/// (calculations, charts) uses `acquire(maxWait:)` and waits briefly for a free slot.
actor RateLimiter {
    private let limit: Int
    private let window: TimeInterval
    private var timestamps: [Date] = []

    init(limit: Int, per window: TimeInterval = 60) {
        self.limit = limit
        self.window = window
    }

    /// Takes a slot if one is free *and* at least `reserve` more would remain afterwards.
    /// Reserving keeps low-priority calls (like search-as-you-type) from starving calculations.
    func tryAcquire(now: Date = .now, reserve: Int = 0) -> Bool {
        prune(now: now)
        guard timestamps.count + 1 + reserve <= limit else { return false }
        timestamps.append(now)
        return true
    }

    func acquireOrThrow() throws(MarketDataError) {
        guard tryAcquire() else { throw .rateLimited }
    }

    /// Waits up to `maxWait` seconds for a free slot, then throws `.rateLimited`.
    func acquire(maxWait: TimeInterval) async throws {
        let deadline = Date.now.addingTimeInterval(maxWait)
        while true {
            let now = Date.now
            if tryAcquire(now: now) { return }
            // The oldest request leaves the window first.
            let nextFree = (timestamps.first ?? now).addingTimeInterval(window)
            guard nextFree <= deadline else { throw MarketDataError.rateLimited }
            // Another caller may take the slot while we sleep, so the loop re-checks.
            try await Task.sleep(for: .seconds(max(0.05, nextFree.timeIntervalSince(now))))
        }
    }

    private func prune(now: Date) {
        timestamps.removeAll { now.timeIntervalSince($0) >= window }
    }
}

extension RateLimiter {
    // Ceilings at or below each free tier's documented per-minute limit (TRD 5.1 / 5.5).
    static let coinGecko = RateLimiter(limit: 10)
    static let cryptoCompare = RateLimiter(limit: 20)
    // Paging a multi-year chart takes up to 15 requests at once.
    static let coinbase = RateLimiter(limit: 120)
    static let finnhub = RateLimiter(limit: 50)
    static let twelveData = RateLimiter(limit: 8)
    static let alphaVantage = RateLimiter(limit: 4)
    // Prediction markets (TRD Section 16.3.1): far below the ~20 req/s public read limits.
    static let kalshi = RateLimiter(limit: 300)
    static let polymarket = RateLimiter(limit: 600)
}
