import Foundation

/// Compound annual growth rate helpers (TRD Section 6.1 / 6.3).
enum CAGR {
    /// Seconds in an average Gregorian year, used for fractional years elapsed.
    static let secondsPerYear: Double = 365.25 * 86_400

    /// Fractional years between two dates; negative if `end` is before `start`.
    static func yearsElapsed(from start: Date, to end: Date) -> Double {
        start.distance(to: end) / secondsPerYear
    }

    /// CAGR as a percentage, or `nil` when it can't be computed
    /// (no elapsed time, or a non-positive starting value).
    static func percent(startValue: Double, endValue: Double, years: Double) -> Double? {
        guard years > 0, startValue > 0, endValue >= 0 else { return nil }
        return (pow(endValue / startValue, 1 / years) - 1) * 100
    }
}
