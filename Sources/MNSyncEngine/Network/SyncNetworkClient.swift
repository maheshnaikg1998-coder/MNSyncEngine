import Foundation

// MARK: - SyncNetworkClient

/// Production URLSession-based network client.
/// Uses background URLSession for resilience during app suspension.
public actor SyncNetworkClient: SyncNetworkClientProtocol {

    private let configuration: SyncConfiguration
    private let session: URLSession
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(configuration: SyncConfiguration) {
        self.configuration = configuration

        let sessionConfig = URLSessionConfiguration.background(
            withIdentifier: "com.mn.syncengine.\(UUID().uuidString)"
        )
        sessionConfig.timeoutIntervalForRequest = configuration.requestTimeout
        sessionConfig.timeoutIntervalForResource = configuration.requestTimeout * 3
        sessionConfig.waitsForConnectivity = true

        self.session = URLSession(configuration: sessionConfig)

        encoder.dateEncodingStrategy = .iso8601
        decoder.dateDecodingStrategy = .iso8601
    }

    // MARK: Push

    public func push(changes: [SyncChange]) async throws -> PushResponse {
        let url = configuration.baseURL.appendingPathComponent("push")
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        applyHeaders(to: &request)

        do {
            request.httpBody = try encoder.encode(changes)
        } catch {
            throw SyncError.encodingFailed(reason: error.localizedDescription)
        }

        let (data, response) = try await performRequest(request)
        try validateResponse(response)

        do {
            return try decoder.decode(PushResponse.self, from: data)
        } catch {
            throw SyncError.decodingFailed(reason: error.localizedDescription)
        }
    }

    // MARK: Pull

    public func pull(since date: Date?) async throws -> [SyncChange] {
        var components = URLComponents(
            url: configuration.baseURL.appendingPathComponent("pull"),
            resolvingAgainstBaseURL: true
        )

        if let date = date {
            let formatter = ISO8601DateFormatter()
            components?.queryItems = [
                URLQueryItem(name: "since", value: formatter.string(from: date))
            ]
        }

        guard let url = components?.url else {
            throw SyncError.encodingFailed(reason: "Could not construct pull URL")
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await performRequest(request)
        try validateResponse(response)

        do {
            return try decoder.decode([SyncChange].self, from: data)
        } catch {
            throw SyncError.decodingFailed(reason: error.localizedDescription)
        }
    }

    // MARK: Fetch Single Record

    public func fetchRecord(id: String, entityType: String) async throws -> Data {
        let url = configuration.baseURL
            .appendingPathComponent(entityType)
            .appendingPathComponent(id)

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        applyHeaders(to: &request)

        let (data, response) = try await performRequest(request)
        try validateResponse(response)
        return data
    }

    // MARK: Private Helpers

    private func performRequest(_ request: URLRequest) async throws -> (Data, URLResponse) {
        do {
            return try await session.data(for: request)
        } catch let urlError as URLError {
            switch urlError.code {
            case .notConnectedToInternet, .networkConnectionLost:
                throw SyncError.networkUnavailable
            case .timedOut:
                throw SyncError.timeout
            default:
                throw SyncError.unknown(urlError)
            }
        }
    }

    private func validateResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { return }
        switch http.statusCode {
        case 200...299: break
        case 401:       throw SyncError.authenticationRequired
        default:        throw SyncError.serverError(statusCode: http.statusCode, message: HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
    }

    private func applyHeaders(to request: inout URLRequest) {
        for (key, value) in configuration.additionalHeaders {
            request.setValue(value, forHTTPHeaderField: key)
        }
    }
}
