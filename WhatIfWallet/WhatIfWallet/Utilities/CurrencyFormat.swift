import Foundation

/// Locale-aware money / number formatting through `FormatStyle` (TRD Sections 4.2 and 10).
enum CurrencyFormat {
    static func money(_ value: Double, code: String = "USD") -> String {
        value.formatted(moneyStyle(code: code, for: value))
    }

    /// Small prices (e.g. many cryptos) get extra fraction digits so they don't round to $0.00.
    static func moneyStyle(code: String, for value: Double) -> FloatingPointFormatStyle<Double>.Currency {
        let base = FloatingPointFormatStyle<Double>.Currency(code: code)
        let magnitude = abs(value)
        if magnitude > 0, magnitude < 1 {
            return base.precision(.significantDigits(2...4))
        }
        return base.precision(.fractionLength(2))
    }

    /// Signed money, e.g. "+$1,234.56" / "-$12.00".
    static func signedMoney(_ value: Double, code: String = "USD") -> String {
        value.formatted(moneyStyle(code: code, for: value).sign(strategy: .always(showZero: false)))
    }

    /// Signed percentage from a value already in percent units, e.g. 12.3 → "+12.3%".
    static func signedPercent(_ percent: Double) -> String {
        (percent / 100).formatted(
            .percent.precision(.fractionLength(0...2)).sign(strategy: .always(includingZero: false))
        )
    }

    static func percent(_ percent: Double) -> String {
        (percent / 100).formatted(.percent.precision(.fractionLength(0...2)))
    }

    /// Asset quantities, up to 8 decimals for crypto.
    static func quantity(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0...8)))
    }

    /// Parses user-typed numbers in the given locale ("1,234.5", "1.234,5", "$12"). Returns `nil`
    /// for empty or non-numeric text.
    static func parseDecimal(_ text: String, locale: Locale = .current) -> Double? {
        let grouping = locale.groupingSeparator ?? ","
        let decimal = locale.decimalSeparator ?? "."
        var cleaned = text.filter { $0.isNumber || String($0) == decimal || String($0) == grouping }
        cleaned = cleaned.replacingOccurrences(of: grouping, with: "")
        if decimal != "." { cleaned = cleaned.replacingOccurrences(of: decimal, with: ".") }
        guard !cleaned.isEmpty, cleaned.filter({ $0 == "." }).count <= 1 else { return nil }
        return Double(cleaned)
    }

    /// Formats a number for pre-filling an input field (no grouping, locale decimal separator).
    static func inputText(_ value: Double?, maxFractionDigits: Int = 8) -> String {
        guard let value else { return "" }
        return value.formatted(.number.grouping(.never).precision(.fractionLength(0...maxFractionDigits)))
    }

    /// True if `value` has no more than `places` decimal places (TRD Section 6.4).
    static func hasAtMostDecimalPlaces(_ value: Double, _ places: Int) -> Bool {
        let scale = pow(10, Double(places))
        let scaled = value * scale
        // Absolute tolerance absorbs binary rounding (10.12 * 100 = 1012.0000000000001).
        return abs(scaled - scaled.rounded()) < 1e-6
    }
}
