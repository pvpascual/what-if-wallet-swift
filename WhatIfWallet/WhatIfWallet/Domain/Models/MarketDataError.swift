import Foundation

/// Typed errors for every market data call (TRD Section 5.4).
enum MarketDataError: Error, Sendable, Equatable, LocalizedError {
    case offline, rateLimited, notFound, decoding, timeout, server(statusCode: Int)
    /// The provider needs an API key that hasn't been configured (TRD Section 5.5).
    case notConfigured
    /// The provider doesn't offer this kind of data on its free tier (TRD Section 5.1.1).
    case unsupported

    var errorDescription: String? {
        switch self {
        case .offline: "You're offline — showing last saved data."
        case .rateLimited: "Too many requests to the price service. Try again in a minute."
        case .notFound: "No price data is available for that asset or date."
        case .decoding: "The price service sent an unexpected response."
        case .timeout: "The price service took too long to respond."
        case .server(let statusCode): "The price service returned an error (\(statusCode))."
        case .notConfigured: "This data needs a market data API key, which hasn't been set up yet (see Config/Secrets.xcconfig)."
        case .unsupported: "This data isn't available from the configured price services."
        }
    }

    /// Maps transport errors from URLSession into the app's error type.
    static func from(_ error: any Error) -> MarketDataError {
        if let error = error as? MarketDataError { return error }
        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed,
                 .internationalRoamingOff:
                return .offline
            case .timedOut:
                return .timeout
            default:
                return .server(statusCode: urlError.errorCode)
            }
        }
        if error is DecodingError { return .decoding }
        return .server(statusCode: -1)
    }
}
