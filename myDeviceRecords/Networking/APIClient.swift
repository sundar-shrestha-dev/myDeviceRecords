//
//  APIClient.swift
//  myDeviceRecords
//
//  Thin async wrapper over URLSession for the Device Records API.
//

import Foundation

// MARK: - Configuration

/// Server address and credentials. Overridable at runtime from the Settings
/// sheet so the same build can point at production or a laptop.
///
/// `nonisolated` because the project builds with
/// `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`, which would otherwise pin this
/// to the main actor and make it unreachable from `APIClient`'s own actor.
/// `UserDefaults` is thread-safe, so there is nothing to serialize here.
nonisolated enum APIConfig {
    static let defaultBaseURL = "https://irecord-api-production.up.railway.app"

    private static let baseURLKey = "api.baseURL"

    static var baseURL: String {
        get { UserDefaults.standard.string(forKey: baseURLKey) ?? defaultBaseURL }
        set {
            let cleaned = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleaned.isEmpty || cleaned == defaultBaseURL {
                UserDefaults.standard.removeObject(forKey: baseURLKey)
            } else {
                UserDefaults.standard.set(cleaned, forKey: baseURLKey)
            }
        }
    }

    static var isUsingDefaultServer: Bool { baseURL == defaultBaseURL }
}

// MARK: - Errors

enum APIError: LocalizedError, Equatable {
    case badURL
    case offline
    case timedOut
    case unauthorized
    case signedOut
    case notFound
    case server(status: Int, message: String?)
    case decoding(String)
    case transport(String)

    var errorDescription: String? {
        switch self {
        case .badURL: "The server address isn't a valid URL."
        case .offline: "No internet connection."
        case .timedOut: "The server took too long to respond."
        case .unauthorized: "You don't have permission to do that."
        case .signedOut: "Your session has ended. Please sign in again."
        case .notFound: "That record no longer exists on the server."
        case .server(let status, let message): message ?? "Server error (HTTP \(status))."
        case .decoding(let detail): "Unexpected response from the server. \(detail)"
        case .transport(let detail): detail
        }
    }

    /// Whether showing cached data instead is the reasonable fallback.
    var isConnectivityProblem: Bool {
        switch self {
        case .offline, .timedOut, .transport: true
        default: false
        }
    }
}

// MARK: - Client

