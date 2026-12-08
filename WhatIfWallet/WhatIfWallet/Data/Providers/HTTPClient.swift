import Foundation

/// Small URLSession wrapper shared by all providers. Maps transport and HTTP failures to
/// `MarketDataError`. The session is injectable so tests can stub responses with `URLProtocol`.
struct HTTPClient: Sendable {
    var session: URLSession

    init(session: URLSession = HTTPClient.defaultSession) {
        self.session = session
    }

    static let defaultSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func getJSON<T: Decodable>(_ url: URL, as type: T.Type = T.self,
                               headers: [String: String] = [:]) async throws -> T {
        let data = try await getData(url, headers: headers)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw MarketDataError.decoding
        }
    }

    func getData(_ url: URL, headers: [String: String] = [:]) async throws -> Data {
        var request = URLRequest(url: url)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        for (field, value) in headers {
            request.setValue(value, forHTTPHeaderField: field)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw MarketDataError.from(error)
        }

        guard let http = response as? HTTPURLResponse else { return data }
        switch http.statusCode {
        case 200..<300: return data
        case 429: throw MarketDataError.rateLimited
        case 404: throw MarketDataError.notFound
        default: throw MarketDataError.server(statusCode: http.statusCode)
        }
    }
}

extension URL {
    /// Builds a URL from a base string and query items, e.g. `URL.api("https://x/y", ["q": "btc"])`.
    static func api(_ base: String, _ query: [String: String]) -> URL? {
        guard var components = URLComponents(string: base) else { return nil }
        components.queryItems = query.sorted { $0.key < $1.key }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        return components.url
    }
}

extension String {
    /// Parses provider numbers that arrive as strings ("187.4400", "1.23%").
    var providerDouble: Double? {
        Double(trimmingCharacters(in: CharacterSet(charactersIn: "% ")))
    }
}