actor APIClient {
    static let shared = APIClient()

    private let session: URLSession
    /// For the few calls that wait on a third party server-side (IMEI record
    /// checks). With the normal 40-second ceiling the app would give up while
    /// the server was still working — and the provider still charging.
    private let slowSession: URLSession

    init(session: URLSession? = nil) {
        if let session {
            self.session = session
            self.slowSession = session
        } else {
            let configuration = URLSessionConfiguration.default
            configuration.timeoutIntervalForRequest = 20
            configuration.timeoutIntervalForResource = 40
            configuration.waitsForConnectivity = false
            self.session = URLSession(configuration: configuration)

            let slow = URLSessionConfiguration.default
            slow.timeoutIntervalForRequest = 90
            slow.timeoutIntervalForResource = 120
            slow.waitsForConnectivity = false
            self.slowSession = URLSession(configuration: slow)
        }
    }

    // MARK: Coders

    /// The API emits timestamps with 6 fractional digits ("...T22:12:00.098876Z").
    /// `.iso8601` rejects any fractional seconds, so both forms are tried.
    /// `ISO8601FormatStyle` rather than `ISO8601DateFormatter`: the strategy
    /// closure is `@Sendable`, and the format style is a `Sendable` value type
    /// whereas the formatter is a non-Sendable class.
    static let decoder: JSONDecoder = {
        let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
        let plain = Date.ISO8601FormatStyle()

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = (try? withFraction.parse(raw)) ?? (try? plain.parse(raw)) {
                return date
            }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Unrecognized date: \(raw)")
            )
        }
        return decoder
    }()

    // MARK: Requests

    func get<T: Decodable>(
        _ path: String, query: [URLQueryItem] = [], authenticated: Bool = true
    ) async throws -> T {
        try await send(path: path, method: "GET", query: query, body: nil, authenticated: authenticated)
    }

    func post<T: Decodable>(
        _ path: String, json: [String: Any], authenticated: Bool = true, slow: Bool = false
    ) async throws -> T {
        try await send(
            path: path, method: "POST",
            body: try JSONSerialization.data(withJSONObject: json),
            authenticated: authenticated,
            slow: slow
        )
    }

    func patch<T: Decodable>(_ path: String, json: [String: Any]) async throws -> T {
        try await send(
            path: path, method: "PATCH",
            body: try JSONSerialization.data(withJSONObject: json)
        )
    }

    /// For endpoints that return 204 with no body.
    func send(_ path: String, method: String, json: [String: Any]? = nil) async throws {
        let body = try json.map { try JSONSerialization.data(withJSONObject: $0) }
        _ = try await rawSend(path: path, method: method, query: [], body: body, authenticated: true)
    }

    func delete(_ path: String) async throws {
        _ = try await rawSend(path: path, method: "DELETE", query: [], body: nil, authenticated: true)
    }

    private func send<T: Decodable>(
        path: String,
        method: String,
        query: [URLQueryItem] = [],
        body: Data?,
        authenticated: Bool = true,
        slow: Bool = false
    ) async throws -> T {
        let data = try await rawSend(
            path: path, method: method, query: query, body: body,
            authenticated: authenticated, slow: slow
        )
        do {
            return try Self.decoder.decode(T.self, from: data)
        } catch {
            throw APIError.decoding(error.localizedDescription)
        }
    }

    private func rawSend(
        path: String,
        method: String,
        query: [URLQueryItem],
        body: Data?,
        authenticated: Bool,
        isRetry: Bool = false,
        slow: Bool = false
    ) async throws -> Data {
        guard var components = URLComponents(string: APIConfig.baseURL.trimmingCharacters(in: .whitespaces)) else {
            throw APIError.badURL
        }
        components.path = (components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path) + path
        if !query.isEmpty { components.queryItems = query }
        guard let url = components.url else { throw APIError.badURL }

        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        // Lets the API list which app builds are in use (Account → Releases).
        request.setValue(AppVersion.clientHeader, forHTTPHeaderField: "X-Client-Version")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if authenticated {
            guard let token = try await AuthSession.shared.validAccessToken() else {
                throw APIError.signedOut
            }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await (slow ? slowSession : session).data(for: request)
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotConnectToHost,
                 .cannotFindHost, .dataNotAllowed:
                throw APIError.offline
            case .timedOut:
                throw APIError.timedOut
            default:
                throw APIError.transport(error.localizedDescription)
            }
        }

        guard let http = response as? HTTPURLResponse else {
            throw APIError.transport("Malformed server response.")
        }

        switch http.statusCode {
        case 200..<300:
            return data
        case 401:
            // On /auth/login and /auth/refresh a 401 means "wrong credentials",
            // not "your session expired" — surface the server's own wording
            // rather than telling someone with a typo that they were signed out.
            guard authenticated else {
                throw APIError.server(status: 401, message: Self.detailMessage(from: data))
            }

            // Otherwise the token was rejected despite looking valid — it may
            // have been revoked server-side. Refresh once and retry before
            // giving up, so a rotated session isn't a spurious logout.
            guard !isRetry else {
                await AuthSession.shared.clear()
                throw APIError.signedOut
            }
            do {
                _ = try await AuthSession.shared.forceRefresh()
            } catch {
                await AuthSession.shared.clear()
                throw APIError.signedOut
            }
            return try await rawSend(
                path: path, method: method, query: query, body: body,
                authenticated: authenticated, isRetry: true, slow: slow
            )

        case 403:
            // Authenticated but not allowed — a normal user attempting an
            // admin action. Never sign them out for this.
            throw APIError.server(status: 403, message: Self.detailMessage(from: data))
        case 404:
            throw APIError.notFound
        default:
            // FastAPI reports problems as {"detail": ...}; surface it verbatim
            // so a 503 from a misconfigured server explains itself in the app.
            throw APIError.server(status: http.statusCode, message: Self.detailMessage(from: data))
        }
    }

    private static func detailMessage(from data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let dictionary = object as? [String: Any],
              let detail = dictionary["detail"] else { return nil }

        if let text = detail as? String { return text }
        // Validation errors arrive as a list of {loc, msg} objects.
        if let items = detail as? [[String: Any]] {
            let messages = items.compactMap { $0["msg"] as? String }
            if !messages.isEmpty { return messages.joined(separator: "\n") }
        }
        return nil
    }
}
